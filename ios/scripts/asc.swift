// App Store Connect helper for release-testflight.sh. No dependencies: Foundation + CryptoKit.
//
//   xcrun swift ios/scripts/asc.swift <command> [options]
//
// Commands
//   info                              Show the app's beta groups and latest builds (read-only).
//   next-build-number                 Print the highest build number uploaded so far, plus one.
//   distribute --build N --version V [--notes-file F] [--internal-only]
//                                     Wait for build N to finish processing, then:
//                                       1. mark it as using no non-exempt encryption (if unset)
//                                       2. set "What to Test" from the notes file
//                                       3. add it to every internal group that doesn't already
//                                          get all builds, and (unless --internal-only) to every
//                                          external group
//                                       4. (unless --internal-only) submit it for Beta App Review
//
// Credentials come from the environment: ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_PATH (.p8 file),
// ASC_APP_ID.

import CryptoKit
import Foundation

// MARK: - Setup

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(("error: " + message + "\n").data(using: .utf8)!)
    exit(1)
}

func log(_ message: String) {
    FileHandle.standardError.write((message + "\n").data(using: .utf8)!)
}

let env = ProcessInfo.processInfo.environment
guard let keyID = env["ASC_KEY_ID"], let issuerID = env["ASC_ISSUER_ID"],
      let keyPath = env["ASC_KEY_PATH"], let appID = env["ASC_APP_ID"]
else { fail("ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_PATH and ASC_APP_ID must be set") }

let privateKey: P256.Signing.PrivateKey = {
    guard let pem = try? String(contentsOfFile: (keyPath as NSString).expandingTildeInPath, encoding: .utf8)
    else { fail("can't read the API key at \(keyPath)") }
    do { return try P256.Signing.PrivateKey(pemRepresentation: pem) } catch {
        fail("the API key at \(keyPath) isn't a valid .p8 key: \(error)")
    }
}()

func base64url(_ data: Data) -> String {
    data.base64EncodedString()
        .replacingOccurrences(of: "+", with: "-")
        .replacingOccurrences(of: "/", with: "_")
        .replacingOccurrences(of: "=", with: "")
}

func token() -> String {
    let now = Int(Date().timeIntervalSince1970)
    let header = try! JSONSerialization.data(withJSONObject: ["alg": "ES256", "kid": keyID, "typ": "JWT"])
    let payload = try! JSONSerialization.data(withJSONObject: [
        "iss": issuerID, "iat": now, "exp": now + 15 * 60, "aud": "appstoreconnect-v1",
    ])
    let signingInput = base64url(header) + "." + base64url(payload)
    let signature = try! privateKey.signature(for: Data(signingInput.utf8))
    return signingInput + "." + base64url(signature.rawRepresentation)
}

// MARK: - HTTP

typealias JSON = [String: Any]

struct APIError: Error, CustomStringConvertible {
    let status: Int
    let body: String
    var description: String { "HTTP \(status): \(body)" }
}

func request(_ method: String, _ path: String, _ body: JSON? = nil) async throws -> JSON {
    var req = URLRequest(url: URL(string: "https://api.appstoreconnect.apple.com" + path)!)
    req.httpMethod = method
    req.setValue("Bearer " + token(), forHTTPHeaderField: "Authorization")
    if let body {
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
    }
    let (data, response) = try await URLSession.shared.data(for: req)
    let status = (response as! HTTPURLResponse).statusCode
    guard (200..<300).contains(status) else {
        throw APIError(status: status, body: String(data: data, encoding: .utf8) ?? "")
    }
    if data.isEmpty { return [:] }
    return (try JSONSerialization.jsonObject(with: data) as? JSON) ?? [:]
}

func items(_ json: JSON) -> [JSON] { json["data"] as? [JSON] ?? [] }
func attrs(_ item: JSON) -> JSON { item["attributes"] as? JSON ?? [:] }
func id(_ item: JSON) -> String { item["id"] as? String ?? "" }

