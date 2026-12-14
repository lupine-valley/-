import SwiftUI

// MARK: - 四网 5G 运营商数据（静态元数据，profile 从 catalog 实时匹配）
struct Operator5G: Identifiable {
    let identifier: String
    let name: String
    let short: String
    let plmn: String
    let note: String
    let caps: [String]
    let tint: Color

    var id: String { identifier }
}

extension Operator5G {
    static let all: [Operator5G] = [
        Operator5G(identifier: "com.apple.ChinaTelecom_USIM_cn", name: "中国电信", short: "电", plmn: "46011",
                   note: "USIM 主用 · 5G SA / VoNR", caps: ["5G SA", "VoNR", "VoWiFi"], tint: Color(red: 0.04, green: 0.36, blue: 0.67)),
        Operator5G(identifier: "com.apple.CMCC_cn", name: "中国移动", short: "移", plmn: "46000",
                   note: "含 46002 / 46007 / 46008", caps: ["5G SA", "VoNR", "VoWiFi"], tint: Color(red: 0.04, green: 0.62, blue: 0.29)),
        Operator5G(identifier: "com.apple.Unicom_cn", name: "中国联通", short: "联", plmn: "46001",
                   note: "含 46006 / 46009", caps: ["5G SA", "VoNR", "VoWiFi"], tint: Color(red: 0.89, green: 0.14, blue: 0.10)),
        Operator5G(identifier: "com.apple.CBN_cn", name: "中国广电", short: "广", plmn: "46015",
                   note: "192 号段", caps: ["5G SA", "VoNR"], tint: Color(red: 0.88, green: 0.48, blue: 0.07))
    ]
}

