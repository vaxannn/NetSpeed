import SwiftUI
import AppKit

struct NetSpeedPopoverView: View {
    @Bindable var monitor: NetSpeedMonitor
    let launchAtLogin: Bool
    let onToggleLaunchAtLogin: (Bool) -> Void
    let onQuit: () -> Void

    @State private var showSettings: Bool = false
    @State private var loginEnabled: Bool

    private let cyanAccent = Color(red: 50/255, green: 213/255, blue: 255/255)   // #32D5FF
    private let blueAccent = Color(red: 10/255, green: 132/255, blue: 255/255)   // #0A84FF
    private let violetAccent = Color(red: 167/255, green: 139/255, blue: 250/255) // #A78BFA
    private let greenDot = Color(red: 48/255, green: 209/255, blue: 88/255)      // #30D158

    init(
        monitor: NetSpeedMonitor,
        launchAtLogin: Bool,
        onToggleLaunchAtLogin: @escaping (Bool) -> Void,
        onQuit: @escaping () -> Void
    ) {
        self.monitor = monitor
        self.launchAtLogin = launchAtLogin
        self.onToggleLaunchAtLogin = onToggleLaunchAtLogin
        self.onQuit = onQuit
        self._loginEnabled = State(initialValue: launchAtLogin)
    }

    private var appLogo: NSImage? {
        if let url = Bundle.main.url(forResource: "NetSpeedLogo", withExtension: "png"),
           let img = NSImage(contentsOf: url) {
            return img
        }
        return NSApp.applicationIconImage
    }

    var body: some View {
        ZStack {
            // Pure OLED obsidian canvas with whisper-subtle top radial cyan glow
            Color(red: 7/255, green: 9/255, blue: 13/255)
            RadialGradient(
                colors: [cyanAccent.opacity(0.095), .clear],
                center: UnitPoint(x: 0.5, y: 0.22),
                startRadius: 8,
                endRadius: 210
            )

            if showSettings {
                settingsContent
                    .transition(.opacity)
            } else {
                dashboardContent
                    .transition(.opacity)
            }
        }
        .frame(width: 324)
        .fixedSize(horizontal: false, vertical: true)
        .preferredColorScheme(.dark)
    }

    // MARK: - Main Dashboard

    private var dashboardContent: some View {
        let lang = monitor.language
        let mode = monitor.unitMode
        let dnFmt = NetSpeedMonitor.formatSpeed(monitor.currentDownloadBps, mode: mode)
        let upFmt = NetSpeedMonitor.formatSpeed(monitor.currentUploadBps, mode: mode)
        let pkDnFmt = NetSpeedMonitor.formatSpeed(monitor.peakDownloadBps, mode: mode)
        let pkUpFmt = NetSpeedMonitor.formatSpeed(monitor.peakUploadBps, mode: mode)
        let dnProg = NetSpeedMonitor.arcProgress(for: monitor.currentDownloadBps)
        let upProg = NetSpeedMonitor.arcProgress(for: monitor.currentUploadBps, ceilingMB: 60.0)

        return VStack(spacing: 12) {
            headerBar
            scopePicker
            compactGauge(dnFmt: dnFmt, dnProgress: dnProg, upProgress: upProg)
                .padding(.top, 2)

            // ↓ Download & ↑ Upload tiles
            HStack(spacing: 9) {
                compactSpeedTile(
                    arrow: "arrow.down",
                    title: nsLoc("Download", hy: "Ներբեռնում", lang: lang),
                    value: dnFmt,
                    peak: pkDnFmt.full,
                    tint: cyanAccent
                )
                compactSpeedTile(
                    arrow: "arrow.up",
                    title: nsLoc("Upload", hy: "Վերբեռնում", lang: lang),
                    value: upFmt,
                    peak: pkUpFmt.full,
                    tint: violetAccent
                )
            }

            sparklineCard
            sessionCard
            footerBar
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 14)
    }

    // MARK: - Header

