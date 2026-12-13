import Foundation
import Network
import NetworkExtension
import os.log

/// Which tunnel provides the 10.7.0.1 device route.
///
/// iOS only allows one VPN configuration active at a time, so the in-app tunnel and an
/// external tunnel (LocalDevVPN / Shadowrocket / Surge …) are mutually exclusive. Letting
/// the user pick avoids the common failure where the in-app extension cannot be signed
/// (no packet-tunnel-provider entitlement) yet it still tries to start and displaces a
/// perfectly working external tunnel.
enum TunnelMode: String, CaseIterable, Identifiable {
    /// Try the already-connected route first; only fall back to the in-app tunnel.
    case auto = "auto"
    /// Only ever use the in-app TunnelProv extension.
    case builtin = "builtin"
    /// Never touch the in-app tunnel; rely on an external VPN already providing 10.7.0.1/32.
    case external = "external"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .auto: return "自动（推荐）"
        case .builtin: return "内置隧道"
        case .external: return "外部隧道"
        }
    }

    var detail: String {
        switch self {
        case .auto: return "先用已连通的外部隧道；连不上再尝试启动本 App 的内置隧道。"
        case .builtin: return "只用本 App 自带的 TunnelProv 扩展，不依赖外部 App。"
        case .external: return "完全不碰内置隧道，用你已连好的 LocalDevVPN / 代理工具提供的 10.7.0.1 回环。"
        }
    }
}

/// Owns the loopback tunnel and, more importantly, decides *which* tunnel supplies the
/// 10.7.0.1 device route. Every caller goes through `ensureRoute()` so the mode is honored
/// consistently (install screen, read-SIM button, diagnostics).
@MainActor
final class LoopbackManager: ObservableObject {

    static let shared = LoopbackManager()

    private static let modeDefaultsKey = "dev.carrierselector.loopback.mode"

    static let providerBundleIdentifier = "dev.carrierselector.ios.TunnelProv"
    static let profileName = "18PM5G 回环"
    static let iface = "10.7.0.1"
    static let peer = "10.7.0.2"
    static let prefix = 32
    static let devicePort: UInt16 = 49152

    /// Persisted user choice: which tunnel supplies the device route.
    @Published var mode: TunnelMode {
        didSet { UserDefaults.standard.set(mode.rawValue, forKey: Self.modeDefaultsKey) }
    }
    /// The route actually used by the most recent `ensureRoute()` call, for UI display.
    @Published private(set) var activeRoute: String = "未检测"

    @Published private(set) var status: NEVPNStatus = .invalid
    @Published private(set) var installed = false
    @Published private(set) var busy = false
    @Published private(set) var lastError: String?
    @Published private(set) var probeResult: String?
    @Published private(set) var probing = false

    private var manager: NETunnelProviderManager?
    private var observer: NSObjectProtocol?
    private let log = Logger(subsystem: "dev.carrierselector.ios", category: "loopback")

    private init() {
        let saved = UserDefaults.standard.string(forKey: Self.modeDefaultsKey) ?? ""
        mode = TunnelMode(rawValue: saved) ?? .auto
        observer = NotificationCenter.default.addObserver(
            forName: .NEVPNStatusDidChange, object: nil, queue: .main
        ) { [weak self] note in
            guard let connection = note.object as? NEVPNConnection else { return }
            Task { @MainActor in
                guard let self, connection === self.manager?.connection else { return }
                self.status = connection.status
                // iOS 26 removed NEVPNConnection.error. The concrete disconnect error
                // is now delivered via fetchLastDisconnectError(completionHandler:);
                // surface the status here and let probe()/diagnostics report details.
                if connection.status == .disconnected {
                    self.lastError = "隧道已断开"
                }
            }
        }
    }

    // MARK: - Derived state

    var isConnected: Bool { status == .connected }
    var isTransitioning: Bool {
        status == .connecting || status == .reasserting || status == .disconnecting
    }

    // MARK: - Route decision

    /// Quick, non-destructive check: is 10.7.0.1:49152 reachable right now?
    /// True means *some* route is already delivering packets to the device port — an
    /// external tunnel (LocalDevVPN/Shadowrocket/Surge) or our own builtin one. This call
    /// never starts, saves or stops any VPN profile.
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

