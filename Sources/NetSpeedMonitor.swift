import Foundation
import Darwin
import Network
import Observation
import SystemConfiguration

public enum NetSpeedLanguage: String, CaseIterable, Identifiable, Sendable {
    case en = "en"
    case hy = "hy"

    public var id: String { rawValue }

    public var shortCode: String {
        switch self {
        case .en: return "EN"
        case .hy: return "HY"
        }
    }

    public var displayName: String {
        switch self {
        case .en: return "English (EN)"
        case .hy: return "Հայերեն (HY)"
        }
    }
}

public func nsLoc(_ en: String, hy: String, lang: NetSpeedLanguage) -> String {
    lang == .en ? en : hy
}

public enum NetSpeedRouteKind: Sendable {
    case offline
    case ethernet
    case wifi
    case cellular
    case network

    public func localizedLabel(for lang: NetSpeedLanguage) -> String {
        switch self {
        case .offline:  return nsLoc("Offline", hy: "Անցանց", lang: lang)
        case .ethernet: return "Ethernet"
        case .wifi:     return "Wi-Fi"
        case .cellular: return "5G / USB"
        case .network:  return nsLoc("Network", hy: "Ցանց", lang: lang)
        }
    }
}

public enum NetSpeedScope: String, CaseIterable, Identifiable, Sendable {
    case all = "Բոլորը"
    case wifi = "Wi-Fi"
    case wired = "Լարային"

    public var id: String { rawValue }

    public func localizedTitle(for lang: NetSpeedLanguage) -> String {
        switch (self, lang) {
        case (.all, .en):   return "All"
        case (.all, .hy):   return "Բոլորը"
        case (.wifi, _):    return "Wi-Fi"
        case (.wired, .en): return "Wired"
        case (.wired, .hy): return "Լարային"
        }
    }
}

public enum NetSpeedUnitMode: String, CaseIterable, Identifiable, Sendable {
    case bytes = "B/s"
    case bits = "bps"

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .bytes: return "KB/s · MB/s"
        case .bits:  return "Kbps · Mbps"
        }
    }
}

public enum NetSpeedRefreshInterval: Double, CaseIterable, Identifiable, Sendable {
    case half = 0.5
    case one = 1.0
    case two = 2.0
    case three = 3.0
    case five = 5.0

    public var id: Double { rawValue }

    public func shortLabel(for lang: NetSpeedLanguage) -> String {
        switch (self, lang) {
        case (.half, .en):  return "0.5s"
        case (.one, .en):   return "1s"
        case (.two, .en):   return "2s"
        case (.three, .en): return "3s"
        case (.five, .en):  return "5s"
        case (.half, .hy):  return "0.5 վ"
        case (.one, .hy):   return "1 վ"
        case (.two, .hy):   return "2 վ"
        case (.three, .hy): return "3 վ"
        case (.five, .hy):  return "5 վ"
        }
    }

    public func caption(for lang: NetSpeedLanguage) -> String {
        switch self {
        case .half:
            return nsLoc("Fast mode — updates twice per second", hy: "Արագ ռեժիմ՝ վայրկյանում 2 անգամ թարմացում", lang: lang)
        case .one:
            return nsLoc("Balanced and easy on the eyes (default)", hy: "Հավասարակշռված և աչքի համար հաճելի (լռելյայն)", lang: lang)
        case .two:
            return nsLoc("Calm rhythm — updates every 2 seconds", hy: "Հանգիստ ռիթմ՝ ամեն 2 վայրկյանը մեկ", lang: lang)
        case .three:
            return nsLoc("Power-saving — updates every 3 seconds", hy: "Դանդաղ և խնայող՝ ամեն 3 վայրկյանը մեկ", lang: lang)
        case .five:
            return nsLoc("Maximum efficiency — updates every 5 seconds", hy: "Առավելագույն խնայող՝ ամեն 5 վայրկյանը մեկ", lang: lang)
        }
    }

    public var milliseconds: Int {
        Int((rawValue * 1000.0).rounded())
    }
}

