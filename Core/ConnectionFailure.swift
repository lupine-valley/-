import Foundation

/// Numeric categories come from the pinned idevice FFI. Raw error messages can contain SIM paths.
struct ConnectionFailure: LocalizedError {
    enum Reason: Equatable { case missingPairing, locked, invalidPairing, keychain, developerMode, transport, timeout, secureConnection, service }
    let reason: Reason
    var operation: String? = nil
    var code: Int32? = nil
    var subcode: Int32? = nil
    var title: String {
        switch reason {
        case .missingPairing: return "需要连接密钥"
        case .locked: return "解锁 iPhone"
        case .invalidPairing: return "无法使用配对"
        case .keychain: return "连接密钥不可用"
        case .developerMode: return "需要开发者模式"
        case .transport: return "无法连接 iPhone"
        case .timeout: return "iPhone 未及时响应"
        case .secureConnection: return "未建立加密连接"
        case .service: return "操作未完成"
        }
    }
    var errorDescription: String? {
        switch reason {
        case .missingPairing: return "打开连接设置，创建或导入这台 iPhone 的 Remote Pairing。"
        case .locked: return "解锁设备后重新连接。"
        case .invalidPairing: return "打开连接设置重新创建密钥，或导入这台 iPhone 的 Remote Pairing。"
        case .keychain: return "解锁 iPhone 后重试；如果仍然报错，请打开连接设置。"
        case .developerMode: return "在 设置 → 隐私与安全性 中开启开发者模式，然后重新连接。"
        case .transport, .timeout: return "检查 Wi-Fi、LocalDevVPN 以及应用的本地网络权限，然后重新连接。"
        case .secureConnection: return "打开 LocalDevVPN 后重新连接；如果仍然报错，请在连接设置中检查配对。"
        case .service: return "重新读取 iPhone 数据。如果配置已写入，请先重启并验证结果。"
        }
    }
    var needsPairing: Bool { reason == .missingPairing || reason == .invalidPairing || reason == .keychain }
    var technical: String? {
        guard let code else { return nil }
        return "\(operation ?? "连接") · \(code)/\(subcode ?? 0)"
    }
    static func ffi(operation: String, code: Int32, subcode: Int32) -> Self {
        let reason: Reason
        switch code {
        case 23, 32: reason = .locked
        case 18: reason = .invalidPairing
        case 103 where [3, 5, 6].contains(subcode): reason = .invalidPairing
        case 24: reason = .developerMode
        case 109: reason = .timeout
        case 1, 19: reason = .transport
        case 2, 3, 4: reason = .secureConnection
        default: reason = .service
        }
        return Self(reason: reason, operation: operation, code: code, subcode: subcode)
    }
}
