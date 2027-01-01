import AppKit
import SwiftUI

/// Which apps use the most CPU, memory or disk. Takes the metric tiles' place
/// after one of them is clicked.
struct ProcessListView: View {
    @Binding var sort: ProcessSort
    let close: () -> Void

    @StateObject private var monitor = ProcessMonitor()
    /// IDs of the apps whose processes are listed under them.
    @State private var expanded: Set<String>
    @State private var hovered: String?
    /// The rows' order while the pointer is over them. Without it, a row could
    /// move away right before a click on Quit and another app would get it.
    @State private var heldOrder: [String]?

    private static let maxRows = 15

    init(sort: Binding<ProcessSort>, expanded: Set<String> = [], close: @escaping () -> Void) {
        _sort = sort
        _expanded = State(initialValue: expanded)
        self.close = close
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Button(action: close) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 11, weight: .bold))
                        .frame(width: 24, height: 24)
                        .background(Color.primary.opacity(0.12), in: Circle())
                        .contentShape(Circle())
                }
                .buttonStyle(PressableButtonStyle())
                .help("Back to the graphs")
                .accessibilityLabel("Back to the graphs")

                Picker("Sort by", selection: $sort) {
                    ForEach(ProcessSort.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }

            rows
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)

            HStack(alignment: .firstTextBaseline) {
                Text(caption)
                    .font(.system(size: 10))
                    .foregroundStyle(DesignTokens.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                Button("Activity Monitor") {
                    NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app"))
                }
                .buttonStyle(.plain)
                .font(.system(size: 10, weight: .semibold))
                .fixedSize()
                .help("Open Activity Monitor")
            }
        }
        .padding(DesignTokens.cardPadding)
        .glassPlatter()
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Processes by \(sort.rawValue)")
        .onChange(of: sort, initial: true) {
            monitor.sort = sort
            heldOrder = nil
        }
        .task { await monitor.run() }
    }

    @ViewBuilder
    private var rows: some View {
        if let current = sort.top(Self.maxRows, of: monitor.usages) {
            let held = ProcessSort.held(heldOrder ?? [], from: monitor.usages)
            let top = held.isEmpty ? current : held
            if top.isEmpty {
                message("None of your apps are using the \(sort == .cpu ? "CPU" : sort.rawValue.lowercased()) right now")
            } else {
                let largest = top.compactMap(sort.value).max() ?? 0
                ScrollView(.vertical) {
                    VStack(spacing: 3) {
                        ForEach(top) { usage in
                            rows(for: usage, largest: largest)
                        }
                    }
                    .onHover { heldOrder = $0 ? top.map(\.id) : nil }
                }
                .scrollIndicators(.automatic)
            }
        } else {
            message("Measuring…")
        }
    }

    /// An app's row, and under it its processes when it is open.
    @ViewBuilder
    private func rows(for usage: ProcessUsage, largest: Double) -> some View {
        let share = { (item: ProcessUsage) in largest > 0 ? (sort.value(of: item) ?? 0) / largest : 0 }
        let isOpen = expanded.contains(usage.id)
        if monitor.canQuit(usage) {
            let isQuitting = monitor.quitting.contains(usage.id)
            let showsQuit = isQuitting || hovered == usage.id
            row(for: usage, share: share(usage), isOpen: isOpen, trailingInset: showsQuit ? QuitButton.width + 6 : 0)
                // On top of the row, which is a button itself.
                .overlay(alignment: .trailing) {
                    if showsQuit {
                        QuitButton(name: usage.name, isQuitting: isQuitting) { monitor.quit(usage) }
                            .padding(.trailing, 4)
                    }
                }
                .onHover { inside in
                    if inside { hovered = usage.id } else if hovered == usage.id { hovered = nil }
                }
                .accessibilityAction(named: "Quit \(usage.name)") { monitor.quit(usage) }
        } else {
            row(for: usage, share: share(usage), isOpen: isOpen, trailingInset: 0)
        }

        if isOpen, usage.processes.count > 1 {
            ForEach(sort.heaviestFirst(usage.processes)) { process in
                SubprocessRow(
                    process: process,
                    value: sort.value(of: process) == nil ? "—" : text(for: process),
                    share: share(process),
                    tint: tint
                )
            }
        }
    }

    @ViewBuilder
    private func row(for usage: ProcessUsage, share: Double, isOpen: Bool, trailingInset: CGFloat) -> some View {
        if usage.processes.count > 1 {
            Button {
                if isOpen { expanded.remove(usage.id) } else { expanded.insert(usage.id) }
            } label: {
                ProcessRow(usage: usage, value: text(for: usage), share: share, tint: tint, isOpen: isOpen, trailingInset: trailingInset)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(isOpen ? "Hide its processes" : "Show its \(usage.processes.count) processes")
            .accessibilityLabel("\(usage.name), \(text(for: usage)), \(usage.processes.count) processes")
            .accessibilityValue(isOpen ? "Expanded" : "Collapsed")
        } else {
            ProcessRow(usage: usage, value: text(for: usage), share: share, tint: tint, trailingInset: trailingInset)
        }
    }

    private func message(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(DesignTokens.secondaryText)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func text(for usage: ProcessUsage) -> String {
        switch sort {
        case .cpu: return Formatters.formatPercentage(usage.cpuPercent ?? 0, precision: 1)
        case .memory: return Formatters.formatBytes(usage.memoryBytes)
        case .disk: return Formatters.formatRate(usage.diskBytesPerSec ?? 0)
        }
    }

    private var caption: String {
        switch sort {
        case .cpu: return "Share of all cores together, helpers included."
        case .memory: return "Helpers included."
        case .disk: return "Reading and writing. macOS hides this for system processes."
        }
    }

    private var tint: Color {
        switch sort {
        case .cpu: return DesignTokens.cpuUser
        case .memory: return DesignTokens.memory
        case .disk: return DesignTokens.storage
        }
    }
}

private struct ProcessRow: View {
    let usage: ProcessUsage
    let value: String
    /// Compared with the top row (0–1).
    let share: Double
    let tint: Color
    /// Nil when there is nothing to open.
    var isOpen: Bool?
    /// Room for the Quit button.
    var trailingInset: CGFloat = 0

    var body: some View {
        HStack(spacing: 8) {
            icon
                .frame(width: 16, height: 16)
            Text(usage.name)
                .font(.system(size: 11, weight: .medium))
                .lineLimit(1)
                .truncationMode(.middle)
            if let isOpen {
                HStack(spacing: 3) {
                    Text("\(usage.processes.count)")
                    Image(systemName: isOpen ? "chevron.down" : "chevron.right")
                        .font(.system(size: 7, weight: .bold))
                        .frame(width: 8)
                }
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(DesignTokens.secondaryText)
                .padding(.horizontal, 5)
                .padding(.vertical, 1)
                .background(Color.primary.opacity(0.08), in: Capsule())
            }
            Spacer(minLength: 8)
            Text(value)
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .fixedSize()
        }
        .foregroundStyle(.primary)
        .padding(.horizontal, 8)
        .padding(.trailing, trailingInset)
        .frame(height: 24)
        .background(alignment: .leading) { ShareBar(share: share, color: tint.opacity(0.22)) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(usage.name), \(value)")
    }

    @ViewBuilder
    private var icon: some View {
        if let path = usage.appPath {
            Image(nsImage: ProcessIcons.icon(forApp: path))
                .resizable()
        } else {
            Image(systemName: "gearshape")
                .font(.system(size: 11))
                .foregroundStyle(DesignTokens.secondaryText)
        }
    }
}

private struct QuitButton: View {
    static let width: CGFloat = 40

    let name: String
    let isQuitting: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Group {
                if isQuitting {
                    ProgressView().controlSize(.mini)
                } else {
                    Text("Quit")
                }
            }
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(.primary)
            .frame(width: Self.width, height: 18)
            .background(Color.primary.opacity(0.14), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(PressableButtonStyle())
        .disabled(isQuitting)
        .help("Quit \(name). It can still ask you to save.")
        .accessibilityLabel(isQuitting ? "Quitting \(name)" : "Quit \(name)")
    }
}

/// One process of an open app, indented under it.
private struct SubprocessRow: View {
    let process: ProcessUsage
    let value: String
    let share: Double
    let tint: Color

    var body: some View {
        HStack(spacing: 6) {
            Text(process.name)
                .lineLimit(1)
                .truncationMode(.middle)
            // Tells apart helpers with the same name, and finds them in Activity Monitor.
            Text(process.id)
                .font(.system(size: 9))
                .foregroundStyle(DesignTokens.secondaryText)
                .fixedSize()
            Spacer(minLength: 8)
            Text(value)
                .fixedSize()
        }
        .font(.system(size: 10, weight: .medium))
        .monospacedDigit()
        .foregroundStyle(.primary)
        .padding(.horizontal, 8)
        .frame(height: 20)
        .background(alignment: .leading) { ShareBar(share: share, color: tint.opacity(0.12)) }
        .padding(.leading, 24)
        .help("\(process.name), process ID \(process.id)")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(process.name), process \(process.id), \(value)")
    }
}

private struct ShareBar: View {
    let share: Double
    let color: Color

    var body: some View {
        GeometryReader { geo in
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(color)
                .frame(width: max(6, geo.size.width * min(1, max(0, share))))
        }
    }
}

@MainActor
private enum ProcessIcons {
    private static let cache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 60
        return cache
    }()

    static func icon(forApp path: String) -> NSImage {
        if let hit = cache.object(forKey: path as NSString) { return hit }
        let icon = NSWorkspace.shared.icon(forFile: path)
        icon.size = NSSize(width: 16, height: 16)
        cache.setObject(icon, forKey: path as NSString)
        return icon
    }
}
