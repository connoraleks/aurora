import Foundation
import PostgREST
import Sentry
import Supabase

/// Crash and error reports (Sentry), iPhone half. The website's half is
/// src/domain/error-reports.ts, and the two keep the same promise: a report holds the kind of
/// error, where in our code it happened, the screen, the app version, and the device's model
/// and system version. Never who it was, and never the error's own message, which can quote
/// anything (a title, a name, a file, what someone typed).
///
/// So nothing leaves that `clean` hasn't rebuilt from that short list. Sentry's own collecting
/// (taps, screens, network calls, screenshots, timings) is switched off as well.
///
/// The usage-stats switch in Settings → Help improve Book Worms turns this off too.
enum CrashReports {
    /// Where reports go. Not a secret: it can only add reports, never read them.
    static let dsn = "https://e482bad7dac91c594fa4adc84603d6c3@o4512658282381312.ingest.us.sentry.io/4512658302042112"

    /// Reports waiting to be sent live here, so switching off can delete them.
    private static let folder = URL.cachesDirectory.appending(path: "CrashReports")

    private static let lock = NSLock()
    nonisolated(unsafe) private static var running = false
    /// Handled errors already reported since the app opened, so a failing screen sends one.
    nonisolated(unsafe) private static var reported: Set<String> = []
    private static let reportedLimit = 10

    /// "production" for the App Store, "testflight" for testers, "test" for a development build
    /// asked to try reports out. Nil sends nothing, which is every other development build.
    private static var environment: String? {
        #if DEBUG
        trial == nil ? nil : "test"
        #else
        UsageStats.channel == "testflight" ? "testflight" : "production"
        #endif
    }

    // MARK: On and off

    /// Called first thing when the app opens, before anything that could fail.
    @MainActor
    static func start() {
        guard let environment, !UsageStats.isOff else {
            // Switched off on another device since: anything still waiting here goes too.
            try? FileManager.default.removeItem(at: folder)
            return
        }
        guard !lock.withLock({ running }) else { return }
        SentrySDK.start { options in configure(options, environment: environment) }
        lock.withLock { running = true }
        #if DEBUG
        runTrial()
        #endif
    }

    /// The switch changed: obeyed at once, and reports not sent yet are deleted.
    static func followSwitch() {
        DispatchQueue.main.async {
            if !UsageStats.isOff {
                start()
            } else if lock.withLock({ running }) {
                lock.withLock { running = false }
                SentrySDK.close()
                try? FileManager.default.removeItem(at: folder)
            }
        }
    }

    static func configure(_ options: Options, environment: String) {
        options.dsn = dsn
        options.environment = environment
        options.cacheDirectoryPath = folder.path(percentEncoded: false)
        options.beforeSend = { UsageStats.isOff ? nil : clean($0) }

        // On: crashes, and the system closing the app for using too much memory.
        options.enableCrashHandler = true
        options.enableWatchdogTerminationTracking = true

        // Off: everything that watches what the reader does.
        options.sendDefaultPii = false
        options.enableSwizzling = false
        options.enableAutoBreadcrumbTracking = false
        options.enableNetworkBreadcrumbs = false
        options.maxBreadcrumbs = 0
        options.enableCaptureFailedRequests = false
        options.enableNetworkTracking = false
        options.tracePropagationTargets = []
        options.enableAutoSessionTracking = false
        options.enableAutoPerformanceTracing = false
        options.enableUIViewControllerTracing = false
        options.enableUserInteractionTracing = false
        options.enablePreWarmedAppStartTracing = false
        options.enableFileIOTracing = false
        options.enableCoreDataTracing = false
        options.enableAppHangTracking = false
        options.enableMetrics = false
        options.enableLogs = false
        options.enableMemoryIntrospection = false
        options.attachScreenshot = false
        options.attachViewHierarchy = false
        options.reportAccessibilityIdentifier = false
        options.sendClientReports = false
    }

    // MARK: What the app adds

    /// The screen on show and the layout, so a crash says where the reader was. Both come from
    /// fixed lists (UsageStats.screens, the layout names).
    static func onScreen(_ screen: String, layout: String) {
        guard lock.withLock({ running }) else { return }
        SentrySDK.configureScope { scope in
            scope.setTag(value: screen, key: "screen")
            scope.setTag(value: layout, key: "layout")
        }
    }

    /// An error the app caught and is about to explain to the reader (`ErrorText.reason`).
    /// Only its type and code are sent, once per screen until the app is opened again.
    static func report(_ error: Error) {
        guard lock.withLock({ running }), let fault = fault(error) else { return }
        let key = [fault.type, fault.code, UsageStats.currentScreen].joined(separator: "|")
        let isNew = lock.withLock { reported.count < reportedLimit && reported.insert(key).inserted }
        guard isNew else { return }
        let exception = Exception(value: fault.code, type: fault.type)
        exception.mechanism = Mechanism(type: handledError)
        exception.mechanism?.handled = true
        let event = Event(level: .error)
        event.exceptions = [exception]
        // One issue per fault and screen, whatever line happened to catch it.
        event.fingerprint = [key]
        event.tags = ["code": fault.code]
        SentrySDK.capture(event: event)
    }

