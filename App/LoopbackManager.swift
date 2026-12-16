import Foundation
import Network
import NetworkExtension
import os.log

/// Which route supplies the 10.7.0.1 device tunnel.
///
/// - `builtin`: the App's own TunnelProv.appex starts a local reflection tunnel.
///   This occupies the single VPN slot iOS allows, so it must not be started while
///   an external loopback tool is in use.
/// - `external`: an already-running LocalDevVPN / Shadowrocket / Surge maps
///   10.7.0.1/32 back to this App. No VPN configuration is installed or started.
///
/// The choice is persisted and defaults to `external`, so installing this build never
/// displaces whatever VPN the user already has.
enum TunnelMode: String, CaseIterable, Identifiable {
    case builtin = "builtin"
    case external = "external"

    var id: String { rawValue }
    var title: String {
        switch self {
        case .builtin: return "内置回环"
        case .external: return "外部回环"
        }
    }
    var detail: String {
        switch self {
        case .builtin: return "由本 App 自带的隧道扩展提供 10.7.0.1，无需外部 VPN 工具；会占用 iOS 唯一的 VPN 通道。"
        case .external: return "使用 LocalDevVPN / 代理工具提供的 10.7.0.1 回环；本 App 不启动任何内置 VPN。"
        }
    }
}

/// Owns the loopback route for every connection path (install screen, home cards,
/// diagnostics). `ensureRoute()` is the single entry point and dispatches on `mode`.
@MainActor
final class LoopbackManager: ObservableObject {

    static let shared = LoopbackManager()

    static let providerBundleIdentifier = "dev.carrierselector.ios.TunnelProv"
    static let profileName = "18PM5G 回环"
    static let iface = "10.7.0.1"
    static let peer = "10.7.0.2"
    static let prefix = 32
    static let devicePort: UInt16 = 49152

    private static let modeKey = "dev.carrierselector.ios.loopbackMode"

    @Published var mode: TunnelMode {
        didSet {
            guard mode != oldValue else { return }
            UserDefaults.standard.set(mode.rawValue, forKey: Self.modeKey)
            let previous = oldValue
            Task { @MainActor [weak self] in
                guard let self else { return }
                await self.handleModeChange(from: previous)
            }
        }
    }
    @Published private(set) var activeRoute: String = "未检测"
    @Published private(set) var routeUp = false
    @Published private(set) var busy = false
    @Published private(set) var lastError: String?
    @Published private(set) var probeResult: String?
    @Published private(set) var probing = false
    @Published private(set) var status: NEVPNStatus = .invalid
    @Published private(set) var installed = false

    private var manager: NETunnelProviderManager?
    private var observer: NSObjectProtocol?
    private let log = Logger(subsystem: "dev.carrierselector.ios", category: "loopback")

    private init() {
        let saved = UserDefaults.standard.string(forKey: Self.modeKey) ?? ""
        mode = TunnelMode(rawValue: saved) ?? .external
        observer = NotificationCenter.default.addObserver(
            forName: .NEVPNStatusDidChange, object: nil, queue: .main
        ) { [weak self] note in
            guard let connection = note.object as? NEVPNConnection else { return }
            Task { @MainActor in
                guard let self, connection === self.manager?.connection else { return }
                self.status = connection.status
                if self.mode == .builtin {
                    self.routeUp = connection.status == .connected
                    self.activeRoute = connection.status == .connected
                        ? "内置回环（隧道已连接）" : "内置回环（未连接）"
                }
                if connection.status == .disconnected, let error = connection.error {
                    self.lastError = error.localizedDescription
                }
            }
        }
    }

    // MARK: - Derived state

    var isConnected: Bool { mode == .builtin ? status == .connected : routeUp }

    var isTransitioning: Bool {
        if probing || busy { return true }
        guard mode == .builtin else { return false }
        return status == .connecting || status == .reasserting || status == .disconnecting
    }

    var statusText: String {
        switch mode {
        case .external:
            return routeUp ? "外部回环已连通" : "未检测到外部回环"
        case .builtin:
            switch status {
            case .connected: return "内置回环已连接"
            case .connecting: return "正在启动内置隧道…"
            case .reasserting: return "内置隧道重连中…"
            case .disconnecting: return "正在关闭内置隧道…"
            case .disconnected: return installed ? "内置隧道未开启" : "尚未配置内置隧道"
            case .invalid: return installed ? "内置隧道不可用" : "尚未配置内置隧道"
            @unknown default: return "未知状态"
            }
        }
    }