public struct NetSpeedDisplayValue: Sendable, Hashable {
    public let number: String
    public let unit: String
    public let full: String
}

/// Pure Sendable snapshot computed on the background utility queue.
private struct SampleSnapshot: Sendable {
    let wifiDownloadBps: Double
    let wifiUploadBps: Double
    let wiredDownloadBps: Double
    let wiredUploadBps: Double
    let deltaRxBytes: UInt64
    let deltaTxBytes: UInt64
    let isBaselineOnly: Bool
}

/// Thread-safe background sampler using BSD `getifaddrs` (AF_LINK / if_data).
/// Never touches CoreWLAN, airportd, or subprocesses — zero log noise, zero sandbox issues.
private final class KernelCounterSampler: @unchecked Sendable {
    private var prevCounters: [String: (rx: UInt32, tx: UInt32)] = [:]
    private var prevTime: TimeInterval = 0
    private var hasBaseline: Bool = false
    private var wifiNames: Set<String> = ["en0"]

    init() {
        refreshInterfaceTypes()
    }

    func resetBaseline() {
        prevCounters.removeAll(keepingCapacity: true)
        prevTime = 0
        hasBaseline = false
    }

    /// Event-driven lookup of Wi-Fi BSD interface names via SystemConfiguration (no CoreWLAN / airportd).
    func refreshInterfaceTypes() {
        var found: Set<String> = []
        if let list = SCNetworkInterfaceCopyAll() as? [SCNetworkInterface] {
            for iface in list {
                if let type = SCNetworkInterfaceGetInterfaceType(iface),
                   CFEqual(type, kSCNetworkInterfaceTypeIEEE80211),
                   let bsd = SCNetworkInterfaceGetBSDName(iface) as String? {
                    found.insert(bsd)
                }
            }
        }
        wifiNames = found.isEmpty ? ["en0"] : found
    }

    func sample() -> SampleSnapshot {
        var ifaddrPtr: UnsafeMutablePointer<ifaddrs>?
        let now = ProcessInfo.processInfo.systemUptime

        guard getifaddrs(&ifaddrPtr) == 0, let first = ifaddrPtr else {
            return SampleSnapshot(
                wifiDownloadBps: 0, wifiUploadBps: 0,
                wiredDownloadBps: 0, wiredUploadBps: 0,
                deltaRxBytes: 0, deltaTxBytes: 0,
                isBaselineOnly: !hasBaseline
            )
        }
        defer { freeifaddrs(ifaddrPtr) }

        var currentCounters: [String: (rx: UInt32, tx: UInt32)] = [:]
        currentCounters.reserveCapacity(8)

        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let current = cursor {
            defer { cursor = current.pointee.ifa_next }

            guard let addr = current.pointee.ifa_addr,
                  addr.pointee.sa_family == UInt8(AF_LINK),
                  let dataPtr = current.pointee.ifa_data,
                  let namePtr = current.pointee.ifa_name else {
                continue
            }

            let flags = Int32(current.pointee.ifa_flags)
            guard (flags & IFF_UP) != 0,
                  (flags & IFF_RUNNING) != 0,
                  (flags & IFF_LOOPBACK) == 0 else {
                continue
            }

            // Physical Wi-Fi, Ethernet, USB LAN, iPhone USB, 4G USB modems all expose `en*` interfaces.
            // Excluding utun/bridge/awdl/llw prevents double-counting VPN and AirDrop traffic.
            if namePtr[0] != 101 || namePtr[1] != 110 { // ASCII "en"
                continue
            }

            let name = String(cString: namePtr)
            let ifData = dataPtr.assumingMemoryBound(to: if_data.self).pointee
            currentCounters[name] = (rx: ifData.ifi_ibytes, tx: ifData.ifi_obytes)
        }

        if !hasBaseline {
            prevCounters = currentCounters
            prevTime = now
            hasBaseline = true
            return SampleSnapshot(
                wifiDownloadBps: 0, wifiUploadBps: 0,
                wiredDownloadBps: 0, wiredUploadBps: 0,
                deltaRxBytes: 0, deltaTxBytes: 0,
                isBaselineOnly: true
            )
        }

        let dt = max(0.1, now - prevTime)
        // Guard against sleep/wake jumps or driver counter resets (10 Gbps max plausible)
        let maxPlausibleBps: Double = 1_250_000_000

        var wifiRxDelta: UInt64 = 0
        var wifiTxDelta: UInt64 = 0
        var wiredRxDelta: UInt64 = 0
        var wiredTxDelta: UInt64 = 0

        for (name, cur) in currentCounters {
            guard let prev = prevCounters[name] else { continue }
            let dRx = Self.delta32(from: prev.rx, to: cur.rx)
            let dTx = Self.delta32(from: prev.tx, to: cur.tx)
            if Double(dRx) / dt > maxPlausibleBps || Double(dTx) / dt > maxPlausibleBps {
                continue
            }
            if wifiNames.contains(name) {
                wifiRxDelta &+= dRx
                wifiTxDelta &+= dTx
            } else {
                wiredRxDelta &+= dRx
                wiredTxDelta &+= dTx
            }
        }

        prevCounters = currentCounters
        prevTime = now

        return SampleSnapshot(
            wifiDownloadBps: Double(wifiRxDelta) / dt,
            wifiUploadBps: Double(wifiTxDelta) / dt,
            wiredDownloadBps: Double(wiredRxDelta) / dt,
            wiredUploadBps: Double(wiredTxDelta) / dt,
            deltaRxBytes: wifiRxDelta &+ wiredRxDelta,
            deltaTxBytes: wifiTxDelta &+ wiredTxDelta,
            isBaselineOnly: false
        )
    }

