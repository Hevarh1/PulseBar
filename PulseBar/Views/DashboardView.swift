import SwiftUI
import AppKit

public struct DashboardView: View {
    @ObservedObject private var coordinator = MetricsCoordinator.shared
    @ObservedObject private var settings = AppSettings.shared
    @ObservedObject private var shortcut = DashboardShortcut.shared

    /// Order matters: tiles pair up in rows, so the graph tiles sit together
    /// and Fan sits next to Storage. On a fanless Mac, Battery takes Fan's place.
    private enum Tile: CaseIterable {
        case cpu, memory, network, gpu, storage, fan, battery
    }

    @State private var processSort: ProcessSort
    @State private var isShowingProcesses: Bool
    @State private var tilesHeight: CGFloat = 440

    public init() {
        self.init(showingProcesses: nil)
    }

    init(showingProcesses sort: ProcessSort?) {
        _processSort = State(initialValue: sort ?? .cpu)
        _isShowingProcesses = State(initialValue: sort != nil)
    }

    public var body: some View {
        let snapshot = coordinator.currentSnapshot

        // No background of our own: on macOS 26+ the tiles float over the
        // desktop (DashboardPanel); on 14–15 they sit on the popover.
        GlassGroup {
            VStack(spacing: DesignTokens.sectionSpacing) {
                header(snapshot: snapshot)
                    .revealOnOpen(order: 0)

                tilesOrProcesses(snapshot)
                    .revealOnOpen(order: 1)

                if settings.showUtilityGrid {
                    UtilityGrid()
                        .revealOnOpen(order: 2)
                }

                footer
                    .revealOnOpen(order: 3)
            }
            .padding(DesignTokens.contentPadding)
            .fixedSize(horizontal: false, vertical: true)
        }
        .frame(width: DesignTokens.popoverWidth)
        // No per-sample SwiftUI animations here: SwiftUI re-rasterizes the
        // dashboard on the CPU every frame of any animation, so pulses, rolling
        // digits or tick transitions kept the main thread 25-80% busy. PulseDot
        // and RollingNumber animate with Core Animation instead.
    }

    // MARK: - Header

