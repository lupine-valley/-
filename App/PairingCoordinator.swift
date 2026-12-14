import Foundation
import Combine

/// Published state and Bonjour are confined to the main queue; the blocking FFI
/// and connection verification run on one worker. A run ID rejects stale callbacks.
final class PairingCoordinator: NSObject, ObservableObject, NetServiceDelegate {
    @Published private(set) var running = false
    @Published private(set) var phase = ""
    @Published private(set) var pin: String?
    @Published private(set) var hostName = "CarrierSelector"
    @Published private(set) var backgroundNotice: String?
    private let worker = DispatchQueue(label: "dev.carrierselector.pairing", qos: .userInitiated)
    private var runID: UUID?
    private var session: PairingSession?
    private var service: NetService?
    private var workerStarted = false
    private var stopError: Error?
    private var completion: ((Result<DeviceSnapshot, Error>) -> Void)?

    func start(expectedDeviceHash: String?, completion: @escaping (Result<DeviceSnapshot, Error>) -> Void) {
        dispatchPrecondition(condition: .onQueue(.main))
        guard !running else { return }
        guard PairingSupport.canCreate(onMajorVersion: ProcessInfo.processInfo.operatingSystemVersion.majorVersion) else {
            completion(.failure(CarrierError.message("iOS 27 起可以在设备上创建配对。iOS 26 请导入电脑上生成的 Remote Pairing。")))
            return
        }
        let id = UUID(), session = PairingSession()
        self.runID = id; self.session = session; self.completion = completion
        running = true; phase = "正在准备配对…"; pin = nil; stopError = nil
        backgroundNotice = nil; workerStarted = false
        PairingBackground.shared.begin(expiration: { [weak self] in
            self?.cancel(error: CarrierError.message("iOS 停止了后台配对，请回到应用重新开始。"))
        }, launch: { [weak self] in
            guard let self, self.runID == id else { return }
            self.workerStarted = true
            self.worker.async { [weak self] in
                do {
                    let candidate = try PairingHost.run(session: session, ready: { [weak self] advertisement in
                        DispatchQueue.main.async { [weak self] in self?.advertise(advertisement, id: id) }
                    }, pin: { [weak self] code in
                        DispatchQueue.main.async { [weak self] in
                            guard let self, self.runID == id, (try? session.check()) != nil else { return }
                            self.pin = code
                            self.phase = "在系统配对窗口中输入代码"
                            PairingBackground.shared.progress(2, subtitle: "代码 \(code) · 在「设置」中输入")
                        }
                    })
                    try session.check()
                    try PairingRecord.validate(candidate.data)
                    if let expectedDeviceHash, AppModel.hash(candidate.deviceID) != expectedDeviceHash {
                        throw CarrierError.message("另一台设备上有未完成的安装，它的配对不会被替换。")
                    }
                    DispatchQueue.main.async { [weak self] in
                        guard let self, self.runID == id, (try? session.check()) != nil else { return }
                        self.service?.stop(); self.service = nil
                        self.pin = nil; self.phase = "正在检查与这台 iPhone 的连接…"
                        PairingBackground.shared.progress(3, subtitle: "检查 LocalDevVPN")
                    }
                    let snapshot = try PairingStore.withFile(data: candidate.data) { url in
                        try session.check()
                        return try DeviceTransport(pairingURL: url).snapshot()
                    }
                    guard snapshot.udid == candidate.deviceID else {
                        throw CarrierError.message("配对的设备与 LocalDevVPN 后面的 iPhone 不一致，已保留原配对。")
                    }
                    try session.commit { try PairingStore.save(candidate.data) }
                    DispatchQueue.main.async { [weak self] in self?.finish(.success(snapshot), id: id) }
                } catch {
                    DispatchQueue.main.async { [weak self] in
                        guard let self else { return }
                        self.finish(.failure(self.stopError ?? error), id: id)
                    }
                }
            }
        }, fallback: { [weak self] in
            self?.backgroundNotice = "无法使用长时间后台任务。如果 iOS 在「设置」中停止等待，请回来重新配对。"
        })
        DispatchQueue.main.asyncAfter(deadline: .now() + 180) { [weak self] in
            guard let self, self.runID == id else { return }
            self.cancel(error: CarrierError.message("配对超时，请重新开始获取新代码。"))
        }
    }
    func cancel(error: Error = CancellationError()) {
        dispatchPrecondition(condition: .onQueue(.main))
        guard let id = runID, let session, session.cancel() else { return }
        stopError = error
        phase = "正在停止配对…"; pin = nil
        service?.stop(); service = nil
        PairingBackground.shared.end(success: false)
        if !workerStarted { finish(.failure(error), id: id) }
    }
    private func advertise(_ advertisement: PairingAdvertisement, id: UUID) {
        guard runID == id, let session, (try? session.check()) != nil else { return }
        hostName = advertisement.txt["name"].flatMap { String(data: $0, encoding: .utf8) } ?? "CarrierSelector"
        let service = NetService(domain: "local.", type: "_remotepairing-pairable-host._tcp.", name: advertisement.serviceID, port: advertisement.port)
        service.delegate = self
        guard service.setTXTRecord(NetService.data(fromTXTRecord: advertisement.txt)) else {
            cancel(error: CarrierError.message("配对服务广播失败。")); return
        }
        self.service = service
        phase = "正在广播配对服务…"
        service.publish(options: .noAutoRename)
    }
    func netServiceDidPublish(_ sender: NetService) {
        guard sender === service, running else { return }
        phase = "打开 设置 → 隐私与安全性 → 开发者模式 → \(hostName)"
        PairingBackground.shared.progress(1, subtitle: "在开发者模式中选择 \(hostName)")
    }
    func netService(_ sender: NetService, didNotPublish errorDict: [String: NSNumber]) {
        guard sender === service else { return }
        cancel(error: CarrierError.message("配对服务不可用。请检查 CarrierSelector 的「本地网络」权限和 Wi-Fi 连接。"))
    }
    private func finish(_ result: Result<DeviceSnapshot, Error>, id: UUID) {
        guard runID == id else { return }
        service?.stop(); service = nil
        let success: Bool
        if case .success = result { success = true } else { success = false }
        PairingBackground.shared.end(success: success)
        running = false; pin = nil; runID = nil; session = nil
        phase = success ? "配对已保存并校验" : "配对已停止"
        let callback = completion
        completion = nil
        callback?(result)
    }
}
