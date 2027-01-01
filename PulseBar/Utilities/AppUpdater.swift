import AppKit
import Foundation

/// Checks GitHub Releases and can download + replace the installed `.app`.
@MainActor
public final class AppUpdater: ObservableObject {
    public static let shared = AppUpdater()

    public enum Status: Equatable {
        case idle
        case checking
        case upToDate
        case available(UpdateInfo)
        case downloading(Double)
        case installing
        case failed(String)
    }

    public struct UpdateInfo: Equatable {
        public let version: String
        public let tagName: String
        /// One entry per change, parsed from the release body by `ReleaseNotes`.
        public let notes: [String]
        public let publishedAt: Date?
        public let downloadURL: URL
        public let releasePageURL: URL
    }

    private static let releasesAPI = URL(string: "https://api.github.com/repos/Hevarh1/PulseBar/releases/latest")!
    private static let skippedVersionKey = "skippedUpdateVersion"
    private static let lastCheckKey = "lastUpdateCheckAt"
    private static let zipAssetName = "PulseBar.app.zip"
    private static let minimumCheckInterval: TimeInterval = 60 * 60 * 6
    /// How often to look whether a check is due. Also the retry delay after a failed one.
    private static let recheckInterval: TimeInterval = 60 * 60
    /// After "Later", wait this long before showing the same version again.
    private static let promptInterval: TimeInterval = 60 * 60 * 24

    @Published public private(set) var status: Status = .idle
    private var downloadObservation: NSKeyValueObservation?
    private var checkTimer: Timer?
    private var lastPrompt: (version: String, date: Date)?

