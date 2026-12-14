import Foundation
import ZIPFoundation

/// 内置的一键强刷配置：SingTel_sg / Vodafone_au / CarrierLab 的 72.0 与 73.0。
/// 每个都是完整的、已签名的 carrier bundle（carrier.plist + signatures + der.pri），
/// 从 catalog 的 ios2721-d73(73.0) / full-d73(72.0) 变体提取，按 D73 分组适配 iOS 27.x。
/// 打包进 App，离线可用，不依赖 170 MB catalog 下载。
struct FlashProfile: Identifiable, Hashable {
    let family: String        // SingTel_sg / Vodafone_au / CarrierLab
    let version: String       // 72.0 / 73.0
    let displayName: String   // 界面显示名
    let bundleID: String
    let resource: String      // ipcc 文件名（不含扩展名）
    var id: String { family + "@" + version }

    /// 是否需要在写入后重启才生效。SingTel_sg / Vodafone_au 属于"配置文件"，
    /// 需要重启让 CommCenter 重新装载；CarrierLab 是能力内核，写入即生效（重启后由原生覆盖）。
    var needsRestart: Bool { family != "CarrierLab" }
}

enum FlashProfileLibrary {
    static let folder = "EmbeddedCarrier/FlashProfiles"

    static let all: [FlashProfile] = [
        .init(family: "SingTel_sg", version: "73.0", displayName: "SingTel_sg 73.0",
              bundleID: "com.apple.SingTel_sg", resource: "SingTel_sg_73.0"),
        .init(family: "SingTel_sg", version: "72.0", displayName: "SingTel_sg 72.0",
              bundleID: "com.apple.SingTel_sg", resource: "SingTel_sg_72.0"),
        .init(family: "Vodafone_au", version: "73.0", displayName: "Vodafone_au 73.0",
              bundleID: "com.apple.Vodafone_au", resource: "Vodafone_au_73.0"),
        .init(family: "Vodafone_au", version: "72.0", displayName: "Vodafone_au 72.0",
              bundleID: "com.apple.Vodafone_au", resource: "Vodafone_au_72.0"),
        .init(family: "CarrierLab", version: "73.0", displayName: "CarrierLab 73.0",
              bundleID: "com.apple.CarrierLab", resource: "CarrierLab_73.0"),
        .init(family: "CarrierLab", version: "72.0", displayName: "CarrierLab 72.0",
              bundleID: "com.apple.CarrierLab", resource: "CarrierLab_72.0"),
    ]

    static func profiles(family: String) -> [FlashProfile] {
        all.filter { $0.family == family }
    }

    static func profile(family: String, version: String) -> FlashProfile? {
        all.first { $0.family == family && $0.version == version }
    }

    /// 从内置 ipcc 读出相对文件列表（相对于 bundle 根），交给 DeviceTransport.install。
    static func files(for profile: FlashProfile) throws -> [(String, Data)] {
        guard let url = Bundle.main.url(forResource: profile.resource, withExtension: "ipcc", subdirectory: folder)
                ?? Bundle.main.url(forResource: profile.resource, withExtension: "ipcc") else {
            throw CarrierError.message("App 内缺少内置配置：\(profile.displayName)")
        }
        let archive = try Archive(url: url, accessMode: .read)
        var result: [(String, Data)] = []
        for entry in archive where entry.type == .file {
            let prefix = "Payload/"
            guard entry.path.hasPrefix(prefix) else { continue }
            let relative = String(entry.path.dropFirst(prefix.count))
            guard !relative.isEmpty, !relative.contains("..") else { continue }
            var data = Data()
            _ = try archive.extract(entry, consumer: { data.append($0) })
            result.append((relative, data))
        }
        // 校验关键文件齐全，防止半包写入
        let names = Set(result.map { $0.0 })
        guard names.contains("carrier.plist"), names.contains("Info.plist"),
              names.contains("signatures/common.plist") else {
            throw CarrierError.message("内置配置不完整：\(profile.displayName)")
        }
        return result
    }
}