    private static func delta32(from old: UInt32, to new: UInt32) -> UInt64 {
        if new >= old { return UInt64(new - old) }
        return (UInt64(UInt32.max) - UInt64(old)) + UInt64(new) + 1
    }
}

@MainActor
@Observable
public final class NetSpeedMonitor {
    public static let shared = NetSpeedMonitor()

    private static let refreshIntervalKey = "netspeed_mac_refresh_interval_v1"
    private static let unitModeKey = "netspeed_mac_unit_mode_v1"
    private static let scopeKey = "netspeed_mac_scope_v1"
    private static let coloredArrowsKey = "netspeed_mac_colored_arrows_v1"
    private static let menuBarFontSizeKey = "netspeed_mac_menubar_font_size_v1"
    private static let languageKey = "netspeed_mac_language_v1"

    public var language: NetSpeedLanguage = {
        if let raw = UserDefaults.standard.string(forKey: "netspeed_mac_language_v1"),
           let lang = NetSpeedLanguage(rawValue: raw) {
            return lang
        }
        return .en
    }() {
        didSet {
            UserDefaults.standard.set(language.rawValue, forKey: Self.languageKey)
        }
    }

    public static let minMenuBarFontSize: Double = 9.0
    public static let maxMenuBarFontSize: Double = 13.0
    public static let defaultMenuBarFontSize: Double = 11.0
    public static let menuBarFontSizeStep: Double = 0.5

    public var selectedScope: NetSpeedScope = {
        if let raw = UserDefaults.standard.string(forKey: "netspeed_mac_scope_v1"),
           let scope = NetSpeedScope(rawValue: raw) {
            return scope
        }
        return .all
    }() {
        didSet {
            UserDefaults.standard.set(selectedScope.rawValue, forKey: Self.scopeKey)
            notifyMenuBar()
        }
    }

    public var unitMode: NetSpeedUnitMode = {
        if let raw = UserDefaults.standard.string(forKey: "netspeed_mac_unit_mode_v1"),
           let mode = NetSpeedUnitMode(rawValue: raw) {
            return mode
        }
        return .bytes
    }() {
        didSet {
            UserDefaults.standard.set(unitMode.rawValue, forKey: Self.unitModeKey)
            notifyMenuBar()
        }
    }

