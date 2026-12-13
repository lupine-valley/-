import Foundation
import os.log

/// Everything that touches carrier bundle files.
///
/// Layering:
///   Hotd0gBridge   -> obtains a sandbox extension for the overlay directory
///   this type      -> backup / build / install / chmod / rollback, all plain FileManager
///
/// The overlay directory is what CommCenter layers on top of the stock bundles in
/// `/System/Library/Carrier Bundles/iPhone`. A bundle placed there under the same name
/// wins over the stock one, which is why this path is the whole mechanism: nothing here
/// talks to the baseband directly, it only stages the configuration the baseband reads.
@MainActor
final class CarrierBundleStore: ObservableObject {

    static let shared = CarrierBundleStore()

    static let overlayRoot = "/private/var/mobile/Library/Carrier Bundles/Overlay"
    static let systemRoot = "/System/Library/Carrier Bundles/iPhone"

    // MARK: - Published state

    @Published private(set) var authorized = false
    @Published private(set) var writable = false
    @Published private(set) var busy = false
    @Published private(set) var statusLine = "尚未授权"
    @Published private(set) var logs: [String] = []
    @Published private(set) var overlayEntries: [String] = []
    @Published private(set) var stockBundles: [String] = []
    @Published private(set) var backups: [BackupRecord] = []
    @Published private(set) var appliedBundles: [String] = []

    private let log = Logger(subsystem: "dev.carrierselector.ios", category: "carrierbundle")
    private let fileManager = FileManager.default

    private init() {}

    // MARK: - Model

    struct BackupRecord: Identifiable, Hashable {
        let id: String
        let createdAt: Date
        let bundleNames: [String]
        var url: URL { CarrierBundleStore.backupRoot.appendingPathComponent(id) }
    }

    enum StoreError: LocalizedError {
        case notAuthorized
        case notWritable(String)
        case missingBundle(String)
        case plistUnreadable(String)
        case io(String)

        var errorDescription: String? {
            switch self {
            case .notAuthorized: return "还没有拿到运营商目录的读写权限"
            case .notWritable(let path): return "写入被拒绝：\(path)"
            case .missingBundle(let name): return "找不到运营商包：\(name)"
            case .plistUnreadable(let name): return "plist 解析失败：\(name)"
            case .io(let message): return "文件操作失败：\(message)"
            }
        }
    }

    nonisolated static var backupRoot: URL {
        let base = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return base.appendingPathComponent("CarrierBundleBackups", isDirectory: true)
    }

    // MARK: - Authorisation

    /// Connects to the daemon and takes a writable scope on the overlay directory.
    /// Tries the ordinary bookmark route first; if the path cannot even be stat'ed,
    /// falls back to the inode route which is the one that works on a clean device.
    func authorize() async {
        busy = true
        defer { busy = false }
        logs.removeAll()
        note("开始授权")

        let connected = Hotd0gBridge.connect()
        note("XPC 通道：\(connected.detail)")
        guard connected.ok else {
            authorized = false
            writable = false
            statusLine = "授权失败：连不上系统服务（\(connected.detail)）。这条通道需要平台权限签名，普通免费证书签不出来。"
            return
        }

        ensureOverlayExists()

        var grant = Hotd0gBridge.grant(path: Self.overlayRoot)
        note("书签授权：\(grant.stage) · 可写 \(grant.writable ? "是" : "否")\(grant.detail.isEmpty ? "" : " · " + grant.detail)")

        if !grant.writable {
            note("改用 inode 授权（书签拿不到就说明父目录不可 stat）")
            grant = Hotd0gBridge.grantByInode(path: Self.overlayRoot)
            note("inode 授权：\(grant.stage) · 可写 \(grant.writable ? "是" : "否")\(grant.detail.isEmpty ? "" : " · " + grant.detail)")
        }

        let status = Hotd0gBridge.status(path: Self.overlayRoot)
        let listable = (status["listable"] as? Bool) ?? false
        let isWritable = (status["writable"] as? Bool) ?? grant.writable
        authorized = listable || isWritable
        writable = isWritable

        if authorized {
            statusLine = isWritable ? "已授权，可读写运营商覆盖目录" : "已授权，但只有读权限"
            refreshOverlay()
        } else {
            statusLine = "授权未成功：目录仍然拒绝访问"
        }
    }

