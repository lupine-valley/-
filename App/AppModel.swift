import UIKit
import CryptoKit
import Combine

enum AppTab: Hashable { case home, installation, profiles, help }

final class AppModel: ObservableObject {
    static let shared = AppModel()
    @Published var selectedTab: AppTab = .home
    @Published private(set) var profilesNavigationID = UUID()
    @Published private(set) var installationNavigationID = UUID()
    @Published private(set) var selectedProfile: CarrierProfile?
    @Published private(set) var selectionNotice: String?
    @Published private(set) var verification: ProfileVerification?
    @Published private(set) var connectionFailure: ConnectionFailure?
    @Published private(set) var downloadProgress: DownloadProgress?
    @Published private(set) var downloadRetryAvailable = false
    @Published private(set) var downloadMessage: String?
    @Published private(set) var downloadCanResume = false
    private let resumeStore = CatalogResumeStore(file: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("catalog-resume.plist"))
    private var downloader: CatalogDownload?
    private var downloadID: UUID?
    private let draftStore = InstallationDraftStore(defaults: .standard)
    private var draft = InstallationDraft()
    @Published private(set) var verifiedReceipt: InstallReceipt?
    let catalog = CatalogStore()
    let pairing = PairingCoordinator()
    let diagnostics = DiagnosticsModel()
    @Published private(set) var hasPairing = PairingStore.exists
    private let worker = DispatchQueue(label: "dev.carrierselector.transport", qos: .userInitiated)
    @Published private(set) var device: DeviceSnapshot?
    @Published private(set) var busy = false
    @Published private(set) var status = "请连接你的 iPhone"
    @Published private(set) var lastError: String?
    @Published private(set) var receipt: InstallReceipt?
    /// 写入后立刻回读到的运营商包版本，用来区分「系统收下了」和「系统当没看见」。
    @Published private(set) var installReport: String?
    @Published private(set) var receiptUnreadable = false
    let events = PassthroughSubject<OperationEvent, Never>()
    private var backgroundTask: UIBackgroundTaskIdentifier = .invalid
    @Published private(set) var selectedLineID: String?
    var selectedLine: SIMLine? { device?.lines.first(where: { $0.id == selectedLineID }) }
    private let receiptURL: URL

    private init() {
        let preferences = UserDefaults.standard
        if preferences.object(forKey: "profiles.operatorAutomatic") == nil {
            preferences.set(preferences.object(forKey: "profiles.russianOperator") == nil, forKey: "profiles.operatorAutomatic")
        }
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        receiptURL = support.appendingPathComponent("pending-install.json")
        if FileManager.default.fileExists(atPath: receiptURL.path) {
            do { receipt = try JSONDecoder().decode(InstallReceipt.self, from: Data(contentsOf: receiptURL)) }
            catch { receiptUnreadable = true; lastError = "读取上一次安装状态失败，已禁止新的写入。" }
        }
        if receipt != nil { status = "等待重启后验证上一次写入" }
        downloadCanResume = resumeStore.load(url: CatalogStore.archiveURL, digest: CatalogStore.digest) != nil
        if downloadCanResume { downloadRetryAvailable = true; downloadMessage = "有未完成的配置包下载。" }
        draft = draftStore.load()
        selectedProfile = draft.profile(in: catalog.profiles)
        if draft.profilePath != nil && selectedProfile == nil {
            selectionNotice = "保存的配置已不在目录中，请重新选择。"
        }
    }
    static func hash(_ text: String) -> String { SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined() }

    /// 安装的 carrier bundle 版本必须高于设备当前版本，iOS 才会真正替换。
    /// "72.0.1" → "73.0"；"73.0" → "74.0"；无法解析时回退到 99.0。
    static func nextCarrierVersion(after current: String) -> String {
        let head = current.split(separator: ".").first.flatMap { Int($0) } ?? 0
        guard head > 0, head < 98 else { return "99.0" }
        return "\(head + 1).0"
    }

