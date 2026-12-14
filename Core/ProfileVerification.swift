import Foundation

struct ProfileVerification {
    enum Outcome: Equatable {
        case restartRequired, wrongDevice, simMissing, ambiguousSIM, unreadableProfile
        case differentProfile, differentVersion, verified
    }
    let outcome: Outcome
    let active: SIMLine?
    let checkedAt: Date
    var confirmed: Bool { outcome == .verified }
    var title: String {
        switch outcome {
        case .restartRequired: return "还没重启，先重启 iPhone"
        case .wrongDevice: return "连接的是另一台 iPhone"
        case .simMissing: return "找不到目标 SIM"
        case .ambiguousSIM: return "无法确定是哪张卡"
        case .unreadableProfile: return "读不到当前生效的配置"
        case .differentProfile: return "生效的是另一个配置包"
        case .differentVersion: return "系统重启后仍用旧配置"
        case .verified: return "配置已生效"
        }
    }
    var guidance: String {
        switch outcome {
        case .restartRequired: return "先重启 iPhone，打开 LocalDevVPN，再点「我已重启 · 验证安装」。"
        case .wrongDevice: return "请连回当时写入的那台 iPhone。"
        case .simMissing, .ambiguousSIM: return "确认原来那张 SIM 已启用，再重新读一次本机信息。"
        case .unreadableProfile: return "iOS 没有返回可解析的配置信息，再点一次验证。"
        case .differentProfile: return "写入的包没有生效，系统仍用着原来的。可重试，或用「恢复出厂配置」回退。"
        case .differentVersion: return "写入的版本没有生效：系统仍装载旧包。可按当前版本再写一次（版本会继续递增）；若始终不变，就是这台机器拒收了这次替换。"
        case .verified: return "生效的包与写入的一致。通话和数据还需在系统里另行确认。"
        }
    }
    init(receipt: InstallReceipt, device: DeviceSnapshot, restartConfirmed: Bool, date: Date = Date()) {
        checkedAt = date
        guard InstallReceipt.hash(device.udid) == receipt.deviceHash else { outcome = .wrongDevice; active = nil; return }
        let lines = device.lines.filter { receipt.matches(device: device, line: $0) }
        guard lines.count == 1, let line = lines.first else {
            outcome = lines.isEmpty ? .simMissing : .ambiguousSIM; active = nil; return
        }
        active = line
        guard restartConfirmed else { outcome = .restartRequired; return }
        guard line.bundleID.hasPrefix("com.apple."), line.version != "0",
              line.version.range(of: "^[0-9]+(\\.[0-9]+)*$", options: .regularExpression) != nil else {
            outcome = .unreadableProfile; return
        }
        guard line.bundleID == receipt.targetID else { outcome = .differentProfile; return }
        outcome = receipt.isRestore || line.version == receipt.targetVersion ? .verified : .differentVersion
    }
}