    var statusSymbol: String {
        switch mode {
        case .external:
            return routeUp ? "checkmark.shield.fill" : "shield.slash"
        case .builtin:
            switch status {
            case .connected: return "checkmark.shield.fill"
            case .connecting, .reasserting, .disconnecting: return "arrow.triangle.2.circlepath"
            default: return "shield.slash"
            }
        }
    }

    // MARK: - Mode switching

    /// Switching to external releases the VPN slot; switching to builtin starts our
    /// own tunnel so the selected mode takes effect immediately.
    private func handleModeChange(from previous: TunnelMode) async {
        if previous == .builtin {
            manager?.connection.stopVPNTunnel()
            manager = nil
            installed = false
            status = .invalid
        }
        lastError = nil
        probeResult = nil
        routeUp = false
        activeRoute = "未检测"
        _ = await ensureRoute()
    }

    /// Explicit switch for call sites that prefer a method over the Picker binding.
    func setMode(_ newMode: TunnelMode) {
        mode = newMode
    }

    // MARK: - Route check

    /// Non-destructive TCP probe of 10.7.0.1:49152. Never touches any VPN profile.
    func reachable(timeout: TimeInterval = 1.5) async -> Bool {
        await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
            let gate = NSLock()
            var finished = false
            let connection = NWConnection(
                host: NWEndpoint.Host(Self.iface),
                port: NWEndpoint.Port(rawValue: Self.devicePort)!,
                using: .tcp
            )
            let finish: (Bool) -> Void = { value in
                gate.lock()
                if finished { gate.unlock(); return }
                finished = true
                gate.unlock()
                connection.cancel()
                continuation.resume(returning: value)
            }
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready: finish(true)
                case .failed, .waiting: finish(false)
                default: break
                }
            }
            connection.start(queue: .global(qos: .userInitiated))
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { finish(false) }
        }
    }

    /// Single entry point for every connection attempt. Dispatches on `mode`:
    /// external only probes, builtin brings up the in-app tunnel.
    @discardableResult
    func ensureRoute() async -> Bool {
        lastError = nil
        switch mode {
        case .external:
            let ok = await reachable()
            routeUp = ok
            activeRoute = ok ? "外部回环（已连通 10.7.0.1）" : "外部回环（未连通）"
            if !ok {
                lastError = "检测不到 10.7.0.1 回环。请打开 LocalDevVPN、在代理工具里加入 10.7.0.1/32 回环路由，或切换为内置回环。"
                log.error("external loopback not reachable")
            }
            return ok
        case .builtin:
            let ok = await ensureStarted()
            routeUp = ok
            activeRoute = ok ? "内置回环（隧道已连接）" : "内置回环（未连接）"
            return ok
        }
    }

    // MARK: - Lifecycle

    func refresh() async {
        switch mode {
        case .external: _ = await ensureRoute()
        case .builtin: await refreshBuiltin()
        }
    }

    func start() async { _ = await ensureRoute() }

    func stop() {
        switch mode {
        case .external:
            routeUp = false
            activeRoute = "未检测"
        case .builtin:
            manager?.connection.stopVPNTunnel()
            routeUp = false
            activeRoute = "未检测"
        }
    }

    /// Legacy call sites. In builtin mode this is the real tunnel bootstrap.
    @discardableResult
    func ensureStarted() async -> Bool {
        if mode == .external { return await ensureRoute() }
        if isConnected { return true }
        busy = true
        defer { busy = false }
        do {
            let target = try await installedManager()
            if target.isEnabled == false {
                target.isEnabled = true
                try await Self.save(target)
            }
            try? target.connection.startVPNTunnel()
            for _ in 0..<20 {
                if target.connection.status == .connected { break }
                try? await Task.sleep(nanoseconds: 250_000_000)
            }
            status = target.connection.status
            lastError = target.connection.error?.localizedDescription
            if target.connection.status != .connected && lastError == nil {
                lastError = "内置隧道未能启动：当前签名证书可能缺少 NetworkExtension(packet-tunnel-provider) 权限，请改用外部回环。"
            }
            return target.connection.status == .connected
        } catch {
            lastError = error.localizedDescription
            status = manager?.connection.status ?? .invalid
            log.error("ensureStarted failed: \(error.localizedDescription, privacy: .public)")
            return false
        }
    }

    func reinstall() async {
        guard mode == .builtin else { _ = await ensureRoute(); return }
        busy = true
        defer { busy = false }
        do {
            if installed, let existing = try? await installedManager(createIfMissing: false) {
                try await Self.remove(existing)
            }
            manager = nil
            installed = false
            status = .invalid
            let created = try await installedManager()
            created.isEnabled = true
            try await Self.save(created)
            installed = true
        } catch {
            lastError = error.localizedDescription
        }
    }

    // MARK: - Builtin profile management

    /// Loads an existing profile or creates one, then publishes current state.
    private func refreshBuiltin() async {
        do {
            let managers = try await Self.loadAll()
            let match = managers.first { candidate in
                (candidate.protocolConfiguration as? NETunnelProviderProtocol)?.providerBundleIdentifier
                    == Self.providerBundleIdentifier
            }
            manager = match
            installed = match != nil
            status = match?.connection.status ?? .invalid
            routeUp = status == .connected
            activeRoute = routeUp ? "内置回环（隧道已连接）" : "内置回环（未连接）"
        } catch {
            installed = false
            status = .invalid
            routeUp = false
            activeRoute = "内置回环（未连接）"
            lastError = error.localizedDescription
            log.error("loadAllFromPreferences failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func installedManager(createIfMissing: Bool = true) async throws -> NETunnelProviderManager {
        if let manager { return manager }
        let managers = try await Self.loadAll()
        if let match = managers.first(where: {
            ($0.protocolConfiguration as? NETunnelProviderProtocol)?.providerBundleIdentifier
                == Self.providerBundleIdentifier
        }) {
            manager = match
            installed = true
            return match
        }
        guard createIfMissing else { throw LoopbackError.notInstalled }
        let created = NETunnelProviderManager()
        let proto = NETunnelProviderProtocol()
        proto.providerBundleIdentifier = Self.providerBundleIdentifier
        proto.serverAddress = Self.iface
        proto.providerConfiguration = [
            "tunnelIfaceIP": Self.iface,
            "tunnelPeerIP": Self.peer,
            "tunnelPrefix": Self.prefix,
            "tunnelMTU": 1400,
        ]
        created.protocolConfiguration = proto
        created.localizedDescription = Self.profileName
        created.isEnabled = true
        try await Self.save(created)
        manager = created
        installed = true
        return created
    }

    // MARK: - Connectivity probe

    /// TCP handshake against the device transport port. No pairing data is sent here.
    func probe() async {
        probing = true
        probeResult = nil
        defer { probing = false }
        let result = await withCheckedContinuation { (continuation: CheckedContinuation<String, Never>) in
            let gate = NSLock()
            var finished = false
            let connection = NWConnection(
                host: NWEndpoint.Host(Self.iface),
                port: NWEndpoint.Port(rawValue: Self.devicePort)!,
                using: .tcp
            )
            let finish: (String) -> Void = { text in
                gate.lock()
                if finished { gate.unlock(); return }
                finished = true
                gate.unlock()
                connection.cancel()
                continuation.resume(returning: text)
            }
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready: finish("回环可用：\(Self.iface):\(Self.devicePort) 握手成功")
                case .failed(let error): finish("连不上：\(error.localizedDescription)")
                case .waiting(let error): finish("等待中：\(error.localizedDescription)")
                default: break
                }
            }
            connection.start(queue: .global(qos: .userInitiated))
            DispatchQueue.global().asyncAfter(deadline: .now() + 6) {
                finish("超时：6 秒内没有响应，请确认回环路由已生效")
            }
        }
        probeResult = result
    }

    // MARK: - Async wrappers for the callback-only APIs

    private static func loadAll() async throws -> [NETunnelProviderManager] {
        try await withCheckedThrowingContinuation { continuation in
            NETunnelProviderManager.loadAllFromPreferences { managers, error in
                if let error { continuation.resume(throwing: error); return }
                continuation.resume(returning: managers ?? [])
            }
        }
    }

    private static func save(_ manager: NETunnelProviderManager) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            manager.saveToPreferences { error in
                if let error { continuation.resume(throwing: error); return }
                // A saved profile must be re-read before startVPNTunnel reflects it.
                manager.loadFromPreferences { loadError in
                    if let loadError { continuation.resume(throwing: loadError); return }
                    continuation.resume()
                }
            }
        }
    }

    private static func remove(_ manager: NETunnelProviderManager) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            manager.removeFromPreferences { error in
                if let error { continuation.resume(throwing: error); return }
                continuation.resume()
            }
        }
    }
}

enum LoopbackError: LocalizedError {
    case notInstalled

    var errorDescription: String? {
        switch self {
        case .notInstalled: return "还没有保存过内置回环隧道配置"
        }
    }
}