    private func header(snapshot: SystemSnapshot) -> some View {
        HStack(alignment: .center, spacing: 10) {
            if let appIcon = AppIcon.dashboardIcon {
                Image(nsImage: appIcon)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 28, height: 28)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .accessibilityHidden(true)
            }

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text("PulseBar")
                        .font(.system(size: 14, weight: .bold))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                    liveBadge
                        .fixedSize()
                }
                HStack(spacing: 6) {
                    Text(snapshot.cpu.chipModel)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(DesignTokens.secondaryText)
                        .lineLimit(1)
                    if shortcut.isRegistered {
                        ShortcutKeycap(shortcut: DashboardShortcut.shortcut)
                            .help("Press \(DashboardShortcut.shortcut.displayString) anywhere to show or hide PulseBar")
                    }
                }
            }
            .layoutPriority(1)

            Spacer(minLength: 6)

            statusItems(snapshot)
                .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.leading, 12)
        .padding(.trailing, 16)
        .frame(height: DesignTokens.headerHeight)
        .glassSurface(in: Capsule())
    }

    private var liveBadge: some View {
        HStack(spacing: 4) {
            PulseDot(tick: coordinator.sampleTick)
                .frame(width: 6, height: 6)
            Text("LIVE")
                .font(.system(size: 10, weight: .bold))
                .tracking(0.6)
        }
        .foregroundStyle(.primary)
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .background(DesignTokens.accent.opacity(0.18), in: Capsule())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Live")
    }

    /// Temperature, battery and uptime.
    private func statusItems(_ snapshot: SystemSnapshot) -> some View {
        HStack(spacing: 10) {
            if let temp = snapshot.thermal.temperatureCelsius {
                let text = Formatters.formatTemperature(temp, unit: settings.temperatureUnit)
                statusItem(
                    icon: thermometerSymbol(snapshot.thermal.thermalState),
                    text: text,
                    tint: AnyShapeStyle(thermalColor(snapshot.thermal.thermalState)),
                    label: "Temperature",
                    spokenValue: "\(text), \(snapshot.thermal.thermalState.rawValue)",
                    paletteLevel: true
                )
            }

            if snapshot.battery.isPresent {
                statusItem(
                    icon: batterySymbol(snapshot.battery),
                    text: "\(snapshot.battery.percentage)%",
                    tint: snapshot.battery.percentage < 20
                        ? AnyShapeStyle(Color.red)
                        : AnyShapeStyle(DesignTokens.secondaryText),
                    label: "Battery"
                )
            }

            statusItem(
                icon: "clock",
                text: Formatters.formatUptime(seconds: snapshot.uptime.uptimeSeconds),
                tint: AnyShapeStyle(DesignTokens.secondaryText),
                label: "Uptime"
            )
        }
    }

    private func statusItem(
        icon: String,
        text: String,
        tint: AnyShapeStyle,
        label: String,
        spokenValue: String? = nil,
        paletteLevel: Bool = false
    ) -> some View {
        HStack(spacing: 4) {
            Group {
                if paletteLevel {
                    // The level stays legible; the outline carries the state color.
                    Image(systemName: icon)
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(DesignTokens.secondaryText, tint)
                } else {
                    Image(systemName: icon)
                        .foregroundStyle(tint)
                }
            }
            .font(.system(size: 9, weight: .semibold))
            Text(text)
                .font(.system(size: 10, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(DesignTokens.secondaryText)
        }
        // SwiftUI drops accessibilityValue on a trait-less element, so the
        // value goes in the label.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label), \(spokenValue ?? text)")
    }

    private var footer: some View {
        HStack {
            Button {
                SettingsWindowController.shared.showPreferences()
            } label: {
                footerLabel("Settings", systemImage: "gearshape")
            }

            Spacer()

            Button {
                NSApp.terminate(nil)
            } label: {
                footerLabel("Quit", systemImage: "power")
            }
        }
        .buttonStyle(GlassCapsuleButtonStyle())
    }

    private func footerLabel(_ title: String, systemImage: String) -> some View {
        Label(title, systemImage: systemImage)
            .font(.system(size: 11, weight: .medium))
            .padding(.horizontal, 12)
            .frame(height: 28)
    }

    // MARK: - Tiles

    private func visibleTiles(_ snapshot: SystemSnapshot) -> [Tile] {
        Tile.allCases.filter { tile in
            switch tile {
            case .cpu: return settings.showDashboardCPU
            case .memory: return settings.showDashboardMemory
            case .network: return settings.showDashboardNetwork
            case .storage: return settings.showDashboardStorage
            case .gpu: return settings.showDashboardGPU
            // A fanless Mac has nothing to show beyond "Passive".
            case .fan: return settings.showDashboardFan && !snapshot.fan.isFanless
            case .battery: return settings.showDashboardBattery && snapshot.battery.isPresent
            }
        }
    }

    /// The list takes the tiles' place at the same height, so the panel keeps its size.
    @ViewBuilder
    private func tilesOrProcesses(_ snapshot: SystemSnapshot) -> some View {
        if isShowingProcesses {
            ProcessListView(sort: $processSort) { isShowingProcesses = false }
                .frame(height: max(tilesHeight, 240))
        } else {
            tileGrid(snapshot)
                .onGeometryChange(for: CGFloat.self, of: \.size.height) { tilesHeight = $0 }
        }
    }

    private func showProcesses(by sort: ProcessSort) {
        processSort = sort
        isShowingProcesses = true
    }

    /// Two-column tile grid. An eager `Grid` (not `LazyVGrid`) gives the
    /// popover an exact fitted height and lets tiles in a row share one height.
    private func tileGrid(_ snapshot: SystemSnapshot) -> some View {
        let tiles = visibleTiles(snapshot)
        return Grid(horizontalSpacing: DesignTokens.gridSpacing, verticalSpacing: DesignTokens.gridSpacing) {
            ForEach(Array(stride(from: 0, to: tiles.count, by: 2)), id: \.self) { start in
                GridRow {
                    if start + 1 < tiles.count {
                        tile(tiles[start], snapshot)
                        tile(tiles[start + 1], snapshot)
                    } else {
                        // A lone last tile spans the row instead of leaving a hole.
                        tile(tiles[start], snapshot, wide: true)
                            .gridCellColumns(2)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func tile(_ tile: Tile, _ snapshot: SystemSnapshot, wide: Bool = false) -> some View {
        switch tile {
        case .cpu: cpuTile(snapshot)
        case .memory: memoryTile(snapshot)
        case .network: networkTile(snapshot)
        case .storage: storageTile(snapshot)
        case .gpu: gpuTile(snapshot)
        case .fan: fanTile(snapshot)
        case .battery:
            if wide { wideBatteryTile(snapshot) } else { batteryTile(snapshot) }
        }
    }

    private func cpuTile(_ snapshot: SystemSnapshot) -> some View {
        CompactMetricTile(title: "CPU", icon: "cpu", accent: DesignTokens.cpuUser, showProcesses: { showProcesses(by: .cpu) }) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    LiveMetricValue(Formatters.formatPercentage(snapshot.cpu.totalPercentage, precision: 0))
                    Spacer(minLength: 0)
                    Text("\(snapshot.cpu.coreCount)c")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(DesignTokens.secondaryText)
                        .accessibilityLabel("\(snapshot.cpu.coreCount) cores")
                }

                CPUStackedGraphView(
                    userPoints: snapshot.cpuUserHistory,
                    sysPoints: snapshot.cpuSystemHistory,
                    height: DesignTokens.graphHeightCPU
                )
                .graphWell()

                HStack {
                    legendDot(
                        DesignTokens.cpuUser,
                        "Usr \(Int(snapshot.cpu.userPercentage))%",
                        spoken: "User \(Int(snapshot.cpu.userPercentage)) percent"
                    )
                    Spacer(minLength: 4)
                    legendDot(
                        DesignTokens.cpuSystem,
                        "Sys \(Int(snapshot.cpu.systemPercentage))%",
                        spoken: "System \(Int(snapshot.cpu.systemPercentage)) percent"
                    )
                }
            }
        }
    }

    private func memoryTile(_ snapshot: SystemSnapshot) -> some View {
        CompactMetricTile(title: "Memory", icon: "memorychip", accent: DesignTokens.memory, showProcesses: { showProcesses(by: .memory) }) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    LiveMetricValue(Formatters.formatPercentage(snapshot.memory.usedPercentage, precision: 0))
                    Spacer(minLength: 0)
                    // The dot carries the color; the text stays readable on any glass.
                    HStack(spacing: 4) {
                        Circle()
                            .fill(pressureColor(snapshot.memory.pressureLevel))
                            .frame(width: 6, height: 6)
                        Text(snapshot.memory.pressureLevel.rawValue)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(DesignTokens.secondaryText)
                    }
                    .accessibilityElement(children: .combine)
                }

                GraphView(
                    dataPoints: snapshot.memoryHistory,
                    maxValue: 100,
                    strokeColor: DesignTokens.memory,
                    gradientColors: [DesignTokens.memory.opacity(0.35), DesignTokens.memory.opacity(0)],
                    height: DesignTokens.graphHeightDefault,
                    accessibilityName: "Memory history",
                    accessibilityValueText: "\(Int(snapshot.memoryHistory.last ?? 0)) percent"
                )
                .graphWell()

                HStack {
                    Text("\(Formatters.formatBytes(snapshot.memory.usedBytes)) / \(Formatters.formatBytes(snapshot.memory.totalBytes))")
                        .font(.system(size: 10))
                        .foregroundStyle(DesignTokens.secondaryText)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    MemoryFreeButton()
                }
            }
        }
    }

    private func networkTile(_ snapshot: SystemSnapshot) -> some View {
        let down = compactRate(snapshot.network.downloadBytesPerSec)
        let up = compactRate(snapshot.network.uploadBytesPerSec)
        return CompactMetricTile(title: "Network", icon: "network", accent: DesignTokens.network) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("↓")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(DesignTokens.secondaryText)
                        LiveMetricValue(down, size: 16)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Download \(down)")
                    Spacer(minLength: 0)
                    VStack(alignment: .trailing, spacing: 1) {
                        Text("↑")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(DesignTokens.secondaryText)
                        LiveMetricValue(up, size: 16)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Upload \(up)")
                }

                ZStack {
                    GraphView(
                        dataPoints: snapshot.networkDownHistory,
                        maxValue: coordinator.networkGraphMaxBytesPerSec,
                        strokeColor: DesignTokens.network,
                        gradientColors: [DesignTokens.network.opacity(0.3), .clear],
                        height: DesignTokens.graphHeightDefault
                    )
                    GraphView(
                        dataPoints: snapshot.networkUpHistory,
                        maxValue: coordinator.networkGraphMaxBytesPerSec,
                        strokeColor: DesignTokens.networkUp.opacity(0.8),
                        gradientColors: [.clear, .clear],
                        height: DesignTokens.graphHeightDefault
                    )
                }
                .graphWell()
                .accessibilityElement(children: .ignore)
                .accessibilityAddTraits(.isImage)
                .accessibilityLabel("Network history")
                .accessibilityValue("download \(down), upload \(up)")

                Text(snapshot.network.localIPAddress)
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundStyle(DesignTokens.secondaryText)
                    .lineLimit(1)
            }
        }
    }

    private func storageTile(_ snapshot: SystemSnapshot) -> some View {
        CompactMetricTile(title: "Storage", icon: "internaldrive", accent: DesignTokens.storage, showProcesses: { showProcesses(by: .disk) }) {
            VStack(alignment: .leading, spacing: 8) {
                LiveMetricValue(Formatters.formatPercentage(snapshot.disk.usedPercentage, precision: 0))

                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.primary.opacity(0.08))
                        Capsule()
                            .fill(DesignTokens.storage)
                            .frame(width: geo.size.width * CGFloat(min(1, max(0, snapshot.disk.usedPercentage / 100))))
                    }
                }
                .frame(height: 6)
                .accessibilityHidden(true)

                Text("\(Formatters.formatDiskBytes(snapshot.disk.freeBytes)) free")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(DesignTokens.secondaryText)

                HStack {
                    Text("↓ \(compactRate(snapshot.disk.readBytesPerSec))")
                        .accessibilityLabel("Read \(compactRate(snapshot.disk.readBytesPerSec))")
                    Spacer()
                    Text("↑ \(compactRate(snapshot.disk.writeBytesPerSec))")
                        .accessibilityLabel("Write \(compactRate(snapshot.disk.writeBytesPerSec))")
                }
                .font(.system(size: 10, design: .rounded))
                .foregroundStyle(DesignTokens.secondaryText)
                .monospacedDigit()
            }
        }
    }

    private func gpuTile(_ snapshot: SystemSnapshot) -> some View {
        let gpu = snapshot.gpu
        return CompactMetricTile(title: "GPU", icon: "display", accent: DesignTokens.gpu) {
            if let utilization = gpu.utilizationPercent {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline) {
                        LiveMetricValue(Formatters.formatPercentage(utilization, precision: 0))
                        Spacer(minLength: 0)
                        if let cores = gpu.coreCount {
                            Text("\(cores)c")
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(DesignTokens.secondaryText)
                                .accessibilityLabel("\(cores) cores")
                        }
                    }

                    GraphView(
                        dataPoints: snapshot.gpuHistory,
                        maxValue: 100,
                        strokeColor: DesignTokens.gpu,
                        gradientColors: [DesignTokens.gpu.opacity(0.35), DesignTokens.gpu.opacity(0)],
                        height: DesignTokens.graphHeightDefault,
                        accessibilityName: "GPU history",
                        accessibilityValueText: "\(Int(utilization)) percent"
                    )
                    .graphWell()

                    HStack {
                        if let renderer = gpu.rendererPercent {
                            legendDot(
                                DesignTokens.gpu,
                                "Render \(Int(renderer))%",
                                spoken: "Renderer \(Int(renderer)) percent"
                            )
                        }
                        Spacer(minLength: 4)
                        if let memory = gpu.memoryInUseBytes {
                            Text("\(Formatters.formatBytes(memory)) used")
                                .font(.system(size: 10))
                                .foregroundStyle(DesignTokens.secondaryText)
                                .lineLimit(1)
                                .accessibilityLabel("GPU memory \(Formatters.formatBytes(memory))")
                        }
                    }
                }
            } else {
                // Some GPUs (virtual machines, older drivers) publish no statistics.
                VStack(alignment: .leading, spacing: 8) {
                    Text(gpu.modelName)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("Utilization unavailable")
                        .font(.system(size: 10))
                        .foregroundStyle(DesignTokens.secondaryText)
                }
            }
        }
    }

    private func fanTile(_ snapshot: SystemSnapshot) -> some View {
        let fan = snapshot.fan
        return CompactMetricTile(title: "Fan", icon: "fan", accent: DesignTokens.fan) {
            if fan.fanSpeeds.isEmpty {
                // The SMC reported fans but no readable speed.
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(fan.fanCount) fan\(fan.fanCount == 1 ? "" : "s")")
                        .font(.system(size: 18, weight: .semibold, design: .rounded))
                    Text(fan.statusDescription)
                        .font(.system(size: 10))
                        .foregroundStyle(DesignTokens.secondaryText)
                }
            } else if fan.allStopped {
                // Apple Silicon fans switch off completely when the Mac is cool.
                VStack(alignment: .leading, spacing: 6) {
                    LiveMetricValue("Off")
                    Text("Spins up under load")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(DesignTokens.secondaryText)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Fans off. They spin up under load.")
            } else if fan.fanCount == 1 {
                fanGauge(fan, 0, valueSize: 22)
            } else {
                // Several fans share the tile as compact rows.
                VStack(alignment: .leading, spacing: 9) {
                    ForEach(fan.fanSpeeds.indices, id: \.self) { index in
                        fanGauge(fan, index, valueSize: 16)
                    }
                }
            }
        }
    }

    private func fanGauge(_ fan: FanSample, _ index: Int, valueSize: CGFloat) -> some View {
        let rpm = Int(fan.fanSpeeds[index].rounded())
        let load = fan.load(index)
        let single = fan.fanCount == 1
        let name = single ? "Fan" : "Fan \(index + 1)"
        let percent = load.map { "\(Int(($0 * 100).rounded()))%" }
        return VStack(alignment: .leading, spacing: single ? 8 : 5) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                LiveMetricValue(rpm.formatted(), size: valueSize)
                Text("rpm")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(DesignTokens.secondaryText)
                Spacer(minLength: 4)
                Text(single ? (percent ?? "") : name)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(DesignTokens.secondaryText)
                    .monospacedDigit()
            }
            if let load {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.primary.opacity(0.08))
                        Capsule()
                            .fill(DesignTokens.fan)
                            .frame(width: max(6, geo.size.width * CGFloat(load)))
                    }
                }
                .frame(height: 6)
            }
            if single, fan.maxSpeeds.indices.contains(index), fan.maxSpeeds[index] > 0 {
                Text("Max \(Int(fan.maxSpeeds[index].rounded()).formatted()) rpm")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(DesignTokens.secondaryText)
                    .monospacedDigit()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(load.map { "\(name), \(rpm) RPM, \(Int(($0 * 100).rounded())) percent of maximum" } ?? "\(name), \(rpm) RPM")
    }

    private func batteryTile(_ snapshot: SystemSnapshot) -> some View {
        let battery = snapshot.battery
        let details = battery.details
        let state = battery.chargeState

        return CompactMetricTile(title: "Battery", icon: batterySymbol(battery), accent: DesignTokens.battery) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    LiveMetricValue("\(battery.percentage)%")
                    Spacer(minLength: 0)
                    Text(chargeStateText(state))
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(DesignTokens.secondaryText)
                        .lineLimit(1)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(battery.percentage) percent, \(chargeStateText(state))")

                batteryBar(battery)

                if let details {
                    batteryDetailRows(details, state: state)
                }
            }
        }
        .help(details.map(batteryTooltip) ?? "")
    }

    @ViewBuilder
    private func batteryDetailRows(_ details: BatteryDetails, state: BatterySample.ChargeState) -> some View {
        let timeText = batteryTimeText(details, state: state)
        HStack {
            Text(timeText.text)
                .accessibilityLabel(timeText.spoken)
            Spacer(minLength: 4)
            if let watts = details.systemWatts {
                Text(Formatters.formatWatts(watts))
                    .accessibilityLabel("Mac is using \(Formatters.formatWatts(watts))")
            }
        }
        .batteryDetailStyle()

        HStack {
            batteryHealth(details)
            Spacer(minLength: 4)
            batteryCycles(details)
        }
        .batteryDetailStyle()

        if details.temperatureCelsius != nil || details.voltage != nil {
            HStack {
                if let temperature = details.temperatureCelsius {
                    Text(Formatters.formatTemperature(temperature, unit: settings.temperatureUnit))
                        .accessibilityLabel("Battery temperature \(Formatters.formatTemperature(temperature, unit: settings.temperatureUnit))")
                }
                Spacer(minLength: 4)
                if let voltage = details.voltage {
                    Text(String(format: "%.2f V", voltage))
                        .accessibilityLabel(String(format: "%.2f volts", voltage))
                }
            }
            .batteryDetailStyle()
        }
    }

    /// Full-width variant for when Battery is alone on the last row (Macs
    /// with a fan show seven tiles): two lines instead of five, so the
    /// dashboard grows as little as possible.
    private func wideBatteryTile(_ snapshot: SystemSnapshot) -> some View {
        let battery = snapshot.battery
        let details = battery.details
        let state = battery.chargeState

        return CompactMetricTile(title: "Battery", icon: batterySymbol(battery), accent: DesignTokens.battery) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .center, spacing: 10) {
                    LiveMetricValue("\(battery.percentage)%")
                    batteryBar(battery)
                    Text(chargeStateText(state))
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(DesignTokens.secondaryText)
                        .lineLimit(1)
                        .fixedSize()
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(battery.percentage) percent, \(chargeStateText(state))")

                if let details {
                    let timeText = batteryTimeText(details, state: state)
                    HStack(spacing: 10) {
                        Text(timeText.text)
                            .accessibilityLabel(timeText.spoken)
                        if let watts = details.systemWatts {
                            Text(Formatters.formatWatts(watts))
                                .accessibilityLabel("Mac is using \(Formatters.formatWatts(watts))")
                        }
                        Spacer(minLength: 4)
                        batteryHealth(details)
                        batteryCycles(details)
                        if let temperature = details.temperatureCelsius {
                            Text(Formatters.formatTemperature(temperature, unit: settings.temperatureUnit))
                                .accessibilityLabel("Battery temperature \(Formatters.formatTemperature(temperature, unit: settings.temperatureUnit))")
                        }
                    }
                    .batteryDetailStyle()
                }
            }
        }
        .help(details.map(batteryTooltip) ?? "")
    }

    private func batteryBar(_ battery: BatterySample) -> some View {
        let isLow = battery.percentage < 20 && battery.chargeState != .charging
        return GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.08))
                Capsule()
                    .fill(isLow ? Color.red : DesignTokens.battery)
                    .frame(width: max(6, geo.size.width * CGFloat(battery.percentage) / 100))
            }
        }
        .frame(height: 6)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func batteryHealth(_ details: BatteryDetails) -> some View {
        if let advice = details.serviceAdvice {
            Label(advice, systemImage: "exclamationmark.triangle.fill")
                .labelStyle(.titleAndIcon)
                .foregroundStyle(.orange)
        } else if let health = details.healthPercent {
            // Below 80% Apple considers the battery consumed.
            if health < 80 {
                Text("Health \(health)%")
                    .foregroundStyle(.orange)
                    .accessibilityLabel("Health \(health) percent of original capacity")
            } else {
                Text("Health \(health)%")
                    .accessibilityLabel("Health \(health) percent of original capacity")
            }
        }
    }

    @ViewBuilder
    private func batteryCycles(_ details: BatteryDetails) -> some View {
        if let cycles = details.cycleCount {
            Text("\(cycles.formatted()) cycle\(cycles == 1 ? "" : "s")")
                .accessibilityLabel(details.designCycleCount.map { "\(cycles) of \($0) rated cycles" } ?? "\(cycles) cycles")
        }
    }

    private func chargeStateText(_ state: BatterySample.ChargeState) -> String {
        switch state {
        case .charging: return "Charging"
        case .charged: return "Charged"
        case .notCharging: return "Not Charging"
        case .onBattery: return "On Battery"
        }
    }

    private func batteryTimeText(_ details: BatteryDetails, state: BatterySample.ChargeState) -> (text: String, spoken: String) {
        switch state {
        case .charging:
            if details.isFinishingCharge { return ("Finishing charge", "Finishing charge") }
            guard let minutes = details.minutesToFull else { return ("Calculating…", "Calculating time to full") }
            let duration = Formatters.formatDuration(minutes: minutes)
            return ("\(duration) to full", "\(duration) until full")
        case .onBattery:
            guard let minutes = details.minutesToEmpty else { return ("Calculating…", "Calculating time remaining") }
            let duration = Formatters.formatDuration(minutes: minutes)
            return ("\(duration) left", "\(duration) remaining")
        case .charged, .notCharging:
            return ("Plugged in", "Plugged in")
        }
    }

    private func batteryTooltip(_ details: BatteryDetails) -> String {
        var lines: [String] = []
        if let full = details.fullChargeCapacity, let design = details.designCapacity {
            lines.append("Full charge \(full.formatted()) mAh of \(design.formatted()) mAh design")
        }
        if let cycles = details.cycleCount, let rated = details.designCycleCount {
            lines.append("\(cycles.formatted()) of \(rated.formatted()) rated cycles")
        }
        if let watts = details.batteryWatts, abs(watts) >= 0.05 {
            lines.append(watts > 0
                ? "Charging the battery at \(Formatters.formatWatts(watts))"
                : "Battery supplying \(Formatters.formatWatts(watts))")
        }
        if let watts = details.systemWatts {
            lines.append("Mac is using \(Formatters.formatWatts(watts)) (updated about once a minute)")
        }
        if let voltage = details.voltage {
            lines.append(String(format: "Battery at %.2f V", voltage))
        }
        // The negotiated power, which can be below the adapter's rating.
        if let watts = details.adapterWatts {
            lines.append("Power adapter supplying up to \(watts) W")
        }
        return lines.joined(separator: "\n")
    }

    private func legendDot(_ color: Color, _ text: String, spoken: String) -> some View {
        HStack(spacing: 3) {
            RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 7, height: 7)
            Text(text)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(DesignTokens.secondaryText)
                .lineLimit(1)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }

    private func compactRate(_ bytesPerSec: Double) -> String {
        if bytesPerSec < 1024 { return "\(Int(bytesPerSec)) B/s" }
        if bytesPerSec < 1024 * 1024 { return String(format: "%.0f KB/s", bytesPerSec / 1024) }
        return String(format: "%.1f MB/s", bytesPerSec / (1024 * 1024))
    }

    private func batterySymbol(_ battery: BatterySample) -> String {
        if battery.isCharging { return "battery.100.bolt" }
        switch battery.percentage {
        case ..<13: return "battery.0"
        case ..<38: return "battery.25"
        case ..<63: return "battery.50"
        case ..<88: return "battery.75"
        default: return "battery.100"
        }
    }

    /// The glyph itself shows the thermal state, not only its color.
    private func thermometerSymbol(_ state: ThermalStateLevel) -> String {
        switch state {
        case .nominal: return "thermometer.low"
        case .fair: return "thermometer.medium"
        case .serious, .critical: return "thermometer.high"
        }
    }

    private func pressureColor(_ level: MemoryPressureLevel) -> Color {
        switch level {
        case .normal: return .green
        case .warning: return .orange
        case .critical: return .red
        }
    }

    private func thermalColor(_ state: ThermalStateLevel) -> Color {
        switch state {
        case .nominal: return .green
        case .fair: return .yellow
        case .serious: return .orange
        case .critical: return .red
        }
    }
}