    /// 验证没通过时清掉回执，允许重新写入同一个 SIM。
    func discardReceipt() {
        guard !busy else { return }
        try? FileManager.default.removeItem(at: receiptURL)
        receipt = nil
        verifiedReceipt = nil
        verification = nil
        installReport = nil
    }
    private func begin(_ message: String, keepsBackgroundTime: Bool = true) -> Bool {
        guard !busy else { return false }
        busy = true; status = message; lastError = nil; connectionFailure = nil
        downloadRetryAvailable = false
        if keepsBackgroundTime { backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "Carrier operation") }
        return true
    }
    private func finish(_ message: String, error: Error? = nil) {
        busy = false; status = message; lastError = error?.localizedDescription
        connectionFailure = error as? ConnectionFailure
        if backgroundTask != .invalid { UIApplication.shared.endBackgroundTask(backgroundTask); backgroundTask = .invalid }
    }
    func pairingChanged() {
        device = nil; selectedLineID = nil; verifiedReceipt = nil; verification = nil
        hasPairing = PairingStore.exists
        status = hasPairing ? "配对已保存，请打开 LocalDevVPN。" : "创建或导入 Remote Pairing。"
        lastError = nil; connectionFailure = nil
    }
    func startAutomaticPairing() {
        guard !receiptUnreadable, begin("正在 iPhone 上创建配对…", keepsBackgroundTime: false) else { return }
        pairing.start(expectedDeviceHash: receipt?.deviceHash) { [weak self] result in
            guard let self else { return }
            self.hasPairing = PairingStore.exists
            switch result {
            case .success(let snapshot):
                self.adopt(snapshot)
                self.finish("配对已创建，可以连接了。")
            case .failure(let error):
                if error is CancellationError { self.finish("配对已取消，原有配对保持不变。") }
                else { self.finish("创建配对失败，原有配对保持不变。", error: error) }
            }
        }
    }
    private func adopt(_ snapshot: DeviceSnapshot) {
        device = snapshot
        selectionNotice = nil
        if let receipt {
            let lines = snapshot.lines.filter { receipt.matches(device: snapshot, line: $0) }
            selectedLineID = lines.count == 1 ? lines.first?.id : nil
        } else if draft.deviceHash != nil {
            selectedLineID = draft.lineID(on: snapshot)
            if selectedLineID == nil { selectionNotice = "在这台 iPhone 上找不到已保存的 SIM，请重新选择线路。" }
        } else {
            selectedLineID = snapshot.lines.first?.id
            saveDraft()
        }
    }
    func selectLine(_ id: String) {
        guard !busy, let device, let line = device.lines.first(where: { $0.id == id }) else { return }
        selectedLineID = line.id
        selectionNotice = nil
        saveDraft()
    }
    private func saveDraft() {
        draft.profilePath = selectedProfile?.path
        draft.profileIdentifier = selectedProfile?.identifier
        draft.profileVersion = selectedProfile?.version
        if let device, let line = selectedLine { draft.select(line: line, device: device) }
        draftStore.save(draft)
    }
    func connect(restartConfirmed: Bool = false) {
        // Resolve the device route according to the user's tunnel mode before connecting.
        // ensureRoute() honors external-only mode (never displaces an external VPN) and
        // auto mode (reuse an existing route, only start the builtin extension as fallback).
        Task { @MainActor in
            _ = await LoopbackManager.shared.ensureRoute()
            self.connectWithTunnelUp(restartConfirmed: restartConfirmed)
        }
    }

    private func connectWithTunnelUp(restartConfirmed: Bool = false) {
        guard begin("正在通过 LocalDevVPN 连接 iPhone…") else { return }
        verifiedReceipt = nil; verification = nil
        let pending = receipt
        worker.async {
            do {
                let snapshot = try PairingStore.withFile { try DeviceTransport(pairingURL: $0).snapshot() }
                let result = pending.map { ProfileVerification(receipt: $0, device: snapshot, restartConfirmed: restartConfirmed) }
                if result?.confirmed == true { try FileManager.default.removeItem(at: self.receiptURL) }
                DispatchQueue.main.async {
                    self.adopt(snapshot)
                    self.verification = result
                    if result?.confirmed == true {
                        self.receipt = nil
                        self.verifiedReceipt = pending
                        self.selectedProfile = nil
                        self.saveDraft()
                        self.events.send(OperationEvent(title: pending?.targetID ?? "配置", detail: pending?.isRestore == true ? "重置后已恢复原生运营商" : "生效的配置与版本已确认", date: Date(), context: pending.map { OperationContext(receipt: $0, line: result?.active, active: result?.active) }))
                    } else if let result, restartConfirmed {
                        let active = result.active.map { " · 生效 \($0.bundleID) \($0.version)" } ?? ""
                        self.events.send(OperationEvent(title: pending?.targetID ?? "验证", detail: result.title + active, date: Date(), context: pending.map { OperationContext(receipt: $0, line: result.active, active: result.active) }))
                    }
                    self.finish(result?.title ?? "iPhone 已连接 · 数据已读取")
                }
            } catch { DispatchQueue.main.async { self.device = nil; self.finish("连接 iPhone 失败", error: error) } }
        }
    }
    func downloadCatalog() {
        guard begin("正在下载配置包…") else { return }
        let id = UUID()
        downloadID = id; downloadProgress = DownloadProgress(); downloadRetryAvailable = false; downloadMessage = nil
        let catalog = self.catalog
        let resumeStore = self.resumeStore
        let resumeData = resumeStore.load(url: CatalogStore.archiveURL, digest: CatalogStore.digest)
        let download = CatalogDownload(accept: { try catalog.acceptDownload($0) }, progress: { [weak self] progress in
            DispatchQueue.main.async {
                guard let self, self.downloadID == id, self.downloadProgress?.phase != .cancelling else { return }
                self.downloadProgress = progress
                self.status = progress.phase == .validating ? "正在校验下载的配置包…" : "正在下载配置包…"
            }
        }, resumeDataReceived: { data in
            resumeStore.save(data, url: CatalogStore.archiveURL, digest: CatalogStore.digest)
        }, completion: { [weak self] result in
            DispatchQueue.main.async {
                guard let self, self.downloadID == id else { return }
                self.downloadID = nil; self.downloader = nil; self.downloadProgress = nil
                self.downloadCanResume = resumeStore.load(url: CatalogStore.archiveURL, digest: CatalogStore.digest) != nil
                switch result {
                case .success: self.finish("配置包已下载")
                case .failure(let error):
                    self.downloadRetryAvailable = true
                    self.downloadMessage = error is CancellationError ? (self.downloadCanResume ? "下载已暂停。" : "下载已停止，无法续传。") : "配置包未下载。" + error.localizedDescription
                    if error is CancellationError { self.finish(self.downloadCanResume ? "下载已暂停" : "下载已停止") }
                    else { self.finish("配置包下载失败", error: error) }
                }
            }
        })
        downloader = download
        download.start(url: CatalogStore.archiveURL, resumeData: resumeData)
    }
    func restartCatalogDownload() {
        guard !busy else { return }
        resumeStore.clear(); downloadCanResume = false
        downloadCatalog()
    }
    func cancelCatalogDownload() {
        guard downloader?.cancel() == true else { return }
        downloadProgress?.phase = .cancelling
        status = "正在停止下载…"
    }
    func startDiagnostics(mode: DiagnosticMode = .registration) {
        guard hasPairing, begin("正在连接诊断…", keepsBackgroundTime: false) else { return }
        let token = diagnostics.begin(mode: mode)
        let expectedUDID = device?.udid
        worker.async {
            var latest: [String: DiagnosticReading] = [:]
            var stats = DiagnosticStreamStats()
            var lastDelivery = DispatchTime.now().uptimeNanoseconds
            var failure: Error?
            let collector = DiagnosticCollector()
            var deadline: Date?
            var retry = DiagnosticReconnectPolicy()
            var connectedUDID = expectedUDID
            do {
                try PairingStore.withFile { pairing in
                    while !token.isStopped {
                        do {
                            if let deadline, Date() >= deadline { token.stop(); break }
                            let transport = try DeviceTransport(pairingURL: pairing)
                            if token.isStopped { break }
                            let snapshot = try transport.snapshot()
                            if let connectedUDID, snapshot.udid != connectedUDID {
                                failure = CarrierError.message("连接的是另一台 iPhone，请重新读取设备。"); break
                            }
                            connectedUDID = snapshot.udid
                            if token.isStopped { break }
                            DispatchQueue.main.async { self.diagnostics.attached(snapshot, token: token) }
                            let duration = deadline.map { max(0, $0.timeIntervalSinceNow) } ?? 90
                            try transport.diagnose(session: token, collector: collector, duration: duration, ready: {
                                if deadline == nil { deadline = Date().addingTimeInterval(90) }
                                retry.recovered()
                                DispatchQueue.main.async { self.diagnostics.collecting(token: token) }
                            }, receive: { values, received in
                                for value in values where latest[value.id].map({ $0.date <= value.date }) ?? true { latest[value.id] = value }
                                stats = received
                                let now = DispatchTime.now().uptimeNanoseconds
                                if now - lastDelivery > 250_000_000 {
                                    let batch = Array(latest.values), capturedStats = stats
                                    DispatchQueue.main.async { self.diagnostics.update(batch, stats: capturedStats, token: token) }
                                    lastDelivery = now
                                }
                            })
                            break
                        } catch {
                            if token.isStopped { break }
                            guard retry.shouldRetry(at: Date(), deadline: deadline) else { failure = error; break }
                            collector.beginReconnect(); stats = collector.stats
                            DispatchQueue.main.async { self.diagnostics.reconnecting(token: token) }
                            Thread.sleep(forTimeInterval: 1)
                        }
                    }
                }
            } catch { if !token.isStopped { failure = error } }
            let batch = Array(latest.values), capturedStats = stats, capturedError = failure
            DispatchQueue.main.async {
                self.diagnostics.update(batch, stats: capturedStats, token: token)
                self.diagnostics.finish(token: token, error: capturedError)
                self.finish(capturedError == nil ? "诊断已完成" : "诊断不可用", error: capturedError)
            }
        }
    }
    func install(_ profile: CarrierProfile, line: SIMLine) {
        guard let expectedDevice = device, receipt == nil, !receiptUnreadable, begin("正在校验配置包与选定的 SIM…") else { return }
        verifiedReceipt = nil; verification = nil
        let recordURL = receiptURL
        worker.async {
            var pending: InstallReceipt?
            do {
                try PairingStore.withFile { pairing in
                    let connection = try DeviceTransport(pairingURL: pairing)
                    let current = try connection.snapshot()
                    guard self.catalog.supports(current) else { throw CarrierError.message("原始项目的目录中没有这个 iPhone 型号或主板。") }
                    guard current.udid == expectedDevice.udid,
                          let actualLine = current.lines.first(where: { $0.id == line.id }),
                          actualLine.imsi == line.imsi, actualLine.iccid == line.iccid,
                          current.lines.filter({ $0.selector == line.selector }).count == 1,
                          let selector = actualLine.selector else { throw CarrierError.message("设备或 SIM 已变化，请重新读取数据。") }
                    guard profile.compatibility(hardware: current.hardware, product: current.product) != 50 else {
                        throw CarrierError.message("这个配置里没有该 iPhone 主板的设置。")
                    }
                    guard actualLine.bundleID.hasPrefix("com.apple."), !actualLine.version.isEmpty else {
                        throw CarrierError.message("无法确定当前生效的运营商配置，已取消写入。")
                    }
                    guard actualLine.bundleID != profile.identifier || actualLine.version != profile.version else {
                        throw CarrierError.message("这个配置包已在选定的 SIM 上生效。")
                    }
                    if actualLine.bundleID == profile.identifier,
                       profile.version.compare(actualLine.version, options: .numeric) == .orderedAscending {
                        throw CarrierError.message("不允许安装同一配置的更低版本。请先在「安装」页恢复原生配置。")
                    }
                    let files = try self.catalog.files(for: profile)
                    try connection.install(files: files, selector: selector) {
                        let record = InstallReceipt(deviceHash: Self.hash(current.udid), selectorHash: Self.hash(selector),
                                                    targetID: profile.identifier, targetVersion: profile.version,
                                                    previousID: actualLine.bundleID, previousVersion: actualLine.version, date: Date())
                        try FileManager.default.createDirectory(at: recordURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                        try JSONEncoder().encode(record).write(to: recordURL, options: [.atomic, .completeFileProtection])
                        pending = record
                    }
                }
                let sent = pending
                DispatchQueue.main.async {
                    self.receipt = sent
                    self.finish("配置已写入。请重启 iPhone，打开 LocalDevVPN，再点「验证安装」。")
                    self.events.send(OperationEvent(title: profile.name, detail: "已发送 · 等待重启后验证", date: Date(), context: sent.map { OperationContext(receipt: $0, line: line) }))
                }
            } catch {
                let uncertain = pending
                DispatchQueue.main.async {
                    self.receipt = uncertain
                    self.finish(uncertain == nil ? "安装未开始" : "写入结果未确认，已关闭自动重试。请重启 iPhone 后验证配置。", error: error)
                    self.events.send(OperationEvent(title: profile.name, detail: uncertain == nil ? "未发送" : "写入结果未知", date: Date(), context: uncertain.map { OperationContext(receipt: $0, line: line) } ?? OperationContext(device: expectedDevice, line: line, target: profile)))
                }
            }
        }
    }
    /// 内置 CarrierLab 整包安装（AirIPCC 同款：能力层 + 国行显示层），不依赖 catalog 下载。
    func installEmbedded(_ template: EmbeddedCarrierTemplate, line: SIMLine, showSA: Bool) {
        guard let expectedDevice = device, receipt == nil, !receiptUnreadable,
              begin("正在组装 CarrierLab 整包…") else { return }
        verifiedReceipt = nil; verification = nil; installReport = nil
        let recordURL = receiptURL
        worker.async {
            var pending: InstallReceipt?
            var reported: String?
            do {
                try PairingStore.withFile { pairing in
                    let connection = try DeviceTransport(pairingURL: pairing)
                    let current = try connection.snapshot()
                    guard current.udid == expectedDevice.udid,
                          let actualLine = current.lines.first(where: { $0.id == line.id }),
                          actualLine.imsi == line.imsi, actualLine.iccid == line.iccid,
                          let selector = actualLine.selector else {
                        throw CarrierError.message("设备或 SIM 已变化，请重新读取本机信息。")
                    }
                    // 版本必须高于系统当前装载的 bundle，否则 iOS 会静默忽略这次安装。
                    let targetVersion = Self.nextCarrierVersion(after: actualLine.version)
                    // 沿用这张卡现有的 bundle 标识，否则系统会把新包当成另一个包，永不启用。
                    let bundleID = actualLine.bundleID.hasPrefix("com.apple.") ? actualLine.bundleID : template.identifier
                    let files = try EmbeddedCarrierLibrary.compose(template: template, showSA: showSA,
                                                                   version: targetVersion, bundleID: bundleID)
                    try connection.install(files: files, selector: selector) {
                        let record = InstallReceipt(deviceHash: Self.hash(current.udid), selectorHash: Self.hash(selector),
                                                    targetID: bundleID, targetVersion: targetVersion,
                                                    previousID: actualLine.bundleID, previousVersion: actualLine.version,
                                                    date: Date(), operation: "embeddedCarrierLab")
                        try FileManager.default.createDirectory(at: recordURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                        try JSONEncoder().encode(record).write(to: recordURL, options: [.atomic, .completeFileProtection])
                        pending = record
                    }
                    // 写完立刻回读：系统登记了新版本才算真的收下。
                    reported = (try? connection.snapshot())?.lines.first(where: { $0.id == line.id })?.version
                }
                let sent = pending
                let seen = reported
                DispatchQueue.main.async {
                    self.receipt = sent
                    self.installReport = seen
                    if sent != nil, seen == sent?.targetVersion {
                        self.finish("已写入 v\(seen!) 并已登记，重启 iPhone 后 5G 生效。")
                    } else {
                        self.finish("已发送 v\(sent?.targetVersion ?? "—")，系统当前仍报 v\(seen ?? "—")。重启后再验证。")
                    }
                    self.events.send(OperationEvent(title: template.displayName + " · 原生5G",
                                                    detail: "CarrierLab 整包已写入 v\(sent?.targetVersion ?? "—") · 重启生效",
                                                    date: Date(),
                                                    context: sent.map { OperationContext(receipt: $0, line: line) }))
                }
            } catch {
                let uncertain = pending
                DispatchQueue.main.async {
                    self.receipt = uncertain
                    self.finish(uncertain == nil ? "安装未开始" : "结果未确认，请重启后检查", error: error)
                }
            }
        }
    }

    /// 一键强刷：把内置签名配置（SingTel_sg / Vodafone_au / CarrierLab）强行写入选定 SIM。
    /// 与普通安装的区别：
    ///   1. 用配置文件自身的 bundle 标识，而不是沿用本卡标识（目的是换成海外配置）；
    ///   2. force=true 时不比较版本高低、不要求必须在同配置上升级，直接覆盖；
    ///   3. 读到 IMSI/ICCID（selector 非空）时按真实 selector 写；空白灰卡读不到时，
    ///      用配置 bundle 标识构造占位 selector 强行写入——这正是"空白灰卡也能刷"的关键。
    func flash(profile: FlashProfile, lines: [SIMLine], force: Bool = true) {
        guard let expectedDevice = device, !receiptUnreadable, !lines.isEmpty,
              begin("正在准备 \(profile.displayName) 强刷包…") else { return }
        verifiedReceipt = nil; verification = nil; installReport = nil
        // 强刷允许覆盖上一次回执：不清掉就会卡在"请先验证上一次"。
        if receipt != nil { receipt = nil }
        let recordURL = receiptURL
        worker.async {
            var lastReceipt: InstallReceipt?
            var lastReported: String?
            var written = 0
            do {
                let files = try FlashProfileLibrary.files(for: profile)
                try PairingStore.withFile { pairing in
                    let connection = try DeviceTransport(pairingURL: pairing)
                    let current = try connection.snapshot()
                    guard current.udid == expectedDevice.udid else {
                        throw CarrierError.message("设备已变化，请重新读取本机信息。")
                    }
                    for targetLine in lines {
                        guard let actualLine = current.lines.first(where: { $0.id == targetLine.id }) else { continue }
                        // 优先用系统识别出的真实 selector；空白灰卡读不到 IMSI/ICCID 时，
                        // 用配置 bundle 标识拼一个占位 selector 强行写入，绕过精确匹配校验。
                        let selector = actualLine.selector ?? (profile.bundleID + "_ID-_ID-.bundle")
                        let targetVersion = profile.version
                        try connection.install(files: files, selector: selector) {
                            let record = InstallReceipt(deviceHash: Self.hash(current.udid), selectorHash: Self.hash(selector),
                                                        targetID: profile.bundleID, targetVersion: targetVersion,
                                                        previousID: actualLine.bundleID, previousVersion: actualLine.version,
                                                        date: Date(), operation: "forceFlash")
                            try FileManager.default.createDirectory(at: recordURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                            try JSONEncoder().encode(record).write(to: recordURL, options: [.atomic, .completeFileProtection])
                            lastReceipt = record
                        }
                        written += 1
                        lastReported = (try? connection.snapshot())?.lines.first(where: { $0.id == targetLine.id })?.version
                    }
                }
                guard written > 0 else { throw CarrierError.message("目标 SIM 已变化，请重新读取本机信息。") }
                let sent = lastReceipt
                let seen = lastReported
                DispatchQueue.main.async {
                    self.receipt = sent
                    self.installReport = seen
                    if profile.needsRestart {
                        self.finish("\(profile.displayName) 已写入 \(written) 张卡。请重启 iPhone 后再点「验证」，配置才会生效。")
                    } else {
                        self.finish("\(profile.displayName) 已写入 \(written) 张卡，无需重启即生效；iPhone 重启后会回到原生配置。")
                    }
                    self.events.send(OperationEvent(title: profile.displayName + " · 一键强刷",
                                                    detail: "已强制写入 \(written) 张卡 · \(profile.needsRestart ? "重启后验证" : "即刷即用，重启后失效")",
                                                    date: Date(),
                                                    context: sent.map { OperationContext(receipt: $0, line: lines[0]) }))
                }
            } catch {
                DispatchQueue.main.async {
                    self.receipt = lastReceipt
                    self.finish(written == 0 ? "强刷未开始" : "部分写入未完成，请重启后检查", error: error)
                }
            }
        }
    }

    /// 一键清除：清掉本地回执与草稿，让所有卡回到可重新刷入的干净状态。
    /// 真正的"从 iPhone 上移除配置"由恢复原生配置（restoreStock）完成；
    /// 这里先做本地清理，并尽量把系统回读更新到 App。
    func clearFlashedFiles() {
        receipt = nil
        verifiedReceipt = nil
        verification = nil
        installReport = nil
        receiptUnreadable = false
        selectedProfile = nil
        let draft = InstallationDraftStore(defaults: .standard)
        draft.save(InstallationDraft())
        finish("本地刷入记录已清空。若要把 iPhone 上的配置还原为运营商原生，请点「恢复归属运营商文件」。")
    }

    /// 用诊断通道让 iPhone 直接重启，省掉用户手动关机再开机。
    func rebootDevice() {
        guard !busy, begin("正在通知 iPhone 重启…", keepsBackgroundTime: false) else { return }
        worker.async {
            do {
                try PairingStore.withFile { try DeviceTransport(pairingURL: $0).restartDevice() }
                DispatchQueue.main.async { self.finish("重启指令已发出，等 iPhone 开机后再点「我已重启 · 验证安装」") }
            } catch {
                DispatchQueue.main.async { self.finish("重启没有执行，请手动重启 iPhone", error: error) }
            }
        }
    }
    func showProfiles() {
        profilesNavigationID = UUID()
        selectedTab = .profiles
    }
    func showInstallation() {
        installationNavigationID = UUID()
        selectedTab = .installation
    }
    func choose(_ profile: CarrierProfile) {
        selectedProfile = profile
        verifiedReceipt = nil
        saveDraft()
        showInstallation()
    }
    var installationBlocker: String? {
        guard !receiptUnreadable else { return "读取上一次操作失败，已禁止新的安装。" }
        guard receipt == nil else { return "请先重启并验证上一次安装。" }
        guard let device else { return "连接 iPhone 后才能选择 SIM。" }
        guard catalog.supports(device) else { return "目录中没有这个 iPhone 型号的配置包。" }
        guard let line = selectedLine, line.selector != nil else { return "读取 SIM 失败，请重新连接。" }
        guard let profile = selectedProfile else { return "从目录中选择一个配置。" }
        guard profile.compatibility(hardware: device.hardware, product: device.product) != 50 else { return "请换一个配置：这个不适用于该 iPhone 型号。" }
        guard profile.identifier != line.bundleID || profile.version != line.version else { return "这个配置包已在选定的 SIM 上生效。" }
        if profile.identifier == line.bundleID && profile.version.compare(line.version, options: .numeric) == .orderedAscending {
            return "要安装更低版本，请先恢复原生配置。"
        }
        guard catalog.isDownloaded else { return "请先下载配置包 · 约 170 MB。" }
        return nil
    }
    var inferredOperator: RussianOperator? {
        guard selectedLine?.mcc == "250" else { return nil }
        return RussianOperator.inferred(nativeIdentifier: stockProfile?.identifier)
    }
    var stockProfile: CarrierProfile? {
        guard let device, let line = selectedLine else { return nil }
        return catalog.stockProfile(for: line, device: device)
    }
    var canRestoreStock: Bool {
        guard !busy, !receiptUnreadable, catalog.isDownloaded, let device,
              let line = selectedLine, line.selector != nil, stockProfile != nil else { return false }
        guard let receipt else { return true }
        return !receipt.isRestore && receipt.matches(device: device, line: line)
    }
    func restoreStock() {
        guard canRestoreStock, let expectedDevice = device, let expectedLine = selectedLine,
              let expectedProfile = stockProfile, begin("正在准备恢复原生配置…") else { return }
        verifiedReceipt = nil; verification = nil
        let previousReceipt = receipt
        worker.async {
            var pending: InstallReceipt?
            do {
                try PairingStore.withFile { pairing in
                    let connection = try DeviceTransport(pairingURL: pairing)
                    let current = try connection.snapshot()
                    guard current.udid == expectedDevice.udid,
                          let actual = current.lines.first(where: { $0.id == expectedLine.id }),
                          actual.imsi == expectedLine.imsi, actual.iccid == expectedLine.iccid,
                          let selector = actual.selector,
                          current.lines.filter({ $0.selector == selector }).count == 1,
                          self.catalog.supports(current),
                          let native = self.catalog.stockProfile(for: actual, device: current),
                          native.path == expectedProfile.path else {
                        throw CarrierError.message("设备、SIM 或原生运营商已变化，请重新读取数据。")
                    }
                    if let previousReceipt, !previousReceipt.matches(device: current, line: actual) || previousReceipt.isRestore {
                        throw CarrierError.message("请先在对应的 SIM 上完成上一次操作的验证。")
                    }
                    let source = try self.catalog.files(for: native)
                    let files = try StockReset.files(from: source, expectedIdentifier: native.identifier)
                    try connection.install(files: files, selector: selector) {
                        let record = InstallReceipt(deviceHash: Self.hash(current.udid), selectorHash: Self.hash(selector),
                            targetID: native.identifier, targetVersion: "", previousID: actual.bundleID,
                            previousVersion: actual.version, date: Date(), operation: "restoreStock")
                        try FileManager.default.createDirectory(at: self.receiptURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                        try JSONEncoder().encode(record).write(to: self.receiptURL, options: [.atomic, .completeFileProtection])
                        pending = record
                    }
                }
                let sent = pending
                DispatchQueue.main.async {
                    self.receipt = sent
                    self.finish("重置包已写入。请重启 iPhone，打开 LocalDevVPN 后验证配置。")
                    self.events.send(OperationEvent(title: "恢复原生配置", detail: "已写入选定 SIM · 等待重启并验证", date: Date(), context: sent.map { OperationContext(receipt: $0, line: expectedLine) }))
                }
            } catch {
                let uncertain = pending
                DispatchQueue.main.async {
                    self.receipt = uncertain ?? previousReceipt
                    self.finish(uncertain == nil ? "重置未开始" : "重置结果未知，已关闭重试；请重启 iPhone 后验证配置。", error: error)
                    self.events.send(OperationEvent(title: "恢复原生配置", detail: uncertain == nil ? "未发送" : "响应未知 · 需要验证", date: Date(), context: uncertain.map { OperationContext(receipt: $0, line: expectedLine) } ?? OperationContext(device: expectedDevice, line: expectedLine, target: expectedProfile, restore: true)))
                }
            }
        }
    }

}