    public var coloredMenuBarArrows: Bool = {
        if UserDefaults.standard.object(forKey: "netspeed_mac_colored_arrows_v1") == nil {
            return true
        }
        return UserDefaults.standard.bool(forKey: "netspeed_mac_colored_arrows_v1")
    }() {
        didSet {
            UserDefaults.standard.set(coloredMenuBarArrows, forKey: Self.coloredArrowsKey)
            notifyMenuBar()
        }
    }

    public var menuBarFontSize: Double = {
        let saved = UserDefaults.standard.double(forKey: "netspeed_mac_menubar_font_size_v1")
        if saved >= 9.0 && saved <= 13.0 {
            return (saved * 2.0).rounded() / 2.0
        }
        return 11.0
    }() {
        didSet {
            let clamped = min(Self.maxMenuBarFontSize, max(Self.minMenuBarFontSize, (menuBarFontSize * 2.0).rounded() / 2.0))
            if clamped != menuBarFontSize {
                menuBarFontSize = clamped
                return
            }
            UserDefaults.standard.set(menuBarFontSize, forKey: Self.menuBarFontSizeKey)
            notifyMenuBar()
        }
    }

    public func increaseMenuBarFontSize() {
        menuBarFontSize = min(Self.maxMenuBarFontSize, menuBarFontSize + Self.menuBarFontSizeStep)
    }

    public func decreaseMenuBarFontSize() {
        menuBarFontSize = max(Self.minMenuBarFontSize, menuBarFontSize - Self.menuBarFontSizeStep)
    }

    public func resetMenuBarFontSize() {
        menuBarFontSize = Self.defaultMenuBarFontSize
    }

    public var refreshInterval: NetSpeedRefreshInterval = {
        let saved = UserDefaults.standard.double(forKey: "netspeed_mac_refresh_interval_v1")
        return NetSpeedRefreshInterval(rawValue: saved) ?? .one
    }() {
        didSet {
            UserDefaults.standard.set(refreshInterval.rawValue, forKey: Self.refreshIntervalKey)
            if isRunning && !isPausedForSleep {
                scheduleTimer()
            }
        }
    }

    // Live per-interface throughput (bytes/sec)
    public private(set) var wifiDownloadBps: Double = 0
    public private(set) var wifiUploadBps: Double = 0
    public private(set) var wiredDownloadBps: Double = 0
    public private(set) var wiredUploadBps: Double = 0

    // Peak & session counters
    public private(set) var peakDownloadBps: Double = 0
    public private(set) var peakUploadBps: Double = 0
    public private(set) var sessionRxBytes: UInt64 = 0
    public private(set) var sessionTxBytes: UInt64 = 0

    // Event-driven active route state via NWPathMonitor
    public private(set) var activeRouteKind: NetSpeedRouteKind = .wifi
    public var activeRouteLabel: String {
        activeRouteKind.localizedLabel(for: language)
    }
    public private(set) var isConnected: Bool = true
    public private(set) var isRunning: Bool = false

    // Rolling sparkline history (28 points)
    public private(set) var downloadHistory: [Double] = Array(repeating: 0, count: 28)

    // Direct zero-overhead callback for the AppKit status bar view
    public var onMenuBarUpdate: ((
        _ uploadText: String,
        _ downloadText: String,
        _ upActive: Bool,
        _ downActive: Bool,
        _ isConnected: Bool,
        _ coloredArrows: Bool,
        _ fontSize: CGFloat,
        _ unitMode: NetSpeedUnitMode
    ) -> Void)?

    private let sampleQueue = DispatchQueue(label: "am.vaxan.netspeed.sampler", qos: .utility)
    private let sampler = KernelCounterSampler()
    private var timer: DispatchSourceTimer?
    private var pathMonitor: NWPathMonitor?
    private var isPausedForSleep: Bool = false

    private init() {}

    public var currentDownloadBps: Double {
        switch selectedScope {
        case .all:   return wifiDownloadBps + wiredDownloadBps
        case .wifi:  return wifiDownloadBps
        case .wired: return wiredDownloadBps
        }
    }

