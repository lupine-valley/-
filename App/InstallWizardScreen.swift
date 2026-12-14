import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// 安装配置：AirIPCC 式步骤二 / 三 / 四。
/// 能力层用内置 CarrierLab，显示层用国行模板，整包交给 InstallationProxy。
struct InstallWizardScreen: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var loopback = LoopbackManager.shared

    @ViewState private var card1PLMN = "46011"
    @ViewState private var card1IMSI = ""
    @ViewState private var card1Custom = "CarrierLab.bundle"

    @ViewState private var card2Enabled = false
    @ViewState private var card2PLMN = "46000"
    @ViewState private var card2IMSI = ""
    @ViewState private var card2Custom = "CMCC_cn.bundle"

    @ViewState private var showSA = true
    @ViewState private var targetSlot = 0
    @ViewState private var confirm = false
    @ViewState private var localError: String?
    @ViewState private var importing = false
    @ViewState private var importError: String?
    @ViewState private var deletingPairing = false
    @ViewState private var rebootConfirm = false
    @ViewState private var showForceFlash = false

    private var lines: [SIMLine] { model.device?.lines ?? [] }

    private var template1: EmbeddedCarrierTemplate {
        EmbeddedCarrierTemplate.matching(plmn: card1PLMN) ?? EmbeddedCarrierTemplate.all[0]
    }
    private var template2: EmbeddedCarrierTemplate {
        EmbeddedCarrierTemplate.matching(plmn: card2PLMN) ?? EmbeddedCarrierTemplate.all[1]
    }

    private var targetTemplate: EmbeddedCarrierTemplate {
        targetSlot == 1 ? template2 : template1
    }

    private var targetLine: SIMLine? {
        guard !lines.isEmpty else { return nil }
        if targetSlot == 1, lines.count > 1 { return lines[1] }
        return lines[0]
    }

    var body: some View {
        NavigationStack {
            Form {
                channelSection
                card1Section
                card2Section
                lockSection
                advancedSection
            }
            .carrierScreen()
            .navigationTitle("安装配置")
            .navigationBarTitleDisplayMode(.inline)
            .confirmationDialog("确认重启这台 iPhone？", isPresented: $rebootConfirm, titleVisibility: .visible) {
                Button("重启", role: .destructive) { model.rebootDevice() }
                Button("取消", role: .cancel) {}
            } message: {
                Text("回环会断开，iPhone 重启后需要重新打开 LocalDevVPN，再回来点「我已重启 · 验证安装」。")
            }
            .confirmationDialog("确认执行锁定？", isPresented: $confirm, titleVisibility: .visible) {
                Button("执行锁定", role: .destructive) { run() }
                Button("取消", role: .cancel) {}
            } message: {
                Text("将把 \(targetTemplate.displayName) 的 CarrierLab 整包写入 \(targetLine?.maskedIdentity ?? "当前 SIM")，重启后生效。")
            }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.data], allowsMultipleSelection: false) { result in
                do {
                    guard let url = try result.get().first else { return }
                    let accessible = url.startAccessingSecurityScopedResource()
                    defer { if accessible { url.stopAccessingSecurityScopedResource() } }
                    let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                    guard size <= 2_000_000 else { throw CarrierError.message("配对文件超过 2 MB，请确认选的是 pairing 文件。") }
                    try PairingStore.save(Data(contentsOf: url))
                    model.pairingChanged()
                } catch { importError = error.localizedDescription }
            }
            .alert("配对文件", isPresented: Binding(get: { importError != nil }, set: { if !$0 { importError = nil } })) {
                Button("知道了", role: .cancel) { importError = nil }
            } message: { Text(importError ?? "") }
            .sheet(isPresented: $showForceFlash) { ForceFlashView().environmentObject(model) }
            .task {
                await loopback.refresh()
                if card1IMSI.isEmpty { card1IMSI = lines.first?.imsi ?? "" }
                if card2IMSI.isEmpty, lines.count > 1 { card2IMSI = lines[1].imsi }
            }
        }
    }

    // MARK: 步骤一：通道

    private var channelSection: some View {
        Section {
            HStack(spacing: 12) {
                Image(systemName: loopback.statusSymbol)
                    .font(.title3)
                    .foregroundStyle(loopback.isConnected ? Color.green : Color.orange)
                    .frame(width: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text(loopback.statusText).font(.subheadline.weight(.semibold))
                    Text("外部回环 · \(LoopbackManager.iface):\(LoopbackManager.devicePort)")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if loopback.isConnected {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                }
            }
            Picker("回环模式", selection: $loopback.mode) {
                ForEach(TunnelMode.allCases) { mode in Text(mode.title).tag(mode) }
            }
            .pickerStyle(.segmented)
            HStack {
                Button { Task { await loopback.start() } } label: {
                    Label("一键连接", systemImage: "bolt.fill")
                }
                .buttonStyle(CarrierActionStyle())
                .disabled(loopback.isTransitioning || loopback.isConnected)
                Button { loopback.stop() } label: { Label("断开", systemImage: "xmark") }
                    .buttonStyle(CarrierActionStyle(prominent: false))
                    .disabled(!loopback.isConnected)
            }
            Button { model.connect() } label: { Label("读本机信息", systemImage: "iphone.and.arrow.forward") }
                .buttonStyle(CarrierActionStyle(prominent: false))
                .disabled(model.busy || !loopback.isConnected)
            if let device = model.device {
                Text("已连接 \(device.product) · \(device.version) · \(device.lines.count) 张卡")
                    .font(.caption).foregroundStyle(.secondary)
            }

            HStack(spacing: 8) {
                Image(systemName: model.hasPairing ? "key.fill" : "key.slash")
                    .foregroundStyle(model.hasPairing ? Color.green : Color.orange)
                Text(model.hasPairing ? "配对文件已就绪" : "尚未导入配对文件 · 不导入无法读写本机")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
            }
            Button { importing = true } label: {
                Label(model.hasPairing ? "更换配对文件" : "导入配对文件", systemImage: "square.and.arrow.down.on.square")
            }
            .buttonStyle(CarrierActionStyle(prominent: !model.hasPairing))
            .disabled(model.busy)
            if PairingSupport.canCreate(onMajorVersion: ProcessInfo.processInfo.operatingSystemVersion.majorVersion) {
                Button { model.startAutomaticPairing() } label: {
                    Label("在设备上自动创建配对", systemImage: "link.badge.plus")
                }
                .buttonStyle(CarrierActionStyle(prominent: false))
                .disabled(model.busy)
            }
            if model.hasPairing {
                Button(role: .destructive) { deletingPairing = true } label: {
                    Label("移除配对文件", systemImage: "trash")
                }
                .disabled(model.busy)
                .alert("移除配对文件？", isPresented: $deletingPairing) {
                    Button("移除", role: .destructive) {
                        do { try PairingStore.delete(); model.pairingChanged() }
                        catch { importError = error.localizedDescription }
                    }
                    Button("取消", role: .cancel) {}
                } message: { Text("下次连接前需要重新导入或创建配对文件。") }
            }
        } header: {
            Text("① 网络通道 · 外部回环")
        } footer: {
            Text("先导入配对文件，再打开 LocalDevVPN 打通 \(LoopbackManager.iface):\(LoopbackManager.devicePort)，然后点「读本机信息」。")
        }
    }

    // MARK: 步骤二：卡一

    private var card1Section: some View {
        Section {
            fieldRow("IMSI") {
                TextField("46011xxxxxxxxxxx", text: $card1IMSI)
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.trailing)
                    .font(.system(.subheadline, design: .monospaced))
            }
            fieldRow("运营商") {
                Picker("", selection: $card1PLMN) {
                    ForEach(EmbeddedCarrierTemplate.all) { t in
                        Text(t.plmn == "46011" ? "\(t.displayName) · CarrierLab(实验)" : t.displayName).tag(t.plmn)
                    }
                }
                .labelsHidden()
                .tint(.blue)
            }
            fieldRow("自定运营商") {
                TextField("CarrierLab.bundle", text: $card1Custom)
                    .multilineTextAlignment(.trailing)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
            }
            fieldRow("SIM 卡") {
                Picker("", selection: $card1PLMN) {
                    ForEach(EmbeddedCarrierTemplate.all) { t in
                        Text("\(t.plmn) · \(t.displayName)").tag(t.plmn)
                    }
                }
                .labelsHidden()
                .tint(.blue)
            }
            HStack(spacing: 8) {
                paramBox(template1.plmn)
                paramBox("版本自动递增")
            }
            .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
            if lines.count > 1 {
                Picker("写入卡槽", selection: $targetSlot) {
                    Text("卡 1").tag(0)
                    Text("卡 2").tag(1)
                }
                .pickerStyle(.segmented)
            }
        } header: {
            Text("步骤二：卡一设置")
        } footer: {
            Text("运营商选择决定能力包与显示名；SIM 卡决定 SupportedSIMs 与国行模板。")
        }
    }

    // MARK: 步骤三：卡二

    private var card2Section: some View {
        Section {
            Toggle("启用卡二配置", isOn: $card2Enabled)
            if card2Enabled {
                fieldRow("IMSI2") {
                    TextField("46000xxxxxxxxxxx", text: $card2IMSI)
                        .keyboardType(.numberPad)
                        .multilineTextAlignment(.trailing)
                        .font(.system(.subheadline, design: .monospaced))
                }
                fieldRow("运营商") {
                    Picker("", selection: $card2PLMN) {
                        ForEach(EmbeddedCarrierTemplate.all) { t in
                            Text(t.displayName).tag(t.plmn)
                        }
                    }
                    .labelsHidden()
                    .tint(.blue)
                }
                fieldRow("自定运营商") {
                    TextField("CMCC_cn.bundle", text: $card2Custom)
                        .multilineTextAlignment(.trailing)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                }
                fieldRow("SIM 卡") {
                    Picker("", selection: $card2PLMN) {
                        ForEach(EmbeddedCarrierTemplate.all) { t in
                            Text("\(t.plmn) · \(t.displayName)").tag(t.plmn)
                        }
                    }
                    .labelsHidden()
                    .tint(.blue)
                }
                HStack(spacing: 8) {
                    paramBox(template2.plmn)
                    paramBox("版本自动递增")
                }
                .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
            }
        } header: {
            Text("步骤三：卡二设置（如有）")
        } footer: {
            Text("双卡逐张写入：本次先写选定卡槽，重启并验证后再切换另一张。")
        }
    }

    // MARK: 步骤四：执行锁定

    private var lockSection: some View {
        Section {
            Toggle("显示独立 5G 和 5G 语音选项", isOn: $showSA)
            ValueRow(title: "目标运营商", value: "\(targetTemplate.displayName) · \(targetTemplate.plmn)")
            ValueRow(title: "目标 SIM", value: targetLine?.maskedIdentity ?? "未读取")
            ValueRow(title: "能力层", value: "CarrierLab · 5G SA / VoNR / IMS")
            ValueRow(title: "显示层", value: "国行原生 · \(targetTemplate.displayName)")

            if model.busy {
                HStack(spacing: 10) {
                    ProgressView()
                    Text(model.status).font(.subheadline).foregroundStyle(.secondary)
                }
            }

            Button {
                localError = nil
                confirm = true
            } label: {
                Label("执行锁定", systemImage: "lock.shield.fill")
            }
            .buttonStyle(CarrierActionStyle())
            .disabled(model.busy || targetLine == nil || !loopback.isConnected || model.receipt != nil)

            if let receipt = model.receipt {
                VStack(alignment: .leading, spacing: 4) {
                    Label("已写入 v\(receipt.targetVersion) · 等待重启生效", systemImage: "checkmark.circle.fill")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(.green)
                    if let report = model.installReport {
                        Text(report == receipt.targetVersion
                             ? "写入后回读：系统已登记 v\(report)"
                             : "写入后回读：系统仍报 v\(report)，重启后以验证结果为准")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                Button("重启 iPhone（直接下发重启）") { rebootConfirm = true }
                    .buttonStyle(CarrierActionStyle())
                    .disabled(model.busy)
                Button("我已重启 · 验证安装") { model.connect(restartConfirmed: true) }
                    .buttonStyle(CarrierActionStyle(prominent: false))
                    .disabled(model.busy)
                Button("放弃这次回执 · 重新锁定", role: .destructive) { model.discardReceipt() }
                    .font(.caption)
                    .disabled(model.busy)
            }

            if let v = model.verification {
                VStack(alignment: .leading, spacing: 4) {
                    Label(v.title, systemImage: v.confirmed ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(v.confirmed ? Color.green : Color.orange)
                    if let a = v.active {
                        Text("当前生效：\(a.bundleID) · v\(a.version)（目标 v\(model.receipt?.targetVersion ?? "—")）")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Text(v.guidance).font(.caption).foregroundStyle(.secondary)
                }
                if !v.confirmed {
                    Button("重新写入这个 SIM") { model.discardReceipt() }
                        .buttonStyle(CarrierActionStyle(prominent: false))
                        .disabled(model.busy)
                }
            }

            if let error = localError ?? model.lastError {
                Text(error).font(.caption).foregroundStyle(.red)
            }
        } header: {
            Text("步骤四：点击执行锁定")
        } footer: {
            Text("整包安装：先打包成官方 .ipcc，再交给 InstallationProxy。CarrierLab 提供 5G SA / VoNR / IMS 能力，国行文件覆盖显示层，「关于本机」仍是原生运营商。必须重启才会加载新包。")
        }
    }

    private var advancedSection: some View {
        Section {
            Button { showForceFlash = true } label: {
                Label("强刷模式（高级）", systemImage: "bolt.horizontal.circle")
            }
            NavigationLink {
                InstallationScreen()
            } label: {
                Label("高级 · 原有安装流程", systemImage: "slider.horizontal.3")
            }
            NavigationLink {
                DiagnosticsScreen(diagnostics: model.diagnostics)
            } label: {
                Label("三层诊断", systemImage: "stethoscope")
            }
        } header: {
            Text("工具")
        }
    }

    // MARK: 组件

    private func fieldRow<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        HStack {
            Text(title).font(.subheadline)
            Spacer(minLength: 12)
            content()
        }
    }

    private func paramBox(_ value: String) -> some View {
        Text(value)
            .font(.system(.caption, design: .monospaced).weight(.semibold))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 9)
            .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).stroke(Color(uiColor: .separator).opacity(0.4), lineWidth: 0.5))
    }

    private func run() {
        guard let line = targetLine else {
            localError = "还没有读到 SIM，请先连接 iPhone。"
            return
        }
        guard EmbeddedCarrierLibrary.isBundled else {
            localError = "App 内缺少 CarrierLab 素材，请重新安装完整包。"
            return
        }
        model.installEmbedded(targetTemplate, line: line, showSA: showSA)
    }
}
