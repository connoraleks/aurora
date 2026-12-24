import Sentry
import Supabase
import XCTest
@testable import Aurora

/// A crash report may never hold who the reader is or what they read (CrashReports.clean).
final class CrashReportsTests: XCTestCase {
    private let secret = "The Night Circus"

    /// An event with something private in every part Sentry can fill.
    private func fullEvent() -> Event {
        let frame = Frame()
        frame.instructionAddress = "0x1000"
        frame.imageAddress = "0x0f00"
        frame.package = "/private/var/containers/Bundle/Application/\(secret)/Aurora.app/Aurora"
        frame.fileName = secret
        frame.contextLine = secret
        frame.preContext = [secret]
        frame.postContext = [secret]
        frame.module = secret
        frame.vars = ["title": secret]
        let trace = SentryStacktrace(frames: [frame], registers: ["x0": secret])
        let thread = SentryThread(threadId: 0)
        thread.name = secret
        thread.crashed = true
        thread.stacktrace = trace
        let exception = Exception(value: "Fatal error: Couldn't open \(secret)", type: "EXC_BREAKPOINT")
        exception.module = secret
        exception.stacktrace = trace
        let mechanism = Mechanism(type: "mach")
        mechanism.handled = false
        mechanism.desc = secret
        mechanism.helpLink = secret
        mechanism.data = ["crash_info_messages": [secret]]
        let meta = MechanismContext()
        meta.signal = ["number": 5, "name": "SIGTRAP", "note": secret]
        meta.error = SentryNSError(domain: secret, code: 1)
        mechanism.meta = meta
        exception.mechanism = mechanism
        let image = DebugMeta()
        image.debugID = "ABCD-1234"
        image.codeFile = "/Users/\(secret)/Library/Aurora.app/Aurora"

        let event = Event(level: .fatal)
        event.exceptions = [exception]
        event.threads = [thread]
        event.debugMeta = [image]
        event.stacktrace = trace
        event.message = SentryMessage(formatted: secret)
        event.error = NSError(domain: secret, code: 1)
        event.logger = secret
        event.serverName = secret
        event.transaction = secret
        event.type = secret
        event.extra = ["title": secret]
        event.modules = [secret: "1"]
        event.fingerprint = [secret]
        event.user = User(userId: secret)
        event.user?.ipAddress = secret
        event.user?.geo = Geo()
        event.user?.geo?.city = secret
        event.breadcrumbs = [Breadcrumb(level: .info, category: secret)]
        event.setValue([["category": secret]], forKey: "serializedBreadcrumbs")
        let request = SentryRequest()
        request.queryString = secret
        event.request = request
        event.tags = ["screen": "Book", "layout": "folded", "title": secret, "code": secret]
        event.context = [
            "device": ["model": "iPhone19,4", "family": "iPhone", "name": secret, "locale": secret],
            "os": ["name": "iOS", "version": "27.2", "extra": secret],
            "app": ["app_version": "1.3", "view_names": [secret], "device_app_hash": secret],
            "user info": ["title": secret],
            "culture": ["timezone": secret],
        ]
        return event
    }

    private func text(_ event: Event) throws -> String {
        String(decoding: try JSONSerialization.data(withJSONObject: event.serialize(), options: [.sortedKeys, .withoutEscapingSlashes]), as: UTF8.self)
    }

    func testNothingPrivateLeaves() throws {
        XCTAssertGreaterThan(try text(fullEvent()).components(separatedBy: secret).count, 25, "the test event should be full of it")
        let sent = try text(CrashReports.clean(fullEvent()))
        XCTAssertFalse(sent.contains(secret), sent)
    }

    func testWhatIsNeededToFixItStays() throws {
        let sent = CrashReports.clean(fullEvent())
        let exception = try XCTUnwrap(sent.exceptions?.first)
        XCTAssertEqual(exception.type, "EXC_BREAKPOINT")
        XCTAssertEqual(exception.value, "(message left out)")
        XCTAssertEqual(exception.mechanism?.handled, false)
        XCTAssertEqual(exception.mechanism?.meta?.signal?["name"] as? String, "SIGTRAP")
        XCTAssertEqual(exception.stacktrace?.frames.first?.instructionAddress, "0x1000")
        XCTAssertEqual(exception.stacktrace?.frames.first?.package, "/Aurora.app/Aurora")
        XCTAssertEqual(sent.threads?.first?.crashed, true)
        XCTAssertEqual(sent.debugMeta?.first?.debugID, "ABCD-1234")
        XCTAssertEqual(sent.debugMeta?.first?.codeFile, "/Aurora.app/Aurora")
        XCTAssertEqual(sent.tags, ["screen": "Book", "layout": "folded"])
        XCTAssertEqual(sent.transaction, "Book")
        XCTAssertEqual(sent.context?["device"]?["model"] as? String, "iPhone19,4")
        XCTAssertEqual(sent.context?["app"]?.keys.sorted(), ["app_version"])
        XCTAssertEqual(sent.context?.keys.sorted(), ["app", "device", "os"])
    }