func explainForbidden(_ error: Error) -> String {
    if let e = error as? APIError, e.status == 401 || e.status == 403 {
        return "\(e)\nThe API key \(keyID) isn't allowed to do this. It needs the Admin or App Manager role "
            + "(App Store Connect -> Users and Access -> Integrations -> Team Keys)."
    }
    return "\(error)"
}

// MARK: - Queries

func betaGroups() async throws -> [JSON] {
    items(try await request("GET", "/v1/betaGroups?filter[app]=\(appID)&limit=200"
        + "&fields[betaGroups]=name,isInternalGroup,hasAccessToAllBuilds,publicLinkEnabled,publicLink"))
}

func recentBuilds(limit: Int = 50) async throws -> [JSON] {
    items(try await request("GET", "/v1/builds?filter[app]=\(appID)&sort=-uploadedDate&limit=\(limit)"
        + "&fields[builds]=version,processingState,uploadedDate,usesNonExemptEncryption,expired,preReleaseVersion"
        + "&include=preReleaseVersion&fields[preReleaseVersions]=version"))
}

func findBuild(number: String, version: String) async throws -> JSON? {
    let path = "/v1/builds?filter[app]=\(appID)&filter[version]=\(number)"
        + "&filter[preReleaseVersion.version]=\(version)&limit=1"
        + "&fields[builds]=version,processingState,usesNonExemptEncryption"
    return items(try await request("GET", path)).first
}

// MARK: - Commands

func info() async throws {
    print("Beta groups:")
    for g in try await betaGroups() {
        let a = attrs(g)
        let kind = (a["isInternalGroup"] as? Bool ?? false) ? "internal" : "external"
        let all = (a["hasAccessToAllBuilds"] as? Bool ?? false) ? ", gets every build" : ""
        let link = (a["publicLinkEnabled"] as? Bool ?? false) ? ", public link \(a["publicLink"] ?? "")" : ""
        print("  - \(a["name"] ?? "?") (\(kind)\(all)\(link))")
    }
    let json = try await request("GET", "/v1/builds?filter[app]=\(appID)&sort=-uploadedDate&limit=5"
        + "&fields[builds]=version,processingState,uploadedDate,preReleaseVersion&include=preReleaseVersion")
    var versions: [String: String] = [:]
    for inc in json["included"] as? [JSON] ?? [] { versions[id(inc)] = attrs(inc)["version"] as? String }
    print("Latest builds:")
    for b in items(json) {
        let a = attrs(b)
        let rel = ((b["relationships"] as? JSON)?["preReleaseVersion"] as? JSON)?["data"] as? JSON
        let v = rel.flatMap { versions[id($0)] } ?? "?"
        print("  - \(v) (\(a["version"] ?? "?")) \(a["processingState"] ?? "") uploaded \(a["uploadedDate"] ?? "")")
    }
}

func nextBuildNumber() async throws {
    let numbers = try await recentBuilds().compactMap { Int(attrs($0)["version"] as? String ?? "") }
    print((numbers.max() ?? 0) + 1)
}