    private var headerBar: some View {
        HStack(spacing: 8) {
            if let logo = appLogo {
                Image(nsImage: logo)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 22, height: 22)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            }

            Text("NetSpeed")
                .font(.system(size: 15.5, weight: .semibold))
                .tracking(-0.3)
                .foregroundStyle(.white)

            HStack(spacing: 5) {
                Circle()
                    .fill(monitor.isConnected ? greenDot : Color.orange)
                    .frame(width: 5.5, height: 5.5)
                    .shadow(color: (monitor.isConnected ? greenDot : Color.orange).opacity(0.65), radius: 4)

                Text(monitor.activeRouteLabel)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.86))
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Color.white.opacity(0.075), in: Capsule())
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.09), lineWidth: 0.6))

            Spacer()

            Button {
                withAnimation(.easeOut(duration: 0.16)) {
                    showSettings = true
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "gearshape.fill")
                        .font(.system(size: 10, weight: .semibold))
                    Text(monitor.refreshInterval.shortLabel(for: monitor.language))
                        .font(.system(size: 9.5, weight: .semibold).monospacedDigit())
                }
                .foregroundStyle(.white.opacity(0.78))
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Color.white.opacity(0.075), in: Capsule())
                .overlay(Capsule().strokeBorder(Color.white.opacity(0.09), lineWidth: 0.6))
            }
            .buttonStyle(.plain)
            .help(nsLoc("NetSpeed Settings", hy: "NetSpeed կարգավորումներ", lang: monitor.language))
        }
    }

    // MARK: - Scope Picker

    private var scopePicker: some View {
        HStack(spacing: 4) {
            ForEach(NetSpeedScope.allCases) { scope in
                let isSelected = (monitor.selectedScope == scope)
                Button {
                    withAnimation(.spring(response: 0.25, dampingFraction: 0.86)) {
                        monitor.selectedScope = scope
                    }
                } label: {
                    Text(scope.localizedTitle(for: monitor.language))
                        .font(.system(size: 11, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(isSelected ? .black : .white.opacity(0.62))
                        .frame(maxWidth: .infinity)
                        .frame(height: 25)
                        .background(
                            Capsule()
                                .fill(isSelected ? Color.white : Color.clear)
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(Color.white.opacity(0.055), in: Capsule())
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.08), lineWidth: 0.6))
    }

    // MARK: - Chronograph Dual Arc Gauge

    private func compactGauge(dnFmt: NetSpeedDisplayValue, dnProgress: Double, upProgress: Double) -> some View {
        let trimMax: CGFloat = 240.0 / 360.0

        return ZStack {
            // Subtle precision tick marks around the 240° rim
            ForEach(0..<25, id: \.self) { idx in
                let frac = Double(idx) / 24.0
                let angleDeg = 150.0 + frac * 240.0
                let isMajor = idx % 6 == 0
                Capsule()
                    .fill(Color.white.opacity(isMajor ? 0.22 : 0.09))
                    .frame(width: isMajor ? 1.4 : 1.0, height: isMajor ? 5.2 : 3.0)
                    .offset(y: -84)
                    .rotationEffect(.degrees(angleDeg + 90))
            }

            // Outer Download track
            Circle()
                .trim(from: 0, to: trimMax)
                .stroke(Color.white.opacity(0.085), style: StrokeStyle(lineWidth: 7.0, lineCap: .round))
                .rotationEffect(.degrees(150))
                .frame(width: 146, height: 146)

            // Outer Download active arc
            Circle()
                .trim(from: 0, to: max(0.004, CGFloat(dnProgress) * trimMax))
                .stroke(
                    AngularGradient(
                        gradient: Gradient(colors: [blueAccent, cyanAccent]),
                        center: .center,
                        startAngle: .degrees(0),
                        endAngle: .degrees(240)
                    ),
                    style: StrokeStyle(lineWidth: 7.0, lineCap: .round)
                )
                .rotationEffect(.degrees(150))
                .frame(width: 146, height: 146)
                .shadow(color: cyanAccent.opacity(dnProgress > 0.05 ? 0.35 : 0), radius: 7)
                .animation(.easeOut(duration: min(0.38, monitor.refreshInterval.rawValue * 0.4)), value: dnProgress)

            // Inner Upload track
            Circle()
                .trim(from: 0, to: trimMax)
                .stroke(Color.white.opacity(0.055), style: StrokeStyle(lineWidth: 3.2, lineCap: .round))
                .rotationEffect(.degrees(150))
                .frame(width: 124, height: 124)

            // Inner Upload active arc
            Circle()
                .trim(from: 0, to: max(0.003, CGFloat(upProgress) * trimMax))
                .stroke(violetAccent, style: StrokeStyle(lineWidth: 3.2, lineCap: .round))
                .rotationEffect(.degrees(150))
                .frame(width: 124, height: 124)
                .animation(.easeOut(duration: min(0.38, monitor.refreshInterval.rawValue * 0.4)), value: upProgress)

            // Centered tabular readout
            VStack(spacing: 2) {
                Text(dnFmt.number)
                    .font(.system(size: 32, weight: .semibold))
                    .monospacedDigit()
                    .tracking(-1.0)
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .contentTransition(.numericText())
                    .animation(.easeOut(duration: 0.2), value: dnFmt.number)

                Text(dnFmt.unit)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(cyanAccent)
                    .tracking(0.3)

                Text(nsLoc("Download", hy: "Ներբեռնում", lang: monitor.language))
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.42))
                    .padding(.top, 1)
            }
            .offset(y: -2)

            // Quiet endpoint scale hints
            HStack {
                Text("0")
                Spacer()
                Text(monitor.unitMode == .bits ? "1G" : "100M")
            }
            .font(.system(size: 8.5, weight: .medium).monospacedDigit())
            .foregroundStyle(.white.opacity(0.30))
            .frame(width: 104)
            .offset(y: 56)
        }
        .frame(width: 178, height: 162)
        .frame(maxWidth: .infinity)
    }

    // MARK: - Metric Tile

    private func compactSpeedTile(
        arrow: String,
        title: String,
        value: NetSpeedDisplayValue,
        peak: String,
        tint: Color
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Image(systemName: arrow)
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(tint)
                Text(title)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.white.opacity(0.54))
            }

            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value.number)
                    .font(.system(size: 17, weight: .semibold))
                    .monospacedDigit()
                    .tracking(-0.4)
                    .foregroundStyle(.white)
                    .contentTransition(.numericText())
                Text(value.unit)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(tint.opacity(0.9))
            }

            Text(nsLoc("Peak: \(peak)", hy: "Պիկ՝ \(peak)", lang: monitor.language))
                .font(.system(size: 9.5, weight: .medium).monospacedDigit())
                .foregroundStyle(.white.opacity(0.38))
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 11)
        .padding(.vertical, 9)
        .background(Color.white.opacity(0.048), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.white.opacity(0.075), lineWidth: 0.65)
        )
    }

    // MARK: - Sparkline Card

    private var sparklineCard: some View {
        let wifiStr = NetSpeedMonitor.formatSpeed(monitor.wifiDownloadBps, mode: monitor.unitMode).full
        let wiredStr = NetSpeedMonitor.formatSpeed(monitor.wiredDownloadBps, mode: monitor.unitMode).full

        return VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text(nsLoc("Live Graph", hy: "Ուղիղ գրաֆիկ", lang: monitor.language))
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.white.opacity(0.50))
                Spacer()
                HStack(spacing: 9) {
                    Label(wifiStr, systemImage: "wifi")
                        .foregroundStyle(monitor.wifiDownloadBps > 512 ? cyanAccent : .white.opacity(0.45))
                    Label(wiredStr, systemImage: "cable.connector")
                        .foregroundStyle(monitor.wiredDownloadBps > 512 ? greenDot : .white.opacity(0.45))
                }
                .font(.system(size: 9.5, weight: .semibold).monospacedDigit())
                .labelStyle(.titleAndIcon)
            }

            NetSpeedSparkline(samples: monitor.downloadHistory, accent: cyanAccent)
                .frame(height: 28)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 9)
        .background(Color.white.opacity(0.042), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.white.opacity(0.07), lineWidth: 0.65)
        )
    }

    // MARK: - Session Totals

    private var sessionCard: some View {
        HStack(spacing: 8) {
            HStack(spacing: 5) {
                Text(nsLoc("Session", hy: "Սեսիա", lang: monitor.language))
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.white.opacity(0.46))
                Text("↓ \(NetSpeedMonitor.formatBytes(monitor.sessionRxBytes))")
                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.90))
                Text("·")
                    .foregroundStyle(.white.opacity(0.28))
                Text("↑ \(NetSpeedMonitor.formatBytes(monitor.sessionTxBytes))")
                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
                    .foregroundStyle(violetAccent.opacity(0.92))
            }

            Spacer()

            Button {
                monitor.resetSession()
            } label: {
                Image(systemName: "arrow.counterclockwise")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.68))
                    .frame(width: 24, height: 24)
                    .background(Color.white.opacity(0.07), in: Circle())
            }
            .buttonStyle(.plain)
            .help(nsLoc("Reset session", hy: "Զրոյացնել սեսիան", lang: monitor.language))
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 7)
        .background(Color.white.opacity(0.042), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .strokeBorder(Color.white.opacity(0.07), lineWidth: 0.65)
        )
    }

    // MARK: - Footer

    private var footerBar: some View {
        HStack {
            Text(nsLoc("BSD getifaddrs · 0 background logs", hy: "BSD getifaddrs · 0 ֆոնային լոգ", lang: monitor.language))
                .font(.system(size: 9.5, weight: .regular))
                .foregroundStyle(.white.opacity(0.34))
            Spacer()
            Button {
                onQuit()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "power")
                        .font(.system(size: 9.5, weight: .semibold))
                    Text(nsLoc("Quit", hy: "Դուրս գալ", lang: monitor.language))
                        .font(.system(size: 10, weight: .medium))
                }
                .foregroundStyle(.white.opacity(0.58))
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Color.white.opacity(0.06), in: Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(.top, 2)
    }

    // MARK: - Inline Settings Panel

    private var settingsContent: some View {
        let lang = monitor.language
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(nsLoc("NetSpeed Settings", hy: "NetSpeed Կարգավորումներ", lang: lang))
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundStyle(.white)
                Spacer()
                Button {
                    withAnimation(.easeOut(duration: 0.16)) {
                        showSettings = false
                    }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(.white.opacity(0.78))
                        .frame(width: 24, height: 24)
                        .background(Color.white.opacity(0.09), in: Circle())
                }
                .buttonStyle(.plain)
            }

            // 1. Refresh Interval
            VStack(alignment: .leading, spacing: 8) {
                Text(nsLoc("Refresh Interval", hy: "Թարմացման ռիթմ", lang: lang))
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.88))

                HStack(spacing: 5) {
                    ForEach(NetSpeedRefreshInterval.allCases) { option in
                        let selected = (monitor.refreshInterval == option)
                        Button {
                            withAnimation(.easeOut(duration: 0.15)) {
                                monitor.refreshInterval = option
                            }
                        } label: {
                            Text(option.shortLabel(for: lang))
                                .font(.system(size: 11, weight: selected ? .bold : .medium).monospacedDigit())
                                .foregroundStyle(selected ? .black : .white.opacity(0.75))
                                .frame(maxWidth: .infinity)
                                .frame(height: 30)
                                .background(
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .fill(selected ? cyanAccent : Color.white.opacity(0.065))
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }

                Text(monitor.refreshInterval.caption(for: lang))
                    .font(.system(size: 10, weight: .regular))
                    .foregroundStyle(.white.opacity(0.48))
            }
            .padding(12)
            .background(Color.white.opacity(0.042), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.08), lineWidth: 0.65)
            )

            // 2. Menu Bar Text Size (- / + responsive control)
            VStack(alignment: .leading, spacing: 9) {
                HStack {
                    Text(nsLoc("Menu Bar Font Size", hy: "Մենյու բարի տառաչափ", lang: lang))
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.88))

                    Spacer()

                    if abs(monitor.menuBarFontSize - NetSpeedMonitor.defaultMenuBarFontSize) > 0.01 {
                        Button {
                            monitor.resetMenuBarFontSize()
                        } label: {
                            Text(nsLoc("Default", hy: "Լռելյայն", lang: lang))
                                .font(.system(size: 9.5, weight: .medium))
                                .foregroundStyle(cyanAccent.opacity(0.9))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2.5)
                                .background(cyanAccent.opacity(0.12), in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }

                    Text(String(format: "%.1f pt", monitor.menuBarFontSize))
                        .font(.system(size: 11, weight: .semibold).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.92))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2.5)
                        .background(Color.white.opacity(0.08), in: Capsule())
                }

                HStack(spacing: 8) {
                    let canDecrease = monitor.menuBarFontSize > NetSpeedMonitor.minMenuBarFontSize + 0.01
                    let canIncrease = monitor.menuBarFontSize < NetSpeedMonitor.maxMenuBarFontSize - 0.01

                    Button {
                        monitor.decreaseMenuBarFontSize()
                    } label: {
                        Image(systemName: "minus")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(canDecrease ? .white : .white.opacity(0.28))
                            .frame(width: 34, height: 28)
                            .background(Color.white.opacity(canDecrease ? 0.095 : 0.04), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .strokeBorder(Color.white.opacity(canDecrease ? 0.12 : 0.04), lineWidth: 0.6)
                            )
                    }
                    .buttonStyle(.plain)
                    .disabled(!canDecrease)
                    .help(nsLoc("Decrease font size", hy: "Փոքրացնել տառաչափը", lang: lang))

                    // Interactive visual step bar (9.0 .. 13.0 pt in 0.5 pt steps)
                    HStack(spacing: 4) {
                        let steps = stride(
                            from: NetSpeedMonitor.minMenuBarFontSize,
                            through: NetSpeedMonitor.maxMenuBarFontSize,
                            by: NetSpeedMonitor.menuBarFontSizeStep
                        ).map { $0 }
                        ForEach(steps, id: \.self) { sizeVal in
                            let isActive = sizeVal <= monitor.menuBarFontSize + 0.01
                            let isCurrent = abs(sizeVal - monitor.menuBarFontSize) < 0.01
                            Button {
                                monitor.menuBarFontSize = sizeVal
                            } label: {
                                RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                                    .fill(isCurrent ? cyanAccent : (isActive ? Color.white.opacity(0.55) : Color.white.opacity(0.12)))
                                    .frame(maxWidth: .infinity)
                                    .frame(height: isCurrent ? 8 : 5)
                                    .frame(height: 24)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    Button {
                        monitor.increaseMenuBarFontSize()
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(canIncrease ? .black : .white.opacity(0.28))
                            .frame(width: 34, height: 28)
                            .background(
                                (canIncrease ? cyanAccent : Color.white.opacity(0.04)),
                                in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                            )
                    }
                    .buttonStyle(.plain)
                    .disabled(!canIncrease)
                    .help(nsLoc("Increase font size", hy: "Մեծացնել տառաչափը", lang: lang))
                }

                Text(nsLoc("Speed text size in the menu bar (9.0–13.0 pt)", hy: "Արագության թվերի չափը վերևի բարում (9.0–13.0 pt)", lang: lang))
                    .font(.system(size: 9.5, weight: .regular))
                    .foregroundStyle(.white.opacity(0.46))
            }
            .padding(12)
            .background(Color.white.opacity(0.042), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.08), lineWidth: 0.65)
            )

            // 3. Unit Mode
            VStack(alignment: .leading, spacing: 8) {
                Text(nsLoc("Speed Unit", hy: "Չափման միավոր", lang: lang))
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.88))

                HStack(spacing: 6) {
                    ForEach(NetSpeedUnitMode.allCases) { mode in
                        let selected = (monitor.unitMode == mode)
                        Button {
                            monitor.unitMode = mode
                        } label: {
                            Text(mode.label)
                                .font(.system(size: 11, weight: selected ? .semibold : .medium).monospacedDigit())
                                .foregroundStyle(selected ? .black : .white.opacity(0.75))
                                .frame(maxWidth: .infinity)
                                .frame(height: 29)
                                .background(
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .fill(selected ? Color.white : Color.white.opacity(0.065))
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(12)
            .background(Color.white.opacity(0.042), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.08), lineWidth: 0.65)
            )

            // 4. Language (EN / HY)
            HStack {
                HStack(spacing: 6) {
                    Image(systemName: "globe")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(cyanAccent)
                    Text(nsLoc("Language", hy: "Լեզու", lang: lang))
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.88))
                }

                Spacer()

                HStack(spacing: 4) {
                    ForEach(NetSpeedLanguage.allCases) { option in
                        let selected = (monitor.language == option)
                        Button {
                            withAnimation(.easeOut(duration: 0.15)) {
                                monitor.language = option
                            }
                        } label: {
                            Text(option.shortCode)
                                .font(.system(size: 10.5, weight: selected ? .bold : .medium))
                                .foregroundStyle(selected ? .black : .white.opacity(0.75))
                                .frame(width: 44, height: 24)
                                .background(
                                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .fill(selected ? cyanAccent : Color.white.opacity(0.065))
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(Color.white.opacity(0.042), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.08), lineWidth: 0.65)
            )

            // 5. System & Appearance toggles
            VStack(spacing: 10) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(nsLoc("Launch at Login", hy: "Միացնել Mac-ի հետ", lang: lang))
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(.white.opacity(0.90))
                        Text(nsLoc("Start automatically in the menu bar", hy: "Ավտոմատ բացվելու է մենյու բարում", lang: lang))
                            .font(.system(size: 9.5))
                            .foregroundStyle(.white.opacity(0.45))
                    }
                    Spacer()
                    Toggle("", isOn: Binding(
                        get: { loginEnabled },
                        set: { newVal in
                            loginEnabled = newVal
                            onToggleLaunchAtLogin(newVal)
                        }
                    ))
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .tint(cyanAccent)
                }

                Divider().overlay(Color.white.opacity(0.08))

                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(nsLoc("Colored Menu Bar Arrows", hy: "Գունավոր սլաքներ մենյու բարում", lang: lang))
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(.white.opacity(0.90))
                        Text(nsLoc("Cyan ↓ and violet ↑ indicators", hy: "Երկնագույն ↓ և մանուշակագույն ↑", lang: lang))
                            .font(.system(size: 9.5))
                            .foregroundStyle(.white.opacity(0.45))
                    }
                    Spacer()
                    Toggle("", isOn: $monitor.coloredMenuBarArrows)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .tint(cyanAccent)
                }
            }
            .padding(12)
            .background(Color.white.opacity(0.042), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.08), lineWidth: 0.65)
            )

            Button {
                onQuit()
            } label: {
                Text(nsLoc("Quit NetSpeed", hy: "Դուրս գալ NetSpeed-ից", lang: lang))
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.86))
                    .frame(maxWidth: .infinity)
                    .frame(height: 32)
                    .background(Color.red.opacity(0.20), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(Color.red.opacity(0.35), lineWidth: 0.6)
                    )
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 14)
    }
}

