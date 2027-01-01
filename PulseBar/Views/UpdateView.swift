import AppKit
import SwiftUI

/// The "new version available" window: what changed, then install with live progress.
struct UpdateView: View {
    let info: AppUpdater.UpdateInfo
    @ObservedObject var updater: AppUpdater
    let close: () -> Void

    private static let maxVisibleNotes = 6

    var body: some View {
        VStack(spacing: 0) {
            header
                .padding(.top, 30)
                .padding(.horizontal, 28)

            notesCard
                .padding(.horizontal, 22)
                .padding(.top, 20)

            footer
                .padding(.horizontal, 22)
                .padding(.top, 18)
                .padding(.bottom, 22)
                .frame(minHeight: 44)
        }
        .frame(width: 460)
        .background(VisualEffectBackground().ignoresSafeArea())
        .animation(.easeInOut(duration: 0.2), value: phase)
    }

    // MARK: - Header

    private var header: some View {
        VStack(spacing: 12) {
            Image(nsImage: AppIcon.applicationImage ?? NSApp.applicationIconImage)
                .resizable()
                .interpolation(.high)
                .frame(width: 80, height: 80)
                .shadow(color: .black.opacity(0.22), radius: 12, y: 6)
                .accessibilityHidden(true)

            VStack(spacing: 5) {
                Text("Update Available")
                    .font(.system(size: 11, weight: .semibold))
                    .textCase(.uppercase)
                    .tracking(0.8)
                    .foregroundStyle(.tint)
                Text("PulseBar \(info.version)")
                    .font(.system(size: 24, weight: .bold, design: .rounded))
            }

            HStack(spacing: 8) {
                VersionPill(text: updater.currentVersion, isNew: false)
                Image(systemName: "arrow.right")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(DesignTokens.secondaryText)
                VersionPill(text: info.version, isNew: true)
                if let date = info.publishedAt {
                    Text("Released \(date.formatted(.dateTime.day().month(.abbreviated).year()))")
                        .font(.callout)
                        .foregroundStyle(DesignTokens.secondaryText)
                        .padding(.leading, 4)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("From version \(updater.currentVersion) to \(info.version)")
        }
    }

    // MARK: - What's new

    private var notes: [String] {
        info.notes.isEmpty ? ["Fixes and improvements."] : info.notes
    }

    private var notesCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("What’s New", systemImage: "sparkles")
                    .font(.headline)
                    .labelStyle(.titleAndIcon)
                Spacer()
                Button {
                    NSWorkspace.shared.open(info.releasePageURL)
                } label: {
                    Text("Release Page")
                    Image(systemName: "arrow.up.right")
                }
                .buttonStyle(.link)
                .font(.callout)
            }

            if notes.count > Self.maxVisibleNotes {
                ScrollView {
                    notesList.padding(.trailing, 8)
                }
                .frame(height: 176)
            } else {
                notesList
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
            shape.fill(.primary.opacity(0.05))
            shape.strokeBorder(.primary.opacity(0.09))
        }
    }

    private var notesList: some View {
        VStack(alignment: .leading, spacing: 9) {
            ForEach(Array(notes.enumerated()), id: \.offset) { _, note in
                HStack(alignment: .firstTextBaseline, spacing: 9) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.tint)
                    Text(note)
                        .font(.body)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .textSelection(.enabled)
    }

    // MARK: - Footer

    private enum Phase: Equatable {
        case ready, downloading, installing, failed
    }

    private var phase: Phase {
        switch updater.status {
        case .downloading: return .downloading
        case .installing: return .installing
        case .failed: return .failed
        default: return .ready
        }
    }

    @ViewBuilder
    private var footer: some View {
        switch updater.status {
        case .downloading(let fraction):
            progressRow(title: "Downloading…", fraction: fraction)
        case .installing:
            progressRow(title: "Installing. PulseBar will reopen in a moment.", fraction: nil)
        case .failed(let message):
            VStack(alignment: .leading, spacing: 12) {
                Label(message, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    Spacer()
                    Button("Close", action: close)
                        .keyboardShortcut(.cancelAction)
                    Button("Try Again") { updater.installUpdate(info) }
                        .buttonStyle(.borderedProminent)
                        .keyboardShortcut(.defaultAction)
                }
                .controlSize(.large)
            }
        default:
            HStack(spacing: 10) {
                Button("Skip This Version") {
                    updater.skipVersion(info.version)
                    close()
                }
                .buttonStyle(.plain)
                .font(.callout)
                .foregroundStyle(DesignTokens.secondaryText)

                Spacer()

                Button("Later", action: close)
                    .keyboardShortcut(.cancelAction)
                Button("Install Update") { updater.installUpdate(info) }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
            }
            .controlSize(.large)
        }
    }

    private func progressRow(title: String, fraction: Double?) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title)
                    .font(.callout.weight(.medium))
                Spacer()
                if let fraction {
                    Text(fraction, format: .percent.precision(.fractionLength(0)))
                        .font(.callout)
                        .monospacedDigit()
                        .foregroundStyle(DesignTokens.secondaryText)
                }
            }
            if let fraction {
                ProgressView(value: fraction)
            } else {
                ProgressView()
                    .progressViewStyle(.linear)
            }
        }
    }
}

private struct VersionPill: View {
    let text: String
    let isNew: Bool

    var body: some View {
        Text(text)
            .font(.system(size: 12, weight: .semibold, design: .rounded))
            .monospacedDigit()
            .padding(.horizontal, 9)
            .padding(.vertical, 3)
            .foregroundStyle(isNew ? AnyShapeStyle(.white) : AnyShapeStyle(DesignTokens.secondaryText))
            .background(
                Capsule().fill(isNew ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.quaternary))
            )
    }
}

/// Frosted window background, matching the Settings window.
private struct VisualEffectBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .popover
        view.blendingMode = .behindWindow
        view.state = .followsWindowActiveState
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

/// Owns the single update window.
@MainActor
final class UpdateWindowController: NSObject, NSWindowDelegate {
    static let shared = UpdateWindowController()

    private var window: NSWindow?
    private var host: NSHostingController<UpdateView>?

    var isOpen: Bool { window != nil }

    /// - Parameter takingFocus: False for automatic prompts, which appear on top
    ///   without taking the keyboard from the app in use.
    func show(_ info: AppUpdater.UpdateInfo, takingFocus: Bool = true) {
        let view = UpdateView(info: info, updater: .shared) { [weak self] in self?.window?.close() }

        if let window, let host {
            host.rootView = view
            present(window, takingFocus: takingFocus)
            return
        }

        let host = NSHostingController(rootView: view)
        host.sizingOptions = [.preferredContentSize]

        let window = NSWindow(contentViewController: host)
        window.styleMask = [.titled, .closable, .fullSizeContentView]
        window.title = "Software Update"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()

        self.window = window
        self.host = host
        present(window, takingFocus: takingFocus)
    }

    private func present(_ window: NSWindow, takingFocus: Bool) {
        if takingFocus {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
        } else {
            window.orderFrontRegardless()
        }
    }

    func windowWillClose(_ notification: Notification) {
        window = nil
        host = nil
    }
}