    /// The empty place has to be sent as one: with no user at all, or none of this, Sentry adds
    /// the city and country of the connection.
    func testSentryIsToldNoPlace() throws {
        let user = try XCTUnwrap(CrashReports.clean(fullEvent()).serialize()["user"] as? [String: Any])
        XCTAssertEqual(Array(user.keys), ["geo"])
        XCTAssertEqual((user["geo"] as? [String: Any])?.count, 0)
    }

    /// Parts `clean` checks or empties: anything private could be in them.
    private let cleaned: Set<String> = [
        "breadcrumbs", "context", "debugMeta", "error", "exceptions", "extra", "fingerprint", "logger", "message", "modules",
        "request", "serializedBreadcrumbs", "serverName", "stacktrace", "startTimestamp", "tags", "threads", "transaction", "type", "user",
    ]
    /// Parts it leaves alone: times, yes or no, and Sentry's or the app's own names.
    private let harmless: Set<String> = [
        "attachAllThreadsOverride", "dist", "endSystemTime", "environment", "eventId", "isAppHangEvent", "isFatalEvent",
        "isFromPreviousProcess", "isHighPriority", "level", "platform", "releaseName", "sdk", "startSystemTime", "timestamp",
    ]
    /// Every Objective-C object has these; they aren't sent.
    private let everyObject: Set<String> = ["debugDescription", "description", "hash", "superclass"]

    /// A Sentry update that adds a part fails here, so someone decides whether it may leave
    /// before it does.
    func testEveryPartOfAnEventIsKnown() {
        var count: UInt32 = 0
        let list = class_copyPropertyList(Event.self, &count)
        defer { free(list) }
        let names = Set((0..<Int(count)).compactMap { index in list.map { String(cString: property_getName($0[index])) } })
        XCTAssertEqual(names.subtracting(everyObject).sorted(), cleaned.union(harmless).sorted())
    }

    func testMessagesComeFromAFixedList() {
        XCTAssertEqual(CrashReports.knownMessage("Swift/ContiguousArrayBuffer.swift:600: Fatal error: Index out of range"), "Index out of range")
        XCTAssertEqual(CrashReports.knownMessage("Exception 1, Code 2, Subcode 8 >\nStack overflow"), "Ran out of stack")
        XCTAssertEqual(CrashReports.knownMessage("Exception 1, Code 257, Subcode 16"), "Exception 1, Code 257, Subcode 16")
        XCTAssertNil(CrashReports.knownMessage("Fatal error: \(secret)"))
        XCTAssertNil(CrashReports.knownMessage("Exception 1, Code 257, Subcode 16 >\n\(secret)"))
    }

    func testAnErrorIsItsTypeAndCodeOnly() {
        let decoding = DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: secret))
        XCTAssertEqual(CrashReports.fault(decoding)?.type, "Swift.DecodingError")
        XCTAssertEqual(CrashReports.fault(decoding)?.code, "dataCorrupted")
        let database = PostgrestError(details: secret, hint: secret, code: "42501", message: secret)
        XCTAssertEqual(CrashReports.fault(database)?.type, "PostgrestError")
        XCTAssertEqual(CrashReports.fault(database)?.code, "42501")
        let file = NSError(domain: NSCocoaErrorDomain, code: 260, userInfo: [NSFilePathErrorKey: secret])
        XCTAssertEqual(CrashReports.fault(file)?.type, "NSCocoaErrorDomain")
        XCTAssertEqual(CrashReports.fault(file)?.code, "260")
        XCTAssertEqual(CrashReports.fault(CocoaError(.fileNoSuchFile))?.code, "4")
        XCTAssertEqual(CrashReports.fault(NSError(domain: secret, code: 3))?.type, "NSError")
    }

    func testWhatIsNotBrokenIsNotReported() {
        XCTAssertNil(CrashReports.fault(URLError(.notConnectedToInternet)))
        XCTAssertNil(CrashReports.fault(CancellationError()))
        XCTAssertNil(CrashReports.fault(SocialError.message("That name is taken.")))
        XCTAssertNil(CrashReports.fault(CocoaError(.userCancelled)))
    }

    /// Sentry watches a lot by default; a new default shouldn't start collecting unnoticed.
    func testOnlyCrashesAndErrorsAreCollected() {
        let options = Options()
        CrashReports.configure(options, environment: "test")
        XCTAssertTrue(options.enableCrashHandler)
        XCTAssertFalse(options.sendDefaultPii)
        XCTAssertFalse(options.enableSwizzling)
        XCTAssertFalse(options.enableAutoSessionTracking)
        XCTAssertFalse(options.enableAutoBreadcrumbTracking)
        XCTAssertFalse(options.attachScreenshot)
        XCTAssertFalse(options.attachViewHierarchy)
        XCTAssertFalse(options.isTracingEnabled)
        XCTAssertFalse(options.enableLogs)
        XCTAssertFalse(options.enableMetrics)
        XCTAssertFalse(options.enableMemoryIntrospection)
        XCTAssertEqual(options.sessionReplay.onErrorSampleRate, 0)
        XCTAssertEqual(options.sessionReplay.sessionSampleRate, 0)
    }

    func testDevelopmentBuildsSendNothing() {
        XCTAssertFalse(SentrySDK.isEnabled)
    }
}