func distribute(build number: String, version: String, notes: String?, internalOnly: Bool) async throws {
    // 1. Wait for the build to show up and finish processing (usually 5-20 minutes).
    log("Waiting for build \(version) (\(number)) to finish processing on App Store Connect...")
    let deadline = Date().addingTimeInterval(90 * 60)
    var build: JSON?
    var lastState = ""
    while Date() < deadline {
        if let b = try await findBuild(number: number, version: version) {
            let state = attrs(b)["processingState"] as? String ?? ""
            if state != lastState { log("  processing state: \(state)"); lastState = state }
            if state == "VALID" { build = b; break }
            if state == "FAILED" || state == "INVALID" {
                fail("App Store Connect rejected the build (\(state)). Check the email Apple sent.")
            }
        } else if lastState.isEmpty {
            log("  not visible yet"); lastState = "waiting"
        }
        try await Task.sleep(nanoseconds: 30 * 1_000_000_000)
    }
    guard let build else { fail("build \(number) still isn't processed after 90 minutes") }
    let buildID = id(build)

    // 2. Export compliance. Info.plist says ITSAppUsesNonExemptEncryption = NO, which normally
    //    answers this already; set it here too in case it didn't.
    if attrs(build)["usesNonExemptEncryption"] is NSNull || attrs(build)["usesNonExemptEncryption"] == nil {
        _ = try await request("PATCH", "/v1/builds/\(buildID)", ["data": [
            "type": "builds", "id": buildID, "attributes": ["usesNonExemptEncryption": false],
        ]])
        log("Export compliance: no non-exempt encryption.")
    }

    // 3. What to Test.
    if let notes, !notes.isEmpty {
        let text = String(notes.prefix(4000))
        let existing = items(try await request("GET", "/v1/builds/\(buildID)/betaBuildLocalizations"))
        if existing.isEmpty {
            _ = try await request("POST", "/v1/betaBuildLocalizations", ["data": [
                "type": "betaBuildLocalizations",
                "attributes": ["locale": "en-US", "whatsNew": text],
                "relationships": ["build": ["data": ["type": "builds", "id": buildID]]],
            ]])
        } else {
            for loc in existing {
                _ = try await request("PATCH", "/v1/betaBuildLocalizations/\(id(loc))", ["data": [
                    "type": "betaBuildLocalizations", "id": id(loc), "attributes": ["whatsNew": text],
                ]])
            }
        }
        log("What to Test: set.")
    }

    // 4. Groups. Internal groups with "every build" turned on get it automatically.
    let groups = try await betaGroups()
    let targets = groups.filter { g in
        let a = attrs(g)
        let isInternal = a["isInternalGroup"] as? Bool ?? false
        if isInternal { return !(a["hasAccessToAllBuilds"] as? Bool ?? false) }
        return !internalOnly
    }
    let external = groups.filter { !(attrs($0)["isInternalGroup"] as? Bool ?? false) }

    // 5. Beta App Review, needed before external testers can install it. Builds of a version
    //    that already passed review are usually approved within minutes.
    if !internalOnly && !external.isEmpty {
        do {
            _ = try await request("POST", "/v1/betaAppReviewSubmissions", ["data": [
                "type": "betaAppReviewSubmissions",
                "relationships": ["build": ["data": ["type": "builds", "id": buildID]]],
            ]])
            log("Submitted for Beta App Review.")
        } catch let e as APIError where e.status == 409 {
            log("Beta App Review: already submitted (\(e.body.prefix(200)))")
        }
    }

    if !targets.isEmpty {
        _ = try await request("POST", "/v1/builds/\(buildID)/relationships/betaGroups", [
            "data": targets.map { ["type": "betaGroups", "id": id($0)] },
        ])
        log("Added to groups: " + targets.map { attrs($0)["name"] as? String ?? "?" }.joined(separator: ", "))
    }
    print("Build \(version) (\(number)) is distributed.")
}

// MARK: - Main

var args = Array(CommandLine.arguments.dropFirst())
func option(_ name: String) -> String? {
    guard let i = args.firstIndex(of: name), i + 1 < args.count else { return nil }
    return args[i + 1]
}

do {
    switch args.first {
    case "info": try await info()
    case "next-build-number": try await nextBuildNumber()
    case "distribute":
        guard let build = option("--build"), let version = option("--version") else {
            fail("distribute needs --build and --version")
        }
        let notes = option("--notes-file").flatMap { try? String(contentsOfFile: $0, encoding: .utf8) }
        try await distribute(build: build, version: version, notes: notes,
                             internalOnly: args.contains("--internal-only"))
    default:
        fail("usage: asc.swift info | next-build-number | distribute --build N --version V [--notes-file F] [--internal-only]")
    }
} catch {
    fail(explainForbidden(error))
}