    private func ensureOverlayExists() {
        var isDirectory: ObjCBool = false
        if !fileManager.fileExists(atPath: Self.overlayRoot, isDirectory: &isDirectory) {
            // The directory exists on every shipping iOS build; if it is missing the scope
            // has to come from Library first, then we create it ourselves.
            _ = Hotd0gBridge.grantByInode(path: "/private/var/mobile/Library")
            do {
                try fileManager.createDirectory(atPath: Self.overlayRoot,
                                                withIntermediateDirectories: true)
                note("覆盖目录不存在，已创建")
            } catch {
                note("创建覆盖目录失败：\(error.localizedDescription)")
            }
        }
    }

    // MARK: - Inspecting what is there

    func refresh() {
        refreshOverlay()
        loadStockBundles()
        loadBackups()
    }

    private func refreshOverlay() {
        let entries = (try? fileManager.contentsOfDirectory(atPath: Self.overlayRoot)) ?? []
        overlayEntries = entries.filter { $0.hasSuffix(".bundle") }.sorted()
        appliedBundles = overlayEntries
        note("覆盖目录现有 \(overlayEntries.count) 个运营商包")
    }

    private func loadStockBundles() {
        if stockBundles.isEmpty {
            let entries = (try? fileManager.contentsOfDirectory(atPath: Self.systemRoot)) ?? []
            stockBundles = entries.filter { $0.hasSuffix(".bundle") }.sorted()
        }
        if stockBundles.isEmpty {
            // System bundles can be gated too; ask for a read scope and retry once.
            _ = Hotd0gBridge.grant(path: Self.systemRoot)
            let entries = (try? fileManager.contentsOfDirectory(atPath: Self.systemRoot)) ?? []
            stockBundles = entries.filter { $0.hasSuffix(".bundle") }.sorted()
        }
        note("系统运营商包 \(stockBundles.count) 个")
    }