    private static let handledError = "handled-error"

    /// An error's type and code, or nil when nothing is broken: no connection, a task that was
    /// stopped, a wrong sign-in code, or one of the app's own errors (they hold a sentence
    /// written for the reader, like "That name is taken.").
    static func fault(_ error: Error) -> (type: String, code: String)? {
        if error is URLError || error is CancellationError || error is AuthError { return nil }
        if let database = error as? PostgrestError {
            return ("PostgrestError", plain(database.code) ?? "none")
        }
        let bridged = error as NSError
        if type(of: error) is NSError.Type || error is CocoaError {
            if bridged.domain == NSURLErrorDomain || (bridged.domain == NSCocoaErrorDomain && bridged.code == NSUserCancelledError) { return nil }
            return (plain(bridged.domain) ?? "NSError", String(bridged.code))
        }
        let type = String(reflecting: type(of: error))
        if type.hasPrefix("Aurora.") { return nil }
        // An enum's case is a word in code. What it carries (a path, a key) stays behind.
        let mirror = Mirror(reflecting: error)
        let word = mirror.displayStyle == .enum ? (mirror.children.first?.label ?? String(describing: error)) : String(bridged.code)
        return (plain(type) ?? "Error", plain(word) ?? String(bridged.code))
    }

    /// The text when it is a name or code as written in code (no spaces), otherwise nil.
    private static func plain(_ text: String?) -> String? {
        guard let text, text.wholeMatch(of: /[A-Za-z0-9_.+-]{1,80}/) != nil else { return nil }
        return text
    }

    // MARK: What leaves the phone

    /// Rebuilds a report from the few things it may hold. Every part of `Event` that could carry
    /// something private is set here, to a checked value or to nothing. The rest are numbers,
    /// yes or no, and Sentry's own names (the time, the level, the app version). A part Sentry
    /// adds later fails CrashReportsTests, which lists them all, until someone decides.
    static func clean(_ event: Event) -> Event {
        event.exceptions = event.exceptions?.map(clean)
        event.threads = event.threads?.map(clean)
        event.debugMeta = event.debugMeta?.map(clean)
        event.context = clean(context: event.context ?? [:])
        event.tags = clean(tags: event.tags ?? [:])
        event.transaction = event.tags?["screen"]
        if event.exceptions?.first?.mechanism?.type != handledError { event.fingerprint = nil }
        event.user = nobody
        event.breadcrumbs = nil
        // Sentry's own copy of what happened before a memory shutdown. Not public, and sent all the same.
        if event.responds(to: Selector(("setSerializedBreadcrumbs:"))) { event.setValue(nil, forKey: "serializedBreadcrumbs") }
        event.request = nil
        event.message = nil
        event.error = nil
        event.extra = nil
        event.modules = nil
        event.stacktrace = nil
        event.logger = nil
        event.serverName = nil
        event.type = nil
        event.startTimestamp = nil
        return event
    }

    /// No one, and an empty place, sent as one: without it Sentry looks up the city and country
    /// of the connection, even when told not to keep its IP address (tried 2026-12-24).
    private static var nobody: Sentry.User {
        let user = Sentry.User()
        user.geo = Geo()
        return user
    }

    private static func clean(_ exception: Exception) -> Exception {
        let type = exception.type ?? ""
        let new = Exception(
            value: knownMessage(exception.value ?? "") ?? "(message left out)",
            type: ["C++ Exception", "Mach Exception", "Signal Exception"].contains(type) ? type : plain(type) ?? "Error"
        )
        if let old = exception.mechanism {
            let mechanism = Mechanism(type: plain(old.type) ?? "crash")
            mechanism.handled = old.handled
            mechanism.synthetic = old.synthetic
            // The system's own words for the crash: EXC_BAD_ACCESS, SIGSEGV and their numbers.
            let meta = MechanismContext()
            meta.signal = old.meta?.signal.map(plainValues)
            meta.machException = old.meta?.machException.map(plainValues)
            mechanism.meta = meta
            new.mechanism = mechanism
        }
        if exception.mechanism?.type == handledError { new.value = plain(exception.value) ?? "" }
        new.threadId = exception.threadId
        new.stacktrace = exception.stacktrace.map(clean)
        return new
    }

    private static func plainValues(_ values: [String: Any]) -> [String: Any] {
        values.filter { $0.value is NSNumber || plain($0.value as? String) != nil }
    }

    private static func clean(_ thread: SentryThread) -> SentryThread {
        let new = SentryThread(threadId: thread.threadId)
        new.crashed = thread.crashed
        new.current = thread.current
        new.isMain = thread.isMain
        new.stacktrace = thread.stacktrace.map(clean)
        return new
    }