// MARK: - 首页：任务卡驱动的一键入口
struct HomeScreen: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var loopback = LoopbackManager.shared
    @ViewState<Int> private var writeScope = 2   // 0=仅卡1 1=仅卡2 2=双卡
    @ViewState<Bool> private var showForceFlash = false

    var body: some View {
        NavigationStack {
            List {
                tunnelSection
                simSection
                scopeSection
                operatorsSection
                esimSection
                toolsSection
            }
            .carrierScreen()
            .navigationTitle("18PM5G")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $showForceFlash) { ForceFlashView().environmentObject(model) }
            .task { await loopback.refresh() }
        }
    }

    // 网络通道卡
    private var tunnelSection: some View {
        Section {
            HStack(spacing: 12) {
                Image(systemName: loopback.statusSymbol).font(.title2)
                    .foregroundStyle(loopback.isConnected ? Color.green : Color.secondary)
                    .frame(width: 34)
                VStack(alignment: .leading, spacing: 3) {
                    Text("网络通道 · 回环").font(.headline)
                    Text("\(loopback.statusText) · 目标 \(LoopbackManager.iface):\(LoopbackManager.devicePort)")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if loopback.isConnected {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                }
            }
            Picker("回环模式", selection: $loopback.mode) {
                ForEach(TunnelMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            HStack {
                Button { Task { await loopback.start() } } label: {
                    Label("一键连接", systemImage: "bolt.fill")
                }.buttonStyle(CarrierActionStyle()).disabled(loopback.isTransitioning || loopback.isConnected)
                Button { loopback.stop() } label: { Label("断开", systemImage: "xmark") }
                    .buttonStyle(CarrierActionStyle(prominent: false)).disabled(!loopback.isConnected)
            }
            NavigationLink { LoopbackScreen() } label: {
                Label("回环诊断与连通性检测", systemImage: "network")
            }.font(.subheadline)
        } header: {
            Text("① 网络通道")
        }
    }

    // 卡槽识别卡
    private var simSection: some View {
        Section {
            if let device = model.device {
                ForEach(device.lines) { line in
                    HStack {
                        Image(systemName: "simcard.fill").foregroundStyle(.blue)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(line.name.isEmpty ? "SIM 卡槽" : line.name).font(.subheadline.weight(.semibold))
                            Text(line.maskedIdentity + " · " + (line.selector == nil ? "⚠ 未识别" : "已识别 \(line.mcc)\(line.mnc)"))
                                .font(.caption).foregroundStyle(line.selector == nil ? Color.orange : Color.secondary)
                        }
                        Spacer()
                        if model.selectedLineID == line.id {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                        }
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { model.selectLine(line.id) }
                }
            } else {
                HStack {
                    Image(systemName: "simcard").foregroundStyle(.secondary)
                    Text("尚未读取 SIM · 请先在「安装」页配对并连接 iPhone").font(.subheadline).foregroundStyle(.secondary)
                }
                Button("连接 iPhone") { model.connect() }.buttonStyle(CarrierActionStyle())
            }
        } header: {
            Text("② 卡槽识别")
        }
    }

    // 写入范围
    private var scopeSection: some View {
        Section {
            Picker("写入范围", selection: $writeScope) {
                Text("仅卡 1").tag(0)
                Text("仅卡 2").tag(1)
                Text("双卡同时").tag(2)
            }.pickerStyle(.segmented)
            Text("双卡写入时逐张进行：完成后重启并验证，再写入另一张。")
                .font(.caption).foregroundStyle(.secondary)
        } header: {
            Text("③ 写入范围")
        }
    }

    // 四网 5G 卡
    private var operatorsSection: some View {
        Section {
            ForEach(Operator5G.all) { op in
                NavigationLink { FlashWizardView(op: op, writeScope: writeScope).environmentObject(model) } label: {
                    operatorRow(op)
                }
            }
        } header: {
            Text("④ 原生 5G · 国内四网")
        } footer: {
            Text("刷入 CarrierLab 能力内核（5G SA / VoNR / IMS 全开）+ 国行原生文件覆盖显示层：5G 上网走 CarrierLab，「关于本机」仍显示原生运营商。官方链路整包安装，重启生效。")
        }
    }

    private func operatorRow(_ op: Operator5G) -> some View {
        HStack(spacing: 12) {
            Text(op.short).font(.title3.bold()).foregroundStyle(.white)
                .frame(width: 42, height: 42)
                .background(op.tint, in: RoundedRectangle(cornerRadius: 12))
            VStack(alignment: .leading, spacing: 4) {
                Text("\(op.name) · 原生5G").font(.subheadline.weight(.semibold))
                Text("PLMN \(op.plmn) · \(op.note)").font(.caption).foregroundStyle(.secondary)
                HStack(spacing: 5) {
                    ForEach(op.caps, id: \.self) { cap in
                        Text(cap).font(.system(size: 9, weight: .bold))
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Color.accentColor.opacity(0.12), in: Capsule())
                            .foregroundStyle(Color.accentColor)
                    }
                }
            }
        }
        .padding(.vertical, 4)
    }

    // eSIM 预留
    private var esimSection: some View {
        Section {
            HStack {
                Image(systemName: "esimsignal").font(.title3).foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 3) {
                    Text("eSIM 原生 5G").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                    Text("即将支持 · 海外 eSIM 双卡方案预留").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Text("维护中").font(.caption2.weight(.bold)).foregroundStyle(.secondary)
            }
        } header: {
            Text("⑤ eSIM")
        }
    }

    // 工具入口
    private var toolsSection: some View {
        Section {
            Button { showForceFlash = true } label: {
                Label("强刷模式（高级）", systemImage: "bolt.horizontal.circle")
            }
            NavigationLink { DiagnosticsScreen(diagnostics: model.diagnostics) } label: {
                Label("三层诊断", systemImage: "stethoscope")
            }
        } header: {
            Text("工具")
        }
    }
}

// MARK: - 一键刷入 4 步向导
struct FlashWizardView: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var loopback = LoopbackManager.shared
    let op: Operator5G
    let writeScope: Int

    @ViewState<Int> private var step = 0
    @ViewState<String> private var lineID = ""
    @ViewState<Bool> private var confirmFlash = false
    @ViewState<Bool> private var rebootConfirm = false

    private let steps = ["网络通道", "写入卡槽", "刷入配置", "重启验证"]

    private var template: EmbeddedCarrierTemplate? {
        EmbeddedCarrierTemplate.all.first(where: { $0.identifier == op.identifier })
    }

    private var targetLines: [SIMLine] {
        guard let lines = model.device?.lines, !lines.isEmpty else { return [] }
        switch writeScope {
        case 0: return Array(lines.prefix(1))
        case 1: return lines.count > 1 ? Array(lines.suffix(1)) : []
        default: return lines
        }
    }

    var body: some View {
        List {
            stepsSection
            switch step {
            case 0: channelStep
            case 1: simStep
            case 2: flashStep
            default: verifyStep
            }
        }
        .carrierScreen()
        .navigationTitle("\(op.name) 5G · 一键刷入")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { if lineID.isEmpty { lineID = model.selectedLineID ?? targetLines.first?.id ?? "" } }
        .confirmationDialog("确认刷入 \(op.name) 5G 整包？", isPresented: $confirmFlash, titleVisibility: .visible) {
            Button("刷入", role: .destructive) { flash() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("将用官方 InstallationProxy 整包安装到选定 SIM。发送后需重启 iPhone 才会生效。")
        }
        .confirmationDialog("确认重启这台 iPhone？", isPresented: $rebootConfirm, titleVisibility: .visible) {
            Button("重启", role: .destructive) { model.rebootDevice() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("回环会断开，重启后重新打开 LocalDevVPN，再回来验证。")
        }
    }

    private var stepsSection: some View {
        Section {
            HStack(spacing: 0) {
                ForEach(0..<steps.count, id: \.self) { i in
                    VStack(spacing: 5) {
                        ZStack {
                            Circle().fill(i < step ? Color.green : (i == step ? Color.accentColor : Color.gray.opacity(0.25)))
                                .frame(width: 24, height: 24)
                            Text(i < step ? "✓" : "\(i + 1)").font(.caption2.bold()).foregroundStyle(.white)
                        }
                        Text(steps[i]).font(.system(size: 9)).foregroundStyle(i == step ? Color.primary : Color.secondary)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
    }

    private var channelStep: some View {
        Section {
            Label("\(loopback.statusText)", systemImage: loopback.statusSymbol)
                .foregroundStyle(loopback.isConnected ? Color.green : Color.orange)
            ValueRow(title: "通道地址", value: "\(LoopbackManager.iface):\(LoopbackManager.devicePort)")
            ValueRow(title: "回退方案", value: "外置 LocalDevVPN")
            ValueRow(title: "配对状态", value: model.hasPairing ? "Keychain 已保存" : "未配对")
            Button { Task { await loopback.start() } } label: { Label("一键连接回环", systemImage: "bolt.fill") }
                .buttonStyle(CarrierActionStyle()).disabled(loopback.isConnected || loopback.isTransitioning)
            Button("下一步") { step = 1 }
                .buttonStyle(CarrierActionStyle()).disabled(!loopback.isConnected)
        } header: {
            Text("① 确认网络通道")
        } footer: {
            Text("无需手动装 VPN、无需每次配对、无需关闭锁屏密码。")
        }
    }

    private var simStep: some View {
        Section {
            Picker("目标 SIM", selection: $lineID) {
                ForEach(targetLines) { line in
                    Text(line.name.isEmpty ? line.maskedIdentity : "\(line.name) · \(line.maskedIdentity)").tag(line.id)
                }
            }
            ValueRow(title: "目标 PLMN", value: op.plmn)
            Button("下一步") { step = 2 }
                .buttonStyle(CarrierActionStyle())
                .disabled(lineID.isEmpty || template == nil || !loopback.isConnected)
        } header: {
            Text("② 选择写入卡槽")
        } footer: {
            Text(template == nil ? "当前包缺少该运营商内置素材，请进「安装配置」选择其他网络。" : "目标包：内置 CarrierLab 内核 + \(template?.displayName ?? "") 国行显示层（离线可用）")
        }
    }

    private var flashStep: some View {
        Section {
            if model.busy {
                ProgressView(model.status)
            } else {
                Label("CarrierLab 5G SA/VoNR 全开 · 国行原生显示", systemImage: "checkmark.shield")
                ValueRow(title: "目标包", value: template?.displayName ?? "—")
                ValueRow(title: "写入 SIM", value: targetLines.first(where: { $0.id == lineID })?.maskedIdentity ?? "—")
                Button("开始刷入", role: .destructive) { confirmFlash = true }
                    .buttonStyle(CarrierActionStyle()).disabled(model.receipt != nil)
            }
            if let err = model.lastError {
                Text(err).font(.caption).foregroundStyle(.red)
            }
            Button("下一步：重启验证") { step = 3 }
                .buttonStyle(CarrierActionStyle(prominent: false))
                .disabled(model.receipt == nil)
        } header: {
            Text("③ 刷入配置")
        }
    }

    private var verifyStep: some View {
        Section {
            Label("重启后自动复检已保存配置", systemImage: "arrow.triangle.2.circlepath")
            if let receipt = model.receipt {
                ValueRow(title: "写入版本", value: "v\(receipt.targetVersion)")
                if let report = model.installReport {
                    ValueRow(title: "写入后回读", value: "v\(report)")
                }
            }
            Button("重启 iPhone") { rebootConfirm = true }
                .buttonStyle(CarrierActionStyle()).disabled(model.busy)
            Button("我已重启 · 验证配置") { model.connect(restartConfirmed: true) }
                .buttonStyle(CarrierActionStyle(prominent: false)).disabled(model.busy)
            if let v = model.verification, !v.confirmed {
                Label(v.title, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                Text(v.guidance).font(.caption).foregroundStyle(.secondary)
            }
            if let v = model.verifiedReceipt {
                Label(v.isRestore ? "已恢复出厂配置" : "安装已确认", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            }
            if let err = model.lastError { Text(err).font(.caption).foregroundStyle(.red) }
        } header: {
            Text("④ 重启验证")
        } footer: {
            Text("关于本机运营商保持原生；重启后解锁一次，App 自动校验。失败可用回执回滚。")
        }
    }

    private func flash() {
        guard let template, let line = targetLines.first(where: { $0.id == lineID }) else { return }
        model.installEmbedded(template, line: line, showSA: true)
    }
}

// MARK: - 强刷模式页
struct ForceFlashView: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var loopback = LoopbackManager.shared
    @ViewState<String> private var selectedPLMN = "46011"
    @ViewState<String> private var customCode = ""
    @ViewState<String> private var lineID = ""
    @ViewState<Bool> private var confirm = false

    private var candidates: [EmbeddedCarrierTemplate] {
        let base = EmbeddedCarrierTemplate.all
        if customCode.isEmpty { return base }
        return base.filter {
            $0.displayName.contains(customCode) || $0.plmn.contains(customCode) || $0.identifier.contains(customCode)
        }
    }

    private var selectedProfile: EmbeddedCarrierTemplate? {
        candidates.first(where: { $0.plmn == selectedPLMN }) ?? candidates.first
    }

    private var lines: [SIMLine] { model.device?.lines ?? [] }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        Text("FORCE").font(.caption2.bold()).foregroundStyle(.white)
                            .padding(.horizontal, 8).padding(.vertical, 3).background(.red, in: Capsule())
                        Text("强刷模式 · 高级").font(.headline)
                    }
                    Text("整包安装走官方 InstallationProxy。系统版本是否接受替换，以写入后回读和重启后验证为准。").font(.caption).foregroundStyle(.secondary)
                }

                Section("目标配置文件 · 搜索选择") {
                    TextField("搜索运营商（名称 / PLMN / 包名）", text: $customCode)
                        .textFieldStyle(.roundedBorder).autocorrectionDisabled()
                    if candidates.isEmpty {
                        Text("没有匹配的运营商，试试其他关键词。")
                            .font(.caption).foregroundStyle(.secondary)
                    } else {
                        ForEach(candidates) { p in
                            Button {
                                selectedPLMN = p.plmn
                            } label: {
                                HStack(spacing: 10) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(p.displayName).font(.subheadline.weight(.semibold))
                                        Text("\(p.plmn) · \(p.identifier)")
                                            .font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    if selectedPLMN == p.plmn {
                                        Image(systemName: "checkmark.circle.fill").foregroundStyle(.blue)
                                    }
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                Section("写入卡槽") {
                    Picker("SIM", selection: $lineID) {
                        ForEach(lines) { line in
                            Text(line.name.isEmpty ? line.maskedIdentity : line.name).tag(line.id)
                        }
                    }
                }

                Section("风险告知") {
                    Label("强刷绕过正常校验，可能导致无服务 / 通话异常", systemImage: "exclamationmark.triangle").foregroundStyle(.red)
                    Label("结果不明时请用「恢复出厂」回滚", systemImage: "arrow.uturn.backward")
                    Label("双卡请确认卡槽对应关系，避免写错卡", systemImage: "simcard")
                }

                Section("安全保障") {
                    Label("写后回读校验，不一致会提示恢复", systemImage: "checkmark.shield").foregroundStyle(.green)
                    Label("每步写回执，重启后自动复检", systemImage: "doc.text")
                    Label("崩溃后可从回执恢复", systemImage: "lifebuoy")
                }

                Section {
                    Button("强制刷入", role: .destructive) { confirm = true }
                        .buttonStyle(CarrierActionStyle())
                        .disabled(selectedProfile == nil || lineID.isEmpty || model.receipt != nil || !model.hasPairing || !loopback.isConnected)
                    if !model.hasPairing || !loopback.isConnected {
                        Text(model.hasPairing ? "回环未连通：先打开 LocalDevVPN" : "还没导入配对文件：去「安装配置」页导入")
                            .font(.caption).foregroundStyle(.orange)
                    }
                    if model.receipt != nil {
                        Button("清除上次回执 · 重新强刷", role: .destructive) { model.discardReceipt() }
                            .font(.caption)
                            .disabled(model.busy)
                    }
                    Button("恢复出厂配置") { model.restoreStock() }
                        .buttonStyle(CarrierActionStyle(prominent: false)).disabled(!model.canRestoreStock)
                    if let err = model.lastError { Text(err).font(.caption).foregroundStyle(.red) }
                }
            }
            .carrierScreen()
            .navigationTitle("强刷模式")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("完成") { dismiss() } } }
            .onAppear { if lineID.isEmpty { lineID = model.selectedLineID ?? lines.first?.id ?? "" } }
            .onChange(of: customCode) { _, _ in
                if !candidates.contains(where: { $0.plmn == selectedPLMN }) {
                    selectedPLMN = candidates.first?.plmn ?? ""
                }
            }
            .confirmationDialog("确认强制刷入？", isPresented: $confirm, titleVisibility: .visible) {
                Button("强制刷入", role: .destructive) { flash() }
                Button("取消", role: .cancel) {}
            }
        }
    }

    @Environment(\.dismiss) private var dismiss

    private func flash() {
        guard let profile = selectedProfile, let line = lines.first(where: { $0.id == lineID }) else { return }
        model.installEmbedded(profile, line: line, showSA: true)
    }
}
