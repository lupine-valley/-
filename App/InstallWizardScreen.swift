import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// 安装配置：按 MQIPCC 工作台式布局的六个区块。
/// ①回环状态 ②设备连接配对 ③卡槽识别 ④一键强刷 ⑤自定义配置 ⑥清除与工具。
/// 其余三个 tab（一键 / 配置目录 / 帮助）保持不变。
struct InstallWizardScreen: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var loopback = LoopbackManager.shared

    // 强刷：配置文件组默认 SingTel_sg 73.0；CarrierLab 组默认 73.0
    @ViewState private var fileFamily = "SingTel_sg"
    @ViewState private var fileVersion = "73.0"
    @ViewState private var labVersion = "73.0"
    @ViewState private var targetSlot = 0            // 0=卡1 1=卡2 2=双卡
    @ViewState private var confirmFlash: FlashProfile?
    @ViewState private var rebootConfirm = false
    @ViewState private var importing = false
    @ViewState private var importError: String?
    @ViewState private var deletingPairing = false

    private var lines: [SIMLine] { model.device?.lines ?? [] }

    private var targetLines: [SIMLine] {
        guard !lines.isEmpty else { return [] }
        switch targetSlot {
        case 0: return [lines[0]]
        case 1: return lines.count > 1 ? [lines[1]] : lines
        default: return lines
        }
    }

    private var fileProfile: FlashProfile? {
        FlashProfileLibrary.profile(family: fileFamily, version: fileVersion)
    }
    private var labProfile: FlashProfile? {
        FlashProfileLibrary.profile(family: "CarrierLab", version: labVersion)
    }

    var body: some View {
        NavigationStack {
            List {
                channelSection
                deviceSection
                simSection
                flashSection
                customSection
                cleanupSection
            }
            .carrierScreen()
            .navigationTitle("安装配置")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(item: $confirmFlash) { profile in
                FlashConfirmSheet(profile: profile, lines: targetLines)
                    .environmentObject(model)
            }
            .confirmationDialog("确认重启这台 iPhone？", isPresented: $rebootConfirm, titleVisibility: .visible) {
                Button("重启", role: .destructive) { model.rebootDevice() }
                Button("取消", role: .cancel) {}
            } message: {
                Text("回环会断开，开机后重新打开 LocalDevVPN，再回来点「我已重启 · 验证」。")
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
            .task { await loopback.refresh() }
        }
    }

    // MARK: ① 网络通道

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
            if !loopback.isConnected {
                Label("未连上外部回环。请打开 Wi-Fi 并启动 LocalDevVPN，再点「一键连接」。",
                      systemImage: "exclamationmark.triangle.fill")
                    .font(.caption).foregroundStyle(.orange)
            }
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
            NavigationLink {
                DiagnosticsScreen(diagnostics: model.diagnostics)
            } label: {
                Label("回环诊断与连通性检测", systemImage: "network")
            }
        } header: {
            Text("① 网络通道 · 回环")
        }
    }

    // MARK: ② 设备连接与配对

    private var deviceSection: some View {
        Section {
            if let device = model.device {
                HStack(spacing: 12) {
                    Image(systemName: "iphone").font(.title2).foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                        .background(CarrierStyle.accent, in: RoundedRectangle(cornerRadius: 12))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(device.product) · iOS \(device.version)").font(.subheadline.weight(.semibold))
                        Text("已读取 \(device.lines.count) 张 SIM").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Label("已连接", systemImage: "checkmark.circle.fill").font(.caption).foregroundStyle(.green)
                }
                Button { model.connect() } label: { Label("刷新设备信息", systemImage: "arrow.triangle.2.circlepath") }
                    .buttonStyle(CarrierActionStyle(prominent: false)).disabled(model.busy || !loopback.isConnected)
            } else {
                HStack {
                    Image(systemName: "iphone.slash").foregroundStyle(.secondary)
                    Text("尚未连接 iPhone").font(.subheadline).foregroundStyle(.secondary)
                }
                Button { model.connect() } label: { Label("设备连接与配对 · 读取信息", systemImage: "link.badge.plus") }
                    .buttonStyle(CarrierActionStyle()).disabled(model.busy || !loopback.isConnected)
                if !loopback.isConnected {
                    Text("先在上方连上回环，再连接设备。").font(.caption).foregroundStyle(.orange)
                }
            }

            HStack(spacing: 8) {
                Image(systemName: model.hasPairing ? "key.fill" : "key.slash")
                    .foregroundStyle(model.hasPairing ? Color.green : Color.orange)
                Text(model.hasPairing ? "配对文件已就绪" : "尚未导入配对文件 · 无法读写本机")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
            }
            Button { importing = true } label: {
                Label(model.hasPairing ? "更换配对文件" : "导入配对文件", systemImage: "square.and.arrow.down.on.square")
            }
            .buttonStyle(CarrierActionStyle(prominent: !model.hasPairing)).disabled(model.busy)
            if PairingSupport.canCreate(onMajorVersion: ProcessInfo.processInfo.operatingSystemVersion.majorVersion) {
                Button { model.startAutomaticPairing() } label: {
                    Label("在设备上自动创建配对", systemImage: "link.badge.plus")
                }
                .buttonStyle(CarrierActionStyle(prominent: false)).disabled(model.busy)
            }
            if model.hasPairing {
                Button(role: .destructive) { deletingPairing = true } label: {
                    Label("移除配对文件", systemImage: "trash")
                }.disabled(model.busy)
                .alert("移除配对文件？", isPresented: $deletingPairing) {
                    Button("移除", role: .destructive) {
                        do { try PairingStore.delete(); model.pairingChanged() }
                        catch { importError = error.localizedDescription }
                    }
                    Button("取消", role: .cancel) {}
                } message: { Text("下次连接前需要重新导入或创建配对文件。") }
            }
        } header: {
            Text("② 设备连接与配对")
        }
    }

    // MARK: ③ 卡槽识别

    private var simSection: some View {
        Section {
            if lines.isEmpty {
                HStack {
                    Image(systemName: "simcard").foregroundStyle(.secondary)
                    Text("尚未读取 SIM").font(.subheadline).foregroundStyle(.secondary)
                }
            } else {
                ForEach(lines) { line in
                    HStack(spacing: 10) {
                        Image(systemName: "simcard.fill").foregroundStyle(.blue)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(line.name.isEmpty ? "SIM 卡槽" : line.name).font(.subheadline.weight(.semibold))
                            Text(line.maskedIdentity + " · " +
                                 (line.selector == nil ? "⚠ 未识别（可强刷）" : "已识别 \(line.mcc)\(line.mnc)"))
                                .font(.caption).foregroundStyle(line.selector == nil ? Color.orange : Color.secondary)
                            Text("当前：\(line.bundleID.replacingOccurrences(of: "com.apple.", with: "")) · \(line.version)")
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                }
                Picker("写入卡槽", selection: $targetSlot) {
                    Text("仅卡 1").tag(0)
                    Text("仅卡 2").tag(1)
                    Text("双卡同时").tag(2)
                }
                .pickerStyle(.segmented)
                NavigationLink { CurrentProfileScreen() } label: {
                    Label("查看当前线路配置详情", systemImage: "doc.text.magnifyingglass")
                }
            }
        } header: {
            Text("③ 卡槽识别")
        } footer: {
            Text("未识别（空白灰）的卡也能强刷：强刷会用配置文件自身的标识写入，不依赖 IMSI/ICCID 精确匹配。")
        }
    }

    // MARK: ④ 一键强刷

    private var flashSection: some View {
        Section {
            // 组①：配置文件（SingTel_sg 默认）
            flashCard(
                title: "① 一键强刷配置文件",
                icon: "doc.badge.gearshape",
                subtitle: "默认 SingTel_sg 73.0 · 海外配置解锁 5G / VoNR",
                selection: Binding(get: { "\(fileFamily)|\(fileVersion)" }, set: { value in
                    let parts = value.split(separator: "|").map(String.init)
                    if parts.count == 2 { fileFamily = parts[0]; fileVersion = parts[1] }
                }),
                options: [
                    ("SingTel_sg|73.0", "SingTel_sg 73.0"),
                    ("SingTel_sg|72.0", "SingTel_sg 72.0"),
                    ("Vodafone_au|73.0", "Vodafone_au 73.0"),
                    ("Vodafone_au|72.0", "Vodafone_au 72.0"),
                ],
                profile: fileProfile,
                restartNote: "安装成功 → 验证 → 提示重启 → 点「重启」可快速重启"
            )

            // 组②：CarrierLab（默认 73.0，免重启）
            flashCard(
                title: "② 一键强刷 CarrierLab",
                icon: "bolt.horizontal.circle",
                subtitle: "默认 CarrierLab 73.0 · 5G SA / VoNR / IMS 全开",
                selection: $labVersion,
                options: [
                    ("73.0", "CarrierLab 73.0"),
                    ("72.0", "CarrierLab 72.0"),
                ],
                profile: labProfile,
                restartNote: "无需重启 · 完成提示成功 · iPhone 重启后失效"
            )

            if model.busy {
                HStack(spacing: 10) { ProgressView(); Text(model.status).font(.subheadline).foregroundStyle(.secondary) }
            }
            if let receipt = model.receipt {
                VStack(alignment: .leading, spacing: 4) {
                    Label("已写入 \(receipt.targetID.replacingOccurrences(of: "com.apple.", with: "")) v\(receipt.targetVersion)",
                          systemImage: "checkmark.circle.fill")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(.green)
                    if let report = model.installReport {
                        Text(report == receipt.targetVersion ? "回读：系统已登记 v\(report)" : "回读：系统仍报 v\(report)，重启后以验证为准")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                Button("我已重启 · 验证") { model.connect(restartConfirmed: true) }
                    .buttonStyle(CarrierActionStyle(prominent: false)).disabled(model.busy)
                Button("重启 iPhone（快速重启）") { rebootConfirm = true }
                    .buttonStyle(CarrierActionStyle()).disabled(model.busy)
                Button("清除回执 · 重新强刷", role: .destructive) { model.discardReceipt() }
                    .font(.caption).disabled(model.busy)
            }
            if let v = model.verification {
                VStack(alignment: .leading, spacing: 4) {
                    Label(v.title, systemImage: v.confirmed ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(v.confirmed ? Color.green : Color.orange)
                    Text(v.guidance).font(.caption).foregroundStyle(.secondary)
                }
            }
            if let error = model.lastError { Text(error).font(.caption).foregroundStyle(.red) }
        } header: {
            Text("④ 一键强刷 · 强制覆盖")
        } footer: {
            Text("强刷走官方 InstallationProxy，跳过版本与 selector 校验：无论 SIM 是否识别、配置文件是否被系统判定为不匹配，都会强制写入。配置文件组需重启验证；CarrierLab 即刷即用、重启后回到原生。")
        }
    }

    private func flashCard(title: String, icon: String, subtitle: String,
                           selection: Binding<String>,
                           options: [(String, String)],
                           profile: FlashProfile?,
                           restartNote: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: icon).foregroundStyle(.white)
                    .frame(width: 30, height: 30).background(CarrierStyle.accent, in: RoundedRectangle(cornerRadius: 8))
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.subheadline.weight(.semibold))
                    Text(subtitle).font(.caption2).foregroundStyle(.secondary)
                }
            }
            Picker("版本", selection: selection) {
                ForEach(Array(options.indices), id: \.self) { i in
                    Text(options[i].1).tag(options[i].0)
                }
            }
            .pickerStyle(.segmented)
            Text(restartNote).font(.caption2).foregroundStyle(.secondary)
            Button {
                if let profile { confirmFlash = profile }
            } label: {
                Label("一键强刷", systemImage: "bolt.fill")
            }
            .buttonStyle(CarrierActionStyle())
            .disabled(profile == nil || targetLines.isEmpty || !model.hasPairing || !loopback.isConnected || model.busy || model.receipt != nil)
        }
        .padding(.vertical, 4)
    }

    // MARK: ⑤ 自定义运营商配置

    private var customSection: some View {
        Section {
            NavigationLink { InstallationScreen() } label: {
                Label("选择运营商配置", systemImage: "square.stack.3d.down.right")
            }
            NavigationLink { ProfilesScreen() } label: {
                Label("打开配置目录（可搜索）", systemImage: "square.grid.2x2")
            }
            NavigationLink { DiagnosticsScreen(diagnostics: model.diagnostics) } label: {
                Label("三层诊断", systemImage: "stethoscope")
            }
        } header: {
            Text("⑤ 自定义运营商配置")
        } footer: {
            Text("需要目录里其他 Apple 官方配置时，从这里选择；支持按名称、版本、运营商搜索。")
        }
    }

    // MARK: ⑥ 清除与工具

    private var cleanupSection: some View {
        Section {
            Button(role: .destructive) { model.clearFlashedFiles() } label: {
                Label("一键清除刷入文件", systemImage: "trash.circle")
            }.disabled(model.busy)
            Button { model.restoreStock() } label: {
                Label("恢复归属运营商文件", systemImage: "arrow.uturn.backward")
            }
            .buttonStyle(CarrierActionStyle(prominent: false))
            .disabled(!model.canRestoreStock)
            HStack {
                Image(systemName: "shippingbox.fill").foregroundStyle(.green)
                Text("本地配置包").font(.subheadline)
                Spacer()
                Text("已就绪 · \(FlashProfileLibrary.all.count) 个")
                    .font(.caption).foregroundStyle(.green)
            }
        } header: {
            Text("⑥ 清除与工具")
        } footer: {
            Text("一键清除会清空 App 内的刷入记录，让所有卡可重新刷入；若要把 iPhone 上的配置还原为运营商原生，请点「恢复归属运营商文件」。")
        }
    }
}