    /// The single entry point every connection attempt goes through. Honors `mode`:
    ///   .external -> probe only, never touch the builtin profile (so an external VPN
    ///                already providing 10.7.0.1 is not displaced).
    ///   .builtin  -> start our TunnelProv extension as before.
    ///   .auto     -> probe first; use an existing route, otherwise start the builtin one.
    /// Returns whether a usable route exists after the call.
    @discardableResult
    func ensureRoute() async -> Bool {
        lastError = nil
        switch mode {
        case .external:
            let ok = await reachable()
            activeRoute = ok ? "外部隧道（已连通 10.7.0.1）" : "外部隧道（未连通）"
            if !ok {
                lastError = "检测不到 10.7.0.1 回环。请先打开 LocalDevVPN，或在代理工具里加入 10.7.0.1/32 回环路由。"
            }
            return ok

        case .builtin:
            let ok = await ensureStarted()
            activeRoute = ok ? "内置隧道（TunnelProv）" : "内置隧道（启动失败）"
            return ok

        case .auto:
            if await reachable() {
                activeRoute = isConnected ? "内置隧道（已连通）" : "外部隧道（已连通 10.7.0.1）"
                return true
            }
            let ok = await ensureStarted()
            activeRoute = ok ? "内置隧道（TunnelProv）" : "无可用隧道"
            if !ok {
                lastError = "内外隧道都连不上：内置隧道未启动，且检测不到外部 10.7.0.1 回环。"
            }
            return ok
        }
    }

    var statusText: String {
        switch status {
        case .connected: return "回环隧道已连接"
        case .connecting: return "正在启动隧道…"
        case .reasserting: return "隧道重连中…"
        case .disconnecting: return "正在关闭隧道…"
        case .disconnected: return installed ? "隧道未开启" : "尚未配置隧道"
        case .invalid: return installed ? "隧道不可用" : "尚未配置隧道"
        @unknown default: return "未知状态"
        }
    }

    var statusSymbol: String {
        switch status {
        case .connected: return "checkmark.shield.fill"
        case .connecting, .reasserting, .disconnecting: return "arrow.triangle.2.circlepath"
        default: return "shield.slash"
        }
    }

    // MARK: - Profile management

    /// Loads an existing profile or creates one, then publishes current state.
    func refresh() async {
        do {
            let managers = try await Self.loadAll()
            let match = managers.first { manager in
                (manager.protocolConfiguration as? NETunnelProviderProtocol)?.providerBundleIdentifier
                    == Self.providerBundleIdentifier
            }
            manager = match
            installed = match != nil
            status = match?.connection.status ?? .invalid
            lastError = nil
        } catch {
            installed = false
            status = .invalid
            lastError = error.localizedDescription
            log.error("loadAllFromPreferences failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Saves the profile if missing, then enables and starts it. Safe to call repeatedly.
    @discardableResult
    func ensureStarted() async -> Bool {
        if isConnected { return true }
        busy = true
        defer { busy = false }
        do {
            let target = try await installedManager()
            if target.isEnabled == false {
                target.isEnabled = true
                try await Self.save(target)
            }
            // startVPNTunnel() is throwing as of iOS 26.
            try target.connection.startVPNTunnel()
            // Wait briefly for the handshake so the caller can connect right away.
            for _ in 0..<20 {
                if target.connection.status == .connected { break }
                try? await Task.sleep(nanoseconds: 250_000_000)
            }
            status = target.connection.status
            if status != .connected { lastError = "隧道未能在超时内连接" }
            return target.connection.status == .connected
        } catch {
            lastError = error.localizedDescription
            status = manager?.connection.status ?? .invalid
            log.error("ensureStarted failed: \(error.localizedDescription, privacy: .public)")
            return false
        }
    }

    func start() async { _ = await ensureStarted() }

    func stop() {
        manager?.connection.stopVPNTunnel()
    }

    func reinstall() async {
        busy = true
        defer { busy = false }
        do {
            // installedManager(createIfMissing: false) throws .notInstalled when absent
            // and returns a non-optional manager otherwise.
            do {
                let existing = try await installedManager(createIfMissing: false)
                try await Self.remove(existing)
            } catch LoopbackError.notInstalled {
                // Nothing installed to remove — fine.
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

    /// Opens a TCP connection to the device transport port through the tunnel.
    /// A completed handshake means the reflection is live — the device protocol itself
    /// is not spoken here, so no pairing traffic is touched.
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
                case .ready: finish("隧道可用：\(Self.iface):\(Self.devicePort) 握手成功")
                case .failed(let error): finish("连不上：\(error.localizedDescription)")
                case .waiting(let error): finish("等待中：\(error.localizedDescription)")
                default: break
                }
            }
            connection.start(queue: .global(qos: .userInitiated))
            DispatchQueue.global().asyncAfter(deadline: .now() + 6) {
                finish("超时：6 秒内没有响应，隧道可能没起来")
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
        case .notInstalled: return "还没有保存过回环隧道配置"
        }
    }
}
