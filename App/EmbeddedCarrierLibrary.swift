import Foundation
import ZIPFoundation

/// 内置 CarrierLab 素材 + 国行模板 → 组装成可整包安装的 carrier bundle。
///
/// 这套流程照搬 AirIPCC：
///   1. CarrierLab.ipcc 提供能力层（overrides_V64 里的 5G SA / VoNR / IMS 全开）
///   2. 46011/46000/46001/46015.plist 提供国行原生配置（APN、IMS、运营商权益）
///   3. 两者合成一份 carrier.plist，CarrierName 改写回原生运营商名
///   4. 连同 signatures / der.pri 一起交给 InstallationProxy（PackageType=CarrierBundle）
struct EmbeddedCarrierTemplate: Identifiable, Hashable {
    let plmn: String
    let identifier: String
    let displayName: String
    let short: String
    let note: String
    var id: String { plmn }
}

extension EmbeddedCarrierTemplate {
    static let all: [EmbeddedCarrierTemplate] = [
        .init(plmn: "46011", identifier: "com.apple.ChinaTelecom_USIM_cn", displayName: "中国电信", short: "电", note: "USIM 主用 · CTNET"),
        .init(plmn: "46000", identifier: "com.apple.CMCC_cn", displayName: "中国移动", short: "移", note: "含 46002/07/08"),
        .init(plmn: "46001", identifier: "com.apple.Unicom_cn", displayName: "中国联通", short: "联", note: "含 46006/09"),
        .init(plmn: "46015", identifier: "com.apple.CBN_cn", displayName: "中国广电", short: "广", note: "192 号段"),
    ]

    static func matching(plmn: String) -> EmbeddedCarrierTemplate? {
        all.first { $0.plmn == plmn }
    }
}

enum EmbeddedCarrierError: LocalizedError {
    case missingResource(String)
    case unreadable(String)

    var errorDescription: String? {
        switch self {
        case .missingResource(let name): return "App 内缺少素材：\(name)"
        case .unreadable(let name): return "素材解析失败：\(name)"
        }
    }
}

enum EmbeddedCarrierLibrary {
    static let folder = "EmbeddedCarrier"
    private static let bundlePrefix = "Payload/CarrierLab.bundle/"

    static var isBundled: Bool { ipccURL != nil && templateURL(plmn: "46011") != nil }

    static var ipccURL: URL? {
        Bundle.main.url(forResource: "CarrierLab", withExtension: "ipcc", subdirectory: folder)
            ?? Bundle.main.url(forResource: "CarrierLab", withExtension: "ipcc")
    }

    static func templateURL(plmn: String) -> URL? {
        Bundle.main.url(forResource: plmn, withExtension: "plist", subdirectory: folder)
            ?? Bundle.main.url(forResource: plmn, withExtension: "plist")
    }