/// 强刷二次确认页：显示配置文件、版本、目标卡，并说明是否需要重启。
struct FlashConfirmSheet: View {
    let profile: FlashProfile
    let lines: [SIMLine]
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 8) {
                        Text("FORCE").font(.caption2.bold()).foregroundStyle(.white)
                            .padding(.horizontal, 8).padding(.vertical, 3).background(.red, in: Capsule())
                        Text(profile.displayName).font(.headline)
                    }
                    Label("强制写入 · 跳过版本与 selector 校验", systemImage: "exclamationmark.triangle")
                        .font(.caption).foregroundStyle(.orange)
                }
                Section("目标配置") {
                    ValueRow(title: "配置文件", value: profile.bundleID.replacingOccurrences(of: "com.apple.", with: ""))
                    ValueRow(title: "版本", value: profile.version)
                    ValueRow(title: "生效方式", value: profile.needsRestart ? "重启后生效" : "即刷即用 · 重启后失效")
                }
                Section("目标卡槽") {
                    if lines.isEmpty {
                        Text("未选择卡槽，请先在「卡槽识别」里选择。").foregroundStyle(.orange)
                    } else {
                        ForEach(lines) { line in
                            ValueRow(title: line.name.isEmpty ? line.maskedIdentity : line.name,
                                     value: line.selector == nil ? "未识别 · 强刷模式" : "已识别 \(line.mcc)\(line.mnc)")
                        }
                    }
                }
                Section {
                    Button("强制刷入", role: .destructive) {
                        for line in lines { model.flash(profile: profile, line: line) }
                        dismiss()
                    }
                    .buttonStyle(CarrierActionStyle())
                    .disabled(lines.isEmpty || model.busy)
                }
            }
            .carrierScreen()
            .navigationTitle("确认强刷")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("取消") { dismiss() } } }
        }
    }
}
