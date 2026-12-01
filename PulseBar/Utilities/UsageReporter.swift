import Foundation

/// Sends anonymous usage counts to hevar.net so the developer can see how many
/// Macs run PulseBar.
///
/// Two pings, neither with an identifier:
/// - `install`: once per Mac, the first time a reporting build runs.
/// - `daily`: at most once per UTC day while the app is running.
///
/// Each ping holds only the event name, the app version, the macOS major version and the
/// chip architecture. Turn it off with Settings → Share Anonymous Usage Counts.
@MainActor
public final class UsageReporter {
    public static let shared = UsageReporter()

    static let endpoint = URL(string: "https://hevar.net/pulsebar/ping")!
    static let installReportedKey = "usageInstallReported"
    static let lastDailyDayKey = "usageLastDailyDay"
    private static let recheckInterval: TimeInterval = 60 * 60

    enum Event: String, Codable {
        case install
        case daily
    }

    struct Ping: Codable, Equatable {
        let event: Event
        let version: String
        let os: String
        let arch: String
    }

    typealias Sender = @MainActor (Ping) async -> Bool

    private let defaults: UserDefaults
    private let isEnabled: @MainActor () -> Bool
    private let now: () -> Date
    private let send: Sender
    private var timer: Timer?
    private var isReporting = false

    init(
        defaults: UserDefaults = .standard,
        isEnabled: @escaping @MainActor () -> Bool = { AppSettings.shared.shareUsageCounts },
        now: @escaping () -> Date = Date.init,
        send: Sender? = nil
    ) {
        self.defaults = defaults
        self.isEnabled = isEnabled
        self.now = now
        self.send = send ?? UsageReporter.post
    }

    /// Reports now if due, then re-checks every hour, since PulseBar often runs for days.
    /// Does nothing outside an installed `.app` so `swift run` and tests are never counted.
    public func start() {
        guard Bundle.main.bundleURL.pathExtension == "app", timer == nil else { return }
        Task { await reportIfDue() }
        let timer = Timer(timeInterval: Self.recheckInterval, repeats: true) { _ in
            Task { @MainActor in await UsageReporter.shared.reportIfDue() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    /// Sends whichever pings are due. A ping is marked sent only after the server accepts it,
    /// so a Mac that's offline tries again on the next check.
    func reportIfDue() async {
        guard isEnabled(), !isReporting else { return }
        isReporting = true
        defer { isReporting = false }

        for event in dueEvents() {
            let ping = Ping(event: event, version: Self.appVersion, os: Self.osMajor, arch: Self.arch)
            guard await send(ping) else { return }
            switch event {
            case .install: defaults.set(true, forKey: Self.installReportedKey)
            case .daily: defaults.set(Self.utcDay(now()), forKey: Self.lastDailyDayKey)
            }
        }
    }

    func dueEvents() -> [Event] {
        var events: [Event] = []
        if !defaults.bool(forKey: Self.installReportedKey) { events.append(.install) }
        if defaults.string(forKey: Self.lastDailyDayKey) != Self.utcDay(now()) { events.append(.daily) }
        return events
    }

    static func utcDay(_ date: Date) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    static var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
    }

    static var osMajor: String {
        String(ProcessInfo.processInfo.operatingSystemVersion.majorVersion)
    }

    static var arch: String {
        #if arch(arm64)
        return "arm64"
        #else
        return "x86_64"
        #endif
    }

    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 15
        config.httpCookieAcceptPolicy = .never
        config.httpShouldSetCookies = false
        config.urlCache = nil
        return URLSession(configuration: config)
    }()

    private static func post(_ ping: Ping) async -> Bool {
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("PulseBar", forHTTPHeaderField: "User-Agent")
        guard let body = try? JSONEncoder().encode(ping) else { return false }
        request.httpBody = body
        guard let (_, response) = try? await session.data(for: request),
              let http = response as? HTTPURLResponse else { return false }
        return (200...299).contains(http.statusCode)
    }
}