    private func loadBackups() {
        let root = Self.backupRoot
        guard let names = try? fileManager.contentsOfDirectory(atPath: root.path) else {
            backups = []
            return
        }
        backups = names.compactMap { name in
            let url = root.appendingPathComponent(name)
            let manifest = url.appendingPathComponent("manifest.json")
            var bundleNames: [String] = []
            var createdAt = Date.distantPast
            if let data = try? Data(contentsOf: manifest),
               let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                bundleNames = (object["bundles"] as? [String]) ?? []
                if let stamp = object["createdAt"] as? Double {
                    createdAt = Date(timeIntervalSince1970: stamp)
                }
            }
            return BackupRecord(id: name, createdAt: createdAt, bundleNames: bundleNames)
        }
        .sorted { $0.createdAt > $1.createdAt }
    }

    // MARK: - Backup / restore

    @discardableResult
    func backupOverlay() throws -> BackupRecord {
        guard authorized else { throw StoreError.notAuthorized }
        let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
        let folder = Self.backupRoot.appendingPathComponent(stamp, isDirectory: true)
        try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)

        var copied: [String] = []
        for entry in overlayEntries {
            let source = URL(fileURLWithPath: Self.overlayRoot).appendingPathComponent(entry)
            let destination = folder.appendingPathComponent(entry)
            do {
                try fileManager.copyItem(at: source, to: destination)
                copied.append(entry)
            } catch {
                note("备份 \(entry) 失败：\(error.localizedDescription)")
            }
        }

        let manifest: [String: Any] = [
            "createdAt": Date().timeIntervalSince1970,
            "bundles": copied,
            "overlayRoot": Self.overlayRoot,
        ]
        if let data = try? JSONSerialization.data(withJSONObject: manifest, options: [.prettyPrinted]) {
            try? data.write(to: folder.appendingPathComponent("manifest.json"))
        }
        loadBackups()
        note("已备份 \(copied.count) 个覆盖包到 App 沙盒")
        return BackupRecord(id: stamp, createdAt: Date(), bundleNames: copied)
    }

    func restore(_ backup: BackupRecord) throws {
        guard authorized, writable else { throw StoreError.notWritable(Self.overlayRoot) }
        let overlayURL = URL(fileURLWithPath: Self.overlayRoot)
        for name in backup.bundleNames {
            let target = overlayURL.appendingPathComponent(name)
            let source = backup.url.appendingPathComponent(name)
            if fileManager.fileExists(atPath: target.path) {
                try? fileManager.removeItem(at: target)
            }
            do {
                try fileManager.copyItem(at: source, to: target)
                try applyPermissions(to: target)
                note("已还原 \(name)")
            } catch {
                note("还原 \(name) 失败：\(error.localizedDescription)")
                throw StoreError.io(error.localizedDescription)
            }
        }
        refreshOverlay()
    }

    // MARK: - Building and installing an overlay

    /// Reads the stock `carrier.plist` so the UI can show which keys actually exist
    /// before anything is written. Inventing keys is what breaks a bundle.
    func carrierPlist(for stockBundle: String) -> [String: Any]? {
        let url = URL(fileURLWithPath: Self.systemRoot)
            .appendingPathComponent(stockBundle)
            .appendingPathComponent("carrier.plist")
        if !fileManager.fileExists(atPath: url.path) {
            _ = Hotd0gBridge.grant(path: Self.systemRoot)
        }
        return readPlist(url)
    }

    func carrierSettings(for stockBundle: String) -> [String: Any] {
        (carrierPlist(for: stockBundle)?["CarrierSettings"] as? [String: Any]) ?? [:]
    }

    struct Plan {
        let stockBundle: String
        let keys: [String: Any]
        let alsoWriteTopLevel: Bool
    }

    /// Copies the stock bundle into the overlay, rewrites the 5G related keys and puts it
    /// back with the file modes CommCenter expects (0644 plists, 0600 der/pri).
    func install(_ plan: Plan) throws {
        guard authorized, writable else { throw StoreError.notWritable(Self.overlayRoot) }

        let stockURL = URL(fileURLWithPath: Self.systemRoot).appendingPathComponent(plan.stockBundle)
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: stockURL.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            throw StoreError.missingBundle(plan.stockBundle)
        }

        let staging = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("overlay-\(UUID().uuidString)", isDirectory: true)
        try fileManager.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? fileManager.removeItem(at: staging) }

        let stagedBundle = staging.appendingPathComponent(plan.stockBundle, isDirectory: true)
        try fileManager.copyItem(at: stockURL, to: stagedBundle)

        let carrierPlist = stagedBundle.appendingPathComponent("carrier.plist")
        guard fileManager.fileExists(atPath: carrierPlist.path) else {
            throw StoreError.missingBundle("\(plan.stockBundle)/carrier.plist")
        }
        guard var carrier = readPlist(carrierPlist) else {
            throw StoreError.plistUnreadable("carrier.plist")
        }

        var touched: [String] = []
        if plan.alsoWriteTopLevel {
            for (key, value) in plan.keys {
                carrier[key] = value
                touched.append(key)
            }
        }
        let existingSettings = carrier["CarrierSettings"] as? [String: Any]
        var settings = existingSettings ?? [:]
        for (key, value) in plan.keys {
            settings[key] = value
        }
        if existingSettings != nil || !plan.keys.isEmpty {
            carrier["CarrierSettings"] = settings
        }
        guard writePlist(carrier, to: carrierPlist) else {
            throw StoreError.plistUnreadable("carrier.plist")
        }

        let overlayTarget = URL(fileURLWithPath: Self.overlayRoot)
            .appendingPathComponent(plan.stockBundle, isDirectory: true)
        if fileManager.fileExists(atPath: overlayTarget.path) {
            try? fileManager.removeItem(at: overlayTarget)
        }
        do {
            try fileManager.copyItem(at: stagedBundle, to: overlayTarget)
        } catch {
            throw StoreError.io(error.localizedDescription)
        }
        try applyPermissions(to: overlayTarget)

        note("已写入覆盖包 \(plan.stockBundle)（\(touched.count + plan.keys.count) 个键）")
        refreshOverlay()
    }

    func removeOverlay(named name: String) throws {
        guard authorized, writable else { throw StoreError.notWritable(Self.overlayRoot) }
        let target = URL(fileURLWithPath: Self.overlayRoot).appendingPathComponent(name)
        do {
            try fileManager.removeItem(at: target)
            note("已移除覆盖包 \(name)")
            refreshOverlay()
        } catch {
            throw StoreError.io(error.localizedDescription)
        }
    }

    /// CommCenter refuses to load a bundle whose modes are wrong: bundle 0755,
    /// plists 0644, personalisation files 0600.
    private func applyPermissions(to bundle: URL) throws {
        try? fileManager.setAttributes([.posixPermissions: 0o755], ofItemAtPath: bundle.path)
        let contents = (try? fileManager.contentsOfDirectory(atPath: bundle.path)) ?? []
        for name in contents {
            let path = bundle.appendingPathComponent(name).path
            var isDirectory: ObjCBool = false
            guard fileManager.fileExists(atPath: path, isDirectory: &isDirectory) else { continue }
            if isDirectory.boolValue {
                try? fileManager.setAttributes([.posixPermissions: 0o755], ofItemAtPath: path)
                continue
            }
            let lower = name.lowercased()
            let mode: Int
            if lower.hasSuffix(".der") || lower.hasSuffix(".pri") {
                mode = 0o600
            } else if lower.hasSuffix(".plist") || lower.hasSuffix(".json") {
                mode = 0o644
            } else {
                mode = 0o644
            }
            try? fileManager.setAttributes([.posixPermissions: mode], ofItemAtPath: path)
        }
    }

    // MARK: - Reload

    /// Asks CommCenter to re-read carrier bundles. There is no public API for this and,
    /// without root, no way to terminate the daemon: the notifications below are the only
    /// in-process lever. They are best effort — after a change the honest confirmation is
    /// a reboot followed by reading the active bundle version back.
    @discardableResult
    func requestReload() -> [String] {
        let candidates = [
            "com.apple.commcenter.CarrierBundleChanged",
            "com.apple.commcenter.carrier_bundle_changed",
            "com.apple.commcenter.reload",
            "com.apple.CommCenter.CarrierBundleChanged",
        ]
        guard let handle = dlopen(nil, RTLD_NOW),
              let symbol = dlsym(handle, "notify_post") else {
            return ["找不到通知接口，只能重启设备生效"]
        }
        typealias NotifyPost = @convention(c) (UnsafePointer<CChar>) -> UInt32
        let post = unsafeBitCast(symbol, to: NotifyPost.self)
        var sent: [String] = []
        for name in candidates {
            let status = name.withCString { post($0) }
            if status == 0 { sent.append(name) }
        }
        dlclose(handle)
        note("已发出 \(sent.count) 个重载通知")
        return sent
    }

    // MARK: - Helpers

    private func readPlist(_ url: URL) -> [String: Any]? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        if let object = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] {
            return object
        }
        return nil
    }

    private func writePlist(_ object: [String: Any], to url: URL) -> Bool {
        guard let data = try? PropertyListSerialization.data(fromPropertyList: object, format: .xml, options: 0) else {
            return false
        }
        do {
            try data.write(to: url, options: .atomic)
            return true
        } catch {
            return false
        }
    }

    private func note(_ line: String) {
        logs.append(line)
        log.info("\(line, privacy: .public)")
    }
}