    /// 合成安装文件列表：相对路径 → 数据。目录名由调用方的 selector 决定。
    static func compose(template: EmbeddedCarrierTemplate,
                        showSA: Bool,
                        version: String = "73.0",
                        bundleID: String? = nil) throws -> [(String, Data)] {
        guard let url = ipccURL else { throw EmbeddedCarrierError.missingResource("CarrierLab.ipcc") }
        guard let templatePlist = templateURL(plmn: template.plmn) else {
            throw EmbeddedCarrierError.missingResource("\(template.plmn).plist")
        }

        var files: [String: Data] = [:]
        do {
            let archive = try Archive(url: url, accessMode: .read)
            for entry in archive where entry.type == .file {
                guard entry.path.hasPrefix(bundlePrefix) else { continue }
                let relative = String(entry.path.dropFirst(bundlePrefix.count))
                guard !relative.isEmpty, !relative.contains("..") else { continue }
                var data = Data()
                _ = try archive.extract(entry, consumer: { data.append($0) })
                files[relative] = data
            }
        } catch {
            throw EmbeddedCarrierError.unreadable("CarrierLab.ipcc")
        }

        guard let carrier = plistDict(files["carrier.plist"]) else {
            throw EmbeddedCarrierError.unreadable("CarrierLab/carrier.plist")
        }
        guard let native = plistDict(try? Data(contentsOf: templatePlist)) else {
            throw EmbeddedCarrierError.unreadable("\(template.plmn).plist")
        }

        // 以国行原生配置为底：APN / IMS / 运营商权益 / 紧急呼叫号码全部保留
        var merged = native

        // 把 CarrierLab 独有的能力键补进来（国行模板里没有的那些）
        let capabilityKeys = [
            "SupportsImsCapability", "SupportsIMSSignalingIndication", "ASCIIFileNameRequired",
            "NetworkEncryptionCiphers", "AllowEDGEEditing", "AllowEditingTestModeUI",
            "CellularPlanProvisioningSettings", "CheckSMSonSIM", "DTMFToneLength",
            "HangUpCallsWhenPlacingEmergencyCall", "RedialOnRRCConnectionFailure",
            "RedialOnRadioResourceRelease2G", "RemoteCardProvisioningSettings",
            "ShowCallBarring", "ShowDialAssist", "ShowVolteWarningUnsupportedCarrier",
            "SupportsNITZ", "SupportsSupplementaryServicesOverIMS",
            "SuppressSimToolkitBIPNotifications", "SyncSIMPhonebook",
            "VoiceTextMedia", "VisualVoicemailServiceName",
        ]
        for key in capabilityKeys {
            if let value = carrier[key] { merged[key] = value }
        }
        // IMS 媒体能力（CarrierLab 的 IMSConfig.Media 是 5G 语音关键）
        if let labIMS = carrier["IMSConfig"] as? [String: Any],
           var nativeIMS = merged["IMSConfig"] as? [String: Any] {
            if let media = labIMS["Media"] { nativeIMS["Media"] = media }
            if let conference = labIMS["ConferenceCalling"], nativeIMS["ConferenceCalling"] == nil {
                nativeIMS["ConferenceCalling"] = conference
            }
            merged["IMSConfig"] = nativeIMS
        }

        // overrides_V64：5G SA / VoNR 开关与 NR 能力
        if let overrides = plistDict(files["overrides_V64.plist"]) {
            let skip: Set<String> = ["apns", "AttachAPN", "IMSConfig", "CarrierName"]
            for (key, value) in overrides where !skip.contains(key) {
                merged[key] = value
            }
        }

        // 显示层：关于本机仍是原生运营商
        merged["CarrierName"] = template.displayName
        merged["SupportedSIMs"] = [template.plmn]
        merged["Enable5GAutoByDefault"] = true
        merged["Show5GSwitch"] = true
        merged["Enable5GStandaloneByDefault"] = showSA
        merged["Show5GStandaloneSwitch"] = showSA
        merged["SupportsVoNR"] = showSA
        merged["EnableVoNRByDefault"] = showSA
        merged["ShowVoNRSwitch"] = showSA

        guard let carrierData = plistData(merged) else {
            throw EmbeddedCarrierError.unreadable("合并后的 carrier.plist")
        }
        files["carrier.plist"] = carrierData

        var info = plistDict(files["Info.plist"]) ?? [:]
        // 必须沿用这张 SIM 当前绑定的 bundle 标识，否则系统会把它当成另一个包，
        // 装进去也不会被这张卡使用（表现为「提示已写入，重启后毫无变化」）。
        info["CFBundleIdentifier"] = bundleID ?? template.identifier
        info["CFBundleName"] = template.displayName
        info["CFBundleVersion"] = version
        info["CFBundleShortVersionString"] = version + ".0"
        if let data = plistData(info) { files["Info.plist"] = data }

        var result = files.map { ($0.key, $0.value) }
        if !result.contains(where: { $0.0 == "signatures/common.plist" }) {
            throw EmbeddedCarrierError.unreadable("CarrierLab/signatures")
        }
        result.sort { $0.0 < $1.0 }
        return result
    }

    // MARK: - plist helpers

    private static func plistDict(_ data: Data?) -> [String: Any]? {
        guard let data else { return nil }
        return (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any]
    }

    private static func plistData(_ object: [String: Any]) -> Data? {
        try? PropertyListSerialization.data(fromPropertyList: object, format: .xml, options: 0)
    }
}