    /// Which functions were running, as addresses in the app's own code. Not the values they held.
    private static func clean(_ trace: SentryStacktrace) -> SentryStacktrace {
        SentryStacktrace(frames: trace.frames.map { old in
            let new = Frame()
            new.instructionAddress = old.instructionAddress
            new.symbolAddress = old.symbolAddress
            new.imageAddress = old.imageAddress
            new.function = old.function
            new.package = old.package.map(filePath)
            new.inApp = old.inApp
            new.stackStart = old.stackStart
            return new
        }, registers: [:])
    }

    /// Which copy of the app and of iOS's own libraries, so addresses become names.
    private static func clean(_ image: DebugMeta) -> DebugMeta {
        let new = DebugMeta()
        new.debugID = image.debugID
        new.type = image.type
        new.imageAddress = image.imageAddress
        new.imageVmAddress = image.imageVmAddress
        new.imageSize = image.imageSize
        new.codeFile = image.codeFile.map(filePath)
        return new
    }

    /// The app sits in a folder with an id of its own on each phone: only what's inside it is
    /// kept. iOS's libraries have the same path on every phone.
    static func filePath(_ path: String) -> String {
        if let app = path.firstMatch(of: /[^\/]+\.app\/.*$/) { return "/" + app.output }
        let system = ["/System/", "/usr/lib/", "/private/preboot/", "/Library/Apple/"]
        return system.contains { path.hasPrefix($0) } ? path : (path as NSString).lastPathComponent
    }

    private static let contextKeys: [String: Set<String>] = [
        "device": ["family", "model", "model_id", "arch", "simulator"],
        "os": ["name", "version", "build"],
        "app": ["app_identifier", "app_version", "app_build", "in_foreground"],
    ]

    private static func clean(context: [String: [String: Any]]) -> [String: [String: Any]] {
        var new: [String: [String: Any]] = [:]
        for (part, keys) in contextKeys {
            new[part] = context[part]?.filter { keys.contains($0.key) }
        }
        return new
    }

    private static func clean(tags: [String: String]) -> [String: String] {
        tags.filter { key, value in
            switch key {
            case "screen": UsageStats.screens.contains(value)
            case "layout": ["phone", "folded", "unfolded", "tablet"].contains(value)
            case "code": plain(value) != nil
            default: false
            }
        }
    }

    /// What the system says about a crash, and the fixed sentence sent in its place. First match
    /// wins. Anything else is left out: `fatalError("…")` can say whatever it likes.
    private static let knownMessages: [(contains: String, sentence: String)] = [
        ("Stack overflow", "Ran out of stack"),
        ("Index out of range", "Index out of range"),
        ("beyond bounds", "Index out of range"),
        ("found nil while", "Found nothing where a value was needed"),
        ("ivision by zero", "Divided by zero"),
        ("uplicate", "Two entries with the same key"),
        ("Not enough bits", "Number too big"),
        ("cannot be converted to Int", "Number too big"),
        ("overflow", "Number too big"),
        ("lowerBound", "Range with its ends the wrong way round"),
        ("No Observable object of type", "A screen is missing something it reads"),
        ("No ObservableObject of type", "A screen is missing something it reads"),
        ("Incorrect actor executor", "Ran on the wrong thread"),
        ("must be used from main thread", "Ran on the wrong thread"),
        ("imultaneous accesses", "Two places changed one value at once"),
        ("unrecognized selector", "Called something that is not there"),
        ("invalid number of", "A list changed while it was drawn"),
        ("null pointer", "Read memory that is not there"),
        ("garbage pointer", "Read memory that is not there"),
        ("OS watchdog terminated", "The system closed the app, maybe for using too much memory"),
    ]

    static func knownMessage(_ text: String) -> String? {
        if let known = knownMessages.first(where: { text.contains($0.contains) }) { return known.sentence }
        return text.wholeMatch(of: /(?:Exception \d+, Code \d+, Subcode \d+|Signal \d+, Code \d+)/) == nil ? nil : text
    }

    // MARK: Trying it out

    #if DEBUG
    /// `-crashReports <what>` on a development build: sends real reports, marked "test".
    /// "crash", "overflow", "exception" and "error" go wrong on purpose a moment after opening;
    /// "send" only sends what the last run left. The debugger must not be attached.
    private static var trial: String? { UserDefaults.standard.string(forKey: "crashReports") }

    private static func runTrial() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
            // A private word in every message, to see that it doesn't arrive.
            let secret = "The Night Circus"
            switch trial {
            case "crash": fatalError("Couldn't open \(secret)")
            case "overflow": print(deeper(0))
            case "exception": NSException(name: .invalidArgumentException, reason: secret, userInfo: ["title": secret]).raise()
            case "error": report(DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: secret)))
            default: break
            }
        }
    }

    private static func deeper(_ n: Int) -> Int { withUnsafeTemporaryAllocation(of: Int.self, capacity: 64) { $0[0] = n; return deeper(n + 1) + $0[0] } }
    #endif
}
