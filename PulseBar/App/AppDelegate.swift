import AppKit
import SwiftUI

@MainActor
public final class AppDelegate: NSObject, NSApplicationDelegate {
    private var menuBarController: MenuBarController?

    public func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        _ = MetricsCoordinator.shared
        menuBarController = MenuBarController()
        AppUpdater.shared.startAutomaticChecks()
        UsageReporter.shared.start()
    }

    public func applicationWillTerminate(_ notification: Notification) {
        // Bring back the desktop icons Meeting Mode hid, before the process exits.
        MeetingModeController.shared.deactivate()
        DesktopController.shared.finishPendingChanges()
        PowerController.shared.disableKeepAwake()
        MetricsCoordinator.shared.stopSampling()
    }
}