    public var currentUploadBps: Double {
        switch selectedScope {
        case .all:   return wifiUploadBps + wiredUploadBps
        case .wifi:  return wifiUploadBps
        case .wired: return wiredUploadBps
        }
    }

    public var sessionTotalBytes: UInt64 {
        sessionRxBytes &+ sessionTxBytes
    }

    public func start() {
        guard !isRunning else { return }
        isRunning = true
        isPausedForSleep = false
        startPathMonitor()
        sampleQueue.async { [sampler] in
            sampler.resetBaseline()
            _ = sampler.sample()
        }
        scheduleTimer()
        notifyMenuBar()
    }

    public func stop() {
        isRunning = false
        isPausedForSleep = false
        cancelTimer()
        pathMonitor?.cancel()
        pathMonitor = nil
    }

    /// Pause timer completely when display or Mac sleeps (0.0% CPU, zero wakeups).
    public func pauseForSleep() {
        guard isRunning, !isPausedForSleep else { return }
        isPausedForSleep = true
        cancelTimer()
    }

    /// Resume cleanly after display or Mac wakes without spike artifacts.
    public func resumeAfterWake() {
        guard isRunning, isPausedForSleep else { return }
        isPausedForSleep = false
        wifiDownloadBps = 0
        wifiUploadBps = 0
        wiredDownloadBps = 0
        wiredUploadBps = 0
        sampleQueue.async { [sampler] in
            sampler.refreshInterfaceTypes()
            sampler.resetBaseline()
            _ = sampler.sample()
        }
        scheduleTimer()
        notifyMenuBar()
    }

    public func resetSession() {
        peakDownloadBps = 0
        peakUploadBps = 0
        sessionRxBytes = 0
        sessionTxBytes = 0
        downloadHistory = Array(repeating: 0, count: 28)
    }

    private func cancelTimer() {
        timer?.setEventHandler {}
        timer?.cancel()
        timer = nil
    }

    private func scheduleTimer() {
        cancelTimer()
        let intervalMs = refreshInterval.milliseconds
        let leewayMs = min(150, max(30, intervalMs / 8))

        let source = DispatchSource.makeTimerSource(flags: [], queue: sampleQueue)
        source.schedule(
            deadline: .now() + .milliseconds(intervalMs),
            repeating: .milliseconds(intervalMs),
            leeway: .milliseconds(leewayMs)
        )
        source.setEventHandler { [weak self, sampler] in
            let snap = sampler.sample()
            guard !snap.isBaselineOnly else { return }
            DispatchQueue.main.async { [weak self] in
                self?.apply(snap)
            }
        }
        source.resume()
        timer = source
    }

