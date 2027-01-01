import AppKit
import SwiftUI

/// Which apps use the most CPU, memory or disk. Takes the metric tiles' place
/// after one of them is clicked.
struct ProcessListView: View {
    @Binding var sort: ProcessSort
    let close: () -> Void

    @StateObject private var monitor = ProcessMonitor()

    private static let maxRows = 15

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
        .onChange(of: sort, initial: true) { monitor.sort = sort }
        .task { await monitor.run() }
    }

    @ViewBuilder
    private var rows: some View {
        if let top = sort.top(Self.maxRows, of: monitor.usages) {
            if top.isEmpty {
                message("None of your apps are using the \(sort == .cpu ? "CPU" : sort.rawValue.lowercased()) right now")
            } else {
                let largest = top.first.flatMap(sort.value) ?? 0
                ScrollView(.vertical) {
                    VStack(spacing: 3) {
                        ForEach(top) { usage in
                            ProcessRow(
                                usage: usage,
                                value: text(for: usage),
                                share: largest > 0 ? (sort.value(of: usage) ?? 0) / largest : 0,
                                tint: tint
                            )
                        }
                    }
                }
                .scrollIndicators(.automatic)
            }
        } else {
            message("Measuring…")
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

    var body: some View {
        HStack(spacing: 8) {
            icon
                .frame(width: 16, height: 16)
            Text(usage.name)
                .font(.system(size: 11, weight: .medium))
                .lineLimit(1)
                .truncationMode(.middle)
            if usage.processCount > 1 {
                Text("\(usage.processCount)")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(DesignTokens.secondaryText)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(Color.primary.opacity(0.08), in: Capsule())
                    .help("\(usage.processCount) processes")
            }
            Spacer(minLength: 8)
            Text(value)
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .fixedSize()
        }
        .foregroundStyle(.primary)
        .padding(.horizontal, 8)
        .frame(height: 24)
        .background(alignment: .leading) {
            GeometryReader { geo in
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(tint.opacity(0.22))
                    .frame(width: max(6, geo.size.width * min(1, max(0, share))))
            }
        }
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