/// Memory tile action: asks macOS (with an administrator prompt) to purge
/// inactive file cache, then shows how much it reclaimed.
private struct MemoryFreeButton: View {
    @ObservedObject private var cleaner = MemoryCleaner.shared

    var body: some View {
        Button {
            cleaner.free()
        } label: {
            HStack(spacing: 4) {
                switch cleaner.phase {
                case .idle:
                    Image(systemName: "sparkles")
                    Text("Free")
                case .working:
                    ProgressView().controlSize(.mini)
                    Text("Freeing")
                case .done(let summary):
                    Image(systemName: "checkmark")
                    Text(summary)
                }
            }
            .font(.system(size: 10, weight: .semibold))
            .lineLimit(1)
            .foregroundStyle(.primary)
            .padding(.horizontal, 8)
            .frame(height: 20)
            .background(Color.primary.opacity(0.12), in: Capsule())
            .contentShape(Capsule())
            .animation(.smooth(duration: 0.2), value: cleaner.phase)
        }
        .buttonStyle(PressableButtonStyle())
        .disabled(cleaner.phase == .working)
        .help("Purge inactive memory cache (asks for your password)")
        .accessibilityLabel(accessibilityText)
    }

    private var accessibilityText: String {
        switch cleaner.phase {
        case .idle: return "Free up memory"
        case .working: return "Freeing memory"
        case .done(let summary): return summary
        }
    }
}

private extension View {
    /// Small secondary rows under the battery bar.
    func batteryDetailStyle() -> some View {
        font(.system(size: 10, weight: .medium))
            .foregroundStyle(DesignTokens.secondaryText)
            .monospacedDigit()
            .lineLimit(1)
    }
}