// MARK: - Smooth Live Sparkline

private struct NetSpeedSparkline: View {
    let samples: [Double]
    let accent: Color

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let maxVal = max(samples.max() ?? 0, 1024.0 * 10.0)
            let count = max(2, samples.count)

            let points: [CGPoint] = samples.enumerated().map { idx, val in
                let x = w * CGFloat(idx) / CGFloat(count - 1)
                let norm = min(1.0, max(0.0, val / maxVal))
                let y = h - CGFloat(norm) * (h - 4) - 2
                return CGPoint(x: x, y: y)
            }

            ZStack {
                Path { path in
                    guard let first = points.first else { return }
                    path.move(to: CGPoint(x: first.x, y: h))
                    path.addLine(to: first)
                    for i in 1..<points.count {
                        let prev = points[i - 1]
                        let curr = points[i]
                        let mid = CGPoint(x: (prev.x + curr.x) * 0.5, y: (prev.y + curr.y) * 0.5)
                        path.addQuadCurve(to: mid, control: prev)
                    }
                    if let last = points.last {
                        path.addLine(to: last)
                        path.addLine(to: CGPoint(x: last.x, y: h))
                    }
                    path.closeSubpath()
                }
                .fill(
                    LinearGradient(
                        colors: [accent.opacity(0.24), accent.opacity(0.0)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )

                Path { path in
                    guard let first = points.first else { return }
                    path.move(to: first)
                    for i in 1..<points.count {
                        let prev = points[i - 1]
                        let curr = points[i]
                        let mid = CGPoint(x: (prev.x + curr.x) * 0.5, y: (prev.y + curr.y) * 0.5)
                        path.addQuadCurve(to: mid, control: prev)
                    }
                    if let last = points.last {
                        path.addLine(to: last)
                    }
                }
                .stroke(accent, style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
            }
        }
    }
}
