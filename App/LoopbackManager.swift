import Foundation
import Network
import os.log

/// Which route supplies the 10.7.0.1 device tunnel.
///
/// This build is external-only: the in-app TunnelProv packet-tunnel extension was removed.
/// It required the packet-tunnel-provider entitlement (not available with a free Apple ID),
/// and once started it occupied the single VPN slot on iOS and broke external loopback
/// tools such as LocalDevVPN / Shadowrocket / Surge. The route is now provided exclusively
/// by an external VPN that maps 10.7.0.1/32 to this App.
enum TunnelMode: String, CaseIterable, Identifiable {
    case external = "external"

    var id: String { rawValue }
    var title: String { "外部回环" }
    var detail: String {
        "使用你已连好的 LocalDevVPN / 代理工具提供的 10.7.0.1 回环；本 App 不启动任何内置 VPN。"
    }
}

/// Owns the loopback route check. Every connection path calls `ensureRoute()` so the
/// external-only policy is applied consistently (install screen, home cards, diagnostics).
/// This class never installs, saves, starts or stops a VPN configuration.
@MainActor
final class LoopbackManager: ObservableObject {

    static let shared = LoopbackManager()

    static let iface = "10.7.0.1"
    static let peer = "10.7.0.2"
    static let prefix = 32
    static let devicePort: UInt16 = 49152
    /// Kept only for legacy UI labels; this build never installs that extension.
    static let providerBundleIdentifier = "dev.carrierselector.ios.TunnelProv"

    @Published var mode: TunnelMode = .external
    @Published private(set) var activeRoute: String = "未检测"
    @Published private(set) var routeUp = false
    @Published private(set) var busy = false
    @Published private(set) var lastError: String?
    @Published private(set) var probeResult: String?
    @Published private(set) var probing = false

    private let log = Logger(subsystem: "dev.carrierselector.ios", category: "loopback")

    var isConnected: Bool { routeUp }
    var isTransitioning: Bool { probing }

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

    /// Single entry point for every connection attempt. External-only: just probe the
    /// route; never start/displace a VPN configuration.
    @discardableResult
    func ensureRoute() async -> Bool {
        lastError = nil
        let ok = await reachable()
        routeUp = ok
        activeRoute = ok ? "外部回环（已连通 10.7.0.1）" : "外部回环（未连通）"
        if !ok {
            lastError = "检测不到 10.7.0.1 回环。请先打开 LocalDevVPN，或在代理工具里加入 10.7.0.1/32 回环路由。"
            log.error("external loopback not reachable")
        }
        return ok
    }

    // MARK: - UI state

    var statusText: String {
        routeUp ? "外部回环已连通" : "未检测到外部回环"
    }

    var statusSymbol: String {
        routeUp ? "checkmark.shield.fill" : "shield.slash"
    }

    // MARK: - Lifecycle (compatible shims; no VPN config is touched)

    func refresh() async { _ = await ensureRoute() }
    func start() async { _ = await ensureRoute() }
    func stop() { routeUp = false; activeRoute = "未检测" }

    /// Legacy call sites: builtin tunnel removed, so this just re-checks the external route.
    @discardableResult
    func ensureStarted() async -> Bool { await ensureRoute() }
    func reinstall() async { await ensureRoute() }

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
                case .ready: finish("外部回环可用：\(Self.iface):\(Self.devicePort) 握手成功")
                case .failed(let error): finish("连不上：\(error.localizedDescription)")
                case .waiting(let error): finish("等待中：\(error.localizedDescription)")
                default: break
                }
            }
            connection.start(queue: .global(qos: .userInitiated))
            DispatchQueue.global().asyncAfter(deadline: .now() + 6) {
                finish("超时：6 秒内没有响应，请确认 LocalDevVPN 已开启")
            }
        }
        probeResult = result
    }
}