    private let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 60 * 10
        config.httpAdditionalHeaders = [
            "Accept": "application/vnd.github+json",
            "User-Agent": "PulseBar-Updater"
        ]
        return URLSession(configuration: config)
    }()

    private init() {}

    public var currentVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
    }

    /// Checks shortly after launch, then keeps checking while the app runs,
    /// since PulseBar often stays open for weeks.
    public func startAutomaticChecks() {
        guard checkTimer == nil else { return }
        Task {
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            await checkAutomaticallyIfDue()
        }
        let timer = Timer(timeInterval: Self.recheckInterval, repeats: true) { _ in
            Task { @MainActor in await AppUpdater.shared.checkAutomaticallyIfDue() }
        }
        RunLoop.main.add(timer, forMode: .common)
        checkTimer = timer
    }

    private func checkAutomaticallyIfDue() async {
        let last = UserDefaults.standard.object(forKey: Self.lastCheckKey) as? Date
        guard AppSettings.shared.checkForUpdatesAutomatically,
              Self.isCheckDue(last: last, now: Date()),
              // Don't change the status under an update window someone is reading.
              !UpdateWindowController.shared.isOpen else { return }
        await checkForUpdates(interactive: false)
    }

    static func isCheckDue(last: Date?, now: Date) -> Bool {
        guard let last else { return true }
        // A date in the future means the clock was changed.
        return last > now || now.timeIntervalSince(last) >= minimumCheckInterval
    }

    static func shouldPrompt(
        version: String,
        skipped: String?,
        lastPrompt: (version: String, date: Date)?,
        now: Date
    ) -> Bool {
        if version == skipped { return false }
        guard let lastPrompt, lastPrompt.version == version else { return true }
        return now.timeIntervalSince(lastPrompt.date) >= promptInterval
    }

    public func checkForUpdates(interactive: Bool) async {
        if case .downloading = status { return }
        if case .installing = status { return }
        if case .checking = status { return }

        let previousStatus = status
        status = .checking
        do {
            let info = try await fetchLatestUpdate()
            UserDefaults.standard.set(Date(), forKey: Self.lastCheckKey)

            guard Version.compare(info.version, currentVersion) == .orderedDescending else {
                status = .upToDate
                if interactive {
                    presentAlert(
                        title: "You’re up to date",
                        message: "PulseBar \(currentVersion) is the latest release."
                    )
                }
                return
            }

            status = .available(info)
            let skipped = UserDefaults.standard.string(forKey: Self.skippedVersionKey)
            if interactive || Self.shouldPrompt(version: info.version, skipped: skipped, lastPrompt: lastPrompt, now: Date()) {
                lastPrompt = (info.version, Date())
                // An automatic prompt must not take the keyboard: Return installs.
                UpdateWindowController.shared.show(info, takingFocus: interactive)
            }
        } catch {
            guard interactive else {
                // Nobody asked, and it is retried within the hour.
                status = previousStatus
                return
            }
            let message = error.localizedDescription
            status = .failed(message)
            presentAlert(title: "Update Check Failed", message: message)
        }
    }

    public func installUpdate(_ info: UpdateInfo) {
        guard let installedApp = installedAppURL() else {
            presentAlert(
                title: "Can’t Install Update",
                message: "Updates only work from an installed PulseBar.app (not `swift run`). Download the release and replace the app once, then in-app updates will work."
            )
            return
        }
        // Find out now, not after quitting, that the app can't be replaced.
        guard Self.canReplace(appAt: installedApp) else {
            presentAlert(
                title: "Can’t Install Update",
                message: "PulseBar can’t replace itself where it is now. Quit PulseBar, move it to your Applications folder, open it from there and try again."
            )
            return
        }

        Task { await downloadAndInstall(info) }
    }

    public func skipVersion(_ version: String) {
        UserDefaults.standard.set(version, forKey: Self.skippedVersionKey)
        status = .idle
    }

    /// Shows the update window again, e.g. from Settings.
    public func showAvailableUpdate() {
        if case .available(let info) = status {
            UpdateWindowController.shared.show(info)
        }
    }

    public func openReleasePage(_ info: UpdateInfo) {
        NSWorkspace.shared.open(info.releasePageURL)
    }

    // MARK: - Network

    private func fetchLatestUpdate() async throws -> UpdateInfo {
        var request = URLRequest(url: Self.releasesAPI)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")

        let (data, response) = try await session.data(for: request)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw UpdateError.httpStatus(http.statusCode)
        }

        let release = try JSONDecoder().decode(GitHubRelease.self, from: data)
        let version = Version.normalize(release.tagName)
        guard let asset = release.assets.first(where: { $0.name == Self.zipAssetName })
                ?? release.assets.first(where: { $0.name.hasSuffix(".zip") }),
              let downloadURL = URL(string: asset.browserDownloadURL) else {
            throw UpdateError.missingAsset
        }
        guard let pageURL = URL(string: release.htmlURL) else {
            throw UpdateError.badReleaseURL
        }

        return UpdateInfo(
            version: version,
            tagName: release.tagName,
            notes: ReleaseNotes.parse(release.body ?? ""),
            publishedAt: release.publishedAt.flatMap { ISO8601DateFormatter().date(from: $0) },
            downloadURL: downloadURL,
            releasePageURL: pageURL
        )
    }

    private func downloadAndInstall(_ info: UpdateInfo) async {
        status = .downloading(0)

        do {
            let zipURL = try await download(from: info.downloadURL)
            status = .downloading(1)

            status = .installing
            let extractedApp = try extractApp(from: zipURL)
            // Refuse anything not signed by PulseBar's Developer ID before it
            // can replace the installed app.
            try await Task.detached(priority: .userInitiated) {
                try UpdateSignatureVerifier.verify(appAt: extractedApp)
            }.value
            guard Self.runsOnThisMac(appAt: extractedApp) else {
                throw UpdateError.unsupportedProcessor
            }
            try stageReplacement(newApp: extractedApp)
            UserDefaults.standard.set(nil, forKey: Self.skippedVersionKey)
            // Replacement script relaunches after we quit.
            NSApp.terminate(nil)
        } catch {
            // The update window (or Settings) shows the message with a Try Again button.
            status = .failed(error.localizedDescription)
        }
    }

    /// Downloads the zip, publishing real progress through `status` as bytes arrive.
    private func download(from url: URL) async throws -> URL {
        let dest = FileManager.default.temporaryDirectory
            .appendingPathComponent("PulseBar-update-\(UUID().uuidString).zip")
        defer { downloadObservation = nil }

        return try await withCheckedThrowingContinuation { continuation in
            let task = session.downloadTask(with: url) { tempURL, response, error in
                // The temporary file is deleted when this handler returns, so move it here.
                if let error {
                    continuation.resume(throwing: error)
                } else if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                    continuation.resume(throwing: UpdateError.httpStatus(http.statusCode))
                } else if let tempURL {
                    do {
                        try FileManager.default.moveItem(at: tempURL, to: dest)
                        continuation.resume(returning: dest)
                    } catch {
                        continuation.resume(throwing: error)
                    }
                } else {
                    continuation.resume(throwing: UpdateError.downloadFailed)
                }
            }
            downloadObservation = task.progress.observe(\.fractionCompleted) { progress, _ in
                let fraction = progress.fractionCompleted
                Task { @MainActor in
                    // Arrives for every chunk; the window only shows whole percents.
                    guard case .downloading(let shown) = AppUpdater.shared.status,
                          Int(fraction * 100) > Int(shown * 100) else { return }
                    AppUpdater.shared.status = .downloading(fraction)
                }
            }
            task.resume()
        }
    }

    private func extractApp(from zipURL: URL) throws -> URL {
        let fm = FileManager.default
        let extractDir = fm.temporaryDirectory.appendingPathComponent("PulseBar-extract-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: extractDir, withIntermediateDirectories: true)

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        proc.arguments = ["-x", "-k", zipURL.path, extractDir.path]
        try proc.run()
        proc.waitUntilExit()
        guard proc.terminationStatus == 0 else {
            throw UpdateError.extractFailed
        }

        if let direct = Optional(extractDir.appendingPathComponent("PulseBar.app")),
           fm.fileExists(atPath: direct.path) {
            return direct
        }

        let kids = try fm.contentsOfDirectory(at: extractDir, includingPropertiesForKeys: nil)
        if let app = kids.first(where: { $0.pathExtension == "app" }) {
            return app
        }
        throw UpdateError.extractFailed
    }

    private func installedAppURL() -> URL? {
        let url = Bundle.main.bundleURL
        // Packaged app, or Contents/MacOS → …/PulseBar.app
        if url.pathExtension == "app" { return url }
        if url.lastPathComponent == "MacOS",
           url.deletingLastPathComponent().deletingLastPathComponent().pathExtension == "app" {
            return url.deletingLastPathComponent().deletingLastPathComponent()
        }
        return nil
    }

    /// False when the folder is read-only, including the hidden read-only copy
    /// macOS runs when a downloaded app is opened without being moved first.
    static func canReplace(appAt url: URL) -> Bool {
        !url.path.contains("/AppTranslocation/")
            && FileManager.default.isWritableFile(atPath: url.deletingLastPathComponent().path)
    }

    /// Releases are built for Apple silicon only, so an Intel Mac (running a copy
    /// built from source) must not swap its working app for one that can't open.
    static func runsOnThisMac(appAt url: URL) -> Bool {
        let architectures = Bundle(url: url)?.executableArchitectures?.map(\.intValue) ?? []
        return architectures.contains { supportedArchitectures.contains($0) }
    }

    private static let supportedArchitectures: [Int] = {
        #if arch(arm64)
        return [NSBundleExecutableArchitectureARM64]
        #else
        var isAppleSilicon: Int32 = 0
        var size = MemoryLayout<Int32>.size
        let status = sysctlbyname("hw.optional.arm64", &isAppleSilicon, &size, nil, 0)
        return status == 0 && isAppleSilicon == 1
            ? [NSBundleExecutableArchitectureARM64, NSBundleExecutableArchitectureX86_64]
            : [NSBundleExecutableArchitectureX86_64]
        #endif
    }()

    private func stageReplacement(newApp: URL) throws {
        guard let destination = installedAppURL() else {
            throw UpdateError.notBundledApp
        }

        let fm = FileManager.default
        let scriptURL = fm.temporaryDirectory.appendingPathComponent("pulsebar-update-\(UUID().uuidString).sh")
        let pid = ProcessInfo.processInfo.processIdentifier

        let script = Self.replacementScript(pid: pid, source: newApp, destination: destination)
        try script.write(to: scriptURL, atomically: true, encoding: .utf8)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scriptURL.path)

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/bin/bash")
        proc.arguments = [scriptURL.path]
        proc.standardOutput = FileHandle.nullDevice
        proc.standardError = FileHandle.nullDevice
        try proc.run()
    }

    /// Waits for the app to quit, swaps in the new version and reopens it.
    ///
    /// The new app is copied next to the old one first and the old one is only
    /// moved aside, so if any step fails the old version is still there. Either
    /// way the app is opened again.
    static func replacementScript(
        pid: Int32,
        source: URL,
        destination: URL,
        openCommand: String = "/usr/bin/open"
    ) -> String {
        """
        #!/bin/bash
        PID="\(pid)"
        SRC=\(shellEscape(source.path))
        DST=\(shellEscape(destination.path))
        STAGED="$(dirname "$DST")/.PulseBar-new-$$.app"
        OLD="$(dirname "$DST")/.PulseBar-old-$$.app"
        while kill -0 "$PID" 2>/dev/null; do sleep 0.2; done
        sleep 0.4
        if /usr/bin/ditto "$SRC" "$STAGED" && mv "$DST" "$OLD"; then
          if mv "$STAGED" "$DST"; then
            rm -rf "$OLD"
          else
            mv "$OLD" "$DST"
          fi
        fi
        rm -rf "$STAGED"
        \(openCommand) "$DST"
        rm -f -- "$0"
        """
    }

    // MARK: - UI

    private func presentAlert(title: String, message: String) {
        UtilityFeedback.showInfo(title: title, message: message)
    }

    private static func shellEscape(_ path: String) -> String {
        "'" + path.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}