    private func startPathMonitor() {
        pathMonitor?.cancel()
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self, sampler] path in
            sampler.refreshInterfaceTypes()
            let ok = (path.status == .satisfied)
            let kind: NetSpeedRouteKind
            if !ok {
                kind = .offline
            } else if path.usesInterfaceType(.wiredEthernet) {
                kind = .ethernet
            } else if path.usesInterfaceType(.wifi) {
                kind = .wifi
            } else if path.usesInterfaceType(.cellular) {
                kind = .cellular
            } else {
                kind = .network
            }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.activeRouteKind = kind
                self.isConnected = ok
                self.notifyMenuBar()
            }
        }
        monitor.start(queue: sampleQueue)
        self.pathMonitor = monitor
    }

    private func apply(_ snap: SampleSnapshot) {
        wifiDownloadBps = snap.wifiDownloadBps
        wifiUploadBps = snap.wifiUploadBps
        wiredDownloadBps = snap.wiredDownloadBps
        wiredUploadBps = snap.wiredUploadBps

        sessionRxBytes &+= snap.deltaRxBytes
        sessionTxBytes &+= snap.deltaTxBytes

        let curDn = currentDownloadBps
        let curUp = currentUploadBps
        if curDn > peakDownloadBps { peakDownloadBps = curDn }
        if curUp > peakUploadBps { peakUploadBps = curUp }

        downloadHistory.append(curDn)
        if downloadHistory.count > 28 {
            downloadHistory.removeFirst(downloadHistory.count - 28)
        }

        notifyMenuBar()
    }

    public func notifyMenuBar() {
        let up = currentUploadBps
        let dn = currentDownloadBps
        let upStr = Self.formatMenuBarSpeed(up, mode: unitMode)
        let dnStr = Self.formatMenuBarSpeed(dn, mode: unitMode)
        onMenuBarUpdate?(upStr, dnStr, up >= 1024, dn >= 1024, isConnected, coloredMenuBarArrows, CGFloat(menuBarFontSize), unitMode)
    }

    // MARK: - Formatting Helpers

    public static func formatSpeed(_ bytesPerSec: Double, mode: NetSpeedUnitMode = .bytes) -> NetSpeedDisplayValue {
        let raw = max(0, bytesPerSec)
        if mode == .bits {
            let bits = raw * 8.0
            if bits < 100 {
                return NetSpeedDisplayValue(number: "0", unit: "Kbps", full: "0 Kbps")
            }
            let kbps = bits / 1000.0
            if kbps < 1000.0 {
                let num = kbps < 10.0 ? String(format: "%.1f", kbps) : String(format: "%.0f", kbps)
                return NetSpeedDisplayValue(number: num, unit: "Kbps", full: "\(num) Kbps")
            }
            let mbps = kbps / 1000.0
            if mbps < 1000.0 {
                let num = mbps < 100.0 ? String(format: "%.1f", mbps) : String(format: "%.0f", mbps)
                return NetSpeedDisplayValue(number: num, unit: "Mbps", full: "\(num) Mbps")
            }
            let gbps = mbps / 1000.0
            let num = String(format: "%.2f", gbps)
            return NetSpeedDisplayValue(number: num, unit: "Gbps", full: "\(num) Gbps")
        }

        if raw < 10 {
            return NetSpeedDisplayValue(number: "0", unit: "KB/s", full: "0 KB/s")
        }
        let kb = raw / 1024.0
        if kb < 1024.0 {
            let num = kb < 10.0 ? String(format: "%.1f", kb) : String(format: "%.0f", kb)
            return NetSpeedDisplayValue(number: num, unit: "KB/s", full: "\(num) KB/s")
        }
        let mb = kb / 1024.0
        if mb < 1024.0 {
            let num = mb < 100.0 ? String(format: "%.1f", mb) : String(format: "%.0f", mb)
            return NetSpeedDisplayValue(number: num, unit: "MB/s", full: "\(num) MB/s")
        }
        let gb = mb / 1024.0
        let num = String(format: "%.2f", gb)
        return NetSpeedDisplayValue(number: num, unit: "GB/s", full: "\(num) GB/s")
    }

    public static func formatMenuBarSpeed(_ bytesPerSec: Double, mode: NetSpeedUnitMode) -> String {
        formatSpeed(bytesPerSec, mode: mode).full
    }

    public static func formatBytes(_ bytes: UInt64) -> String {
        let b = Double(bytes)
        if b < 1024.0 { return "\(bytes) B" }
        let kb = b / 1024.0
        if kb < 1024.0 { return String(format: "%.0f KB", kb) }
        let mb = kb / 1024.0
        if mb < 1024.0 { return mb < 10 ? String(format: "%.1f MB", mb) : String(format: "%.0f MB", mb) }
        let gb = mb / 1024.0
        return String(format: "%.2f GB", gb)
    }

    public static func arcProgress(for bytesPerSec: Double, ceilingMB: Double = 125.0) -> Double {
        let kb = bytesPerSec / 1024.0
        if kb < 0.2 { return 0.0 }
        let maxKB = max(1024.0, ceilingMB * 1024.0)
        let ratio = log10(max(1.0, kb) + 1.0) / log10(maxKB + 1.0)
        return min(1.0, max(0.03, ratio))
    }
}