// MARK: - Version helpers

enum Version {
    static func normalize(_ tagOrVersion: String) -> String {
        var s = tagOrVersion.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.lowercased().hasPrefix("v") {
            s.removeFirst()
        }
        return s
    }

    static func compare(_ lhs: String, _ rhs: String) -> ComparisonResult {
        let a = components(normalize(lhs))
        let b = components(normalize(rhs))
        let count = max(a.count, b.count)
        for i in 0..<count {
            let l = i < a.count ? a[i] : 0
            let r = i < b.count ? b[i] : 0
            if l < r { return .orderedAscending }
            if l > r { return .orderedDescending }
        }
        return .orderedSame
    }

    private static func components(_ version: String) -> [Int] {
        version.split(separator: ".").map { part in
            let digits = part.prefix(while: { $0.isNumber })
            return Int(digits) ?? 0
        }
    }
}

// MARK: - GitHub models

private struct GitHubRelease: Decodable {
    let tagName: String
    let htmlURL: String
    let body: String?
    let publishedAt: String?
    let assets: [GitHubAsset]

    enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
        case htmlURL = "html_url"
        case body
        case publishedAt = "published_at"
        case assets
    }
}

private struct GitHubAsset: Decodable {
    let name: String
    let browserDownloadURL: String

    enum CodingKeys: String, CodingKey {
        case name
        case browserDownloadURL = "browser_download_url"
    }
}

private enum UpdateError: LocalizedError {
    case httpStatus(Int)
    case missingAsset
    case badReleaseURL
    case downloadFailed
    case extractFailed
    case notBundledApp
    case unsupportedProcessor

    var errorDescription: String? {
        switch self {
        case .httpStatus(let code): return "GitHub returned HTTP \(code)."
        case .missingAsset: return "The latest release has no PulseBar.app.zip asset."
        case .badReleaseURL: return "Invalid release page URL."
        case .downloadFailed: return "The download failed."
        case .extractFailed: return "Couldn’t unpack the update archive."
        case .notBundledApp: return "PulseBar isn’t running from an installed .app."
        case .unsupportedProcessor:
            return "This release doesn’t run on this Mac’s processor, so it wasn’t installed. On an Intel Mac, update by building PulseBar from source."
        }
    }
}
