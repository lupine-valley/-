import SwiftUI

struct InstallationScreen: View {
    @EnvironmentObject private var model: AppModel
    @ViewState<Bool> private var connection = false
    @ViewState<Bool> private var confirmInstall = false
    @ViewState<Bool> private var confirmRestart = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    OverviewHero(hasPairing: model.hasPairing, device: model.device)
                        .listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
                }
                if !downloadInBar || model.downloadRetryAvailable { CatalogDownloadSection() }
                if model.busy && model.downloadProgress == nil {
                    Section { ProgressView(model.status) }
                }
                if model.lastError != nil && !model.downloadRetryAvailable {
                    Section { OperationErrorContent(openConnection: { connection = true }) }
                }
                if let notice = model.selectionNotice {
                    Section { Label(notice, systemImage: "info.circle").font(.subheadline) }
                }
                if model.receiptUnreadable {
                    Section {
                        Label("上一次操作不可用", systemImage: "exclamationmark.triangle")
                            .font(.headline)
                        Text("无法读取保存的状态。为避免覆盖未完成的操作，已禁止新的安装。")
                        NavigationLink("打开技术报告") { DiagnosticsScreen(diagnostics: model.diagnostics) }
                    }
                } else if let pending = model.receipt {
                    verification(pending)
                } else {
                    if let verified = model.verifiedReceipt {
                        Section {
                            Label(verified.isRestore ? "原生配置已生效" : "安装已确认", systemImage: "checkmark.circle.fill")
                                .font(.headline).foregroundStyle(.green)
                            Text(profileTitle(verified.targetID, version: model.verification?.active?.version ?? verified.targetVersion))
                            if let line = model.verification?.active { Text(line.maskedIdentity).font(.subheadline).foregroundStyle(.secondary) }
                            NavigationLink("如何验证通话和上网") { ServiceCheckGuide() }
                        } footer: { Text("iPhone 报告已有生效的配置包，服务是否可用需另行验证。") }
                    }
                    preparation
                    if model.device != nil { selection }
                }
                if model.device != nil {
                    Section {
                        if let line = model.selectedLine {
                            NavigationLink { CurrentProfileScreen() } label: {
                                ValueRow(title: line.maskedIdentity, value: profileTitle(line.bundleID, version: line.version))
                            }
                        }
                        Button("刷新 iPhone 数据") { model.connect() }.disabled(model.busy)
                        NavigationLink { RestoreProfileScreen() } label: {
                            Label("恢复原生配置", systemImage: "arrow.uturn.backward")
                        }
                    } header: { Text("当前配置") } footer: { Text("最近一次通过 LocalDevVPN 连接时的数据。") }
                }
                Section {
                    NavigationLink { ServiceCheckGuide() } label: { Label("如何验证通信", systemImage: "checklist") }
                    Button { connection = true } label: { Label("连接设置", systemImage: "link") }
                    NavigationLink { LoopbackScreen() } label: {
                        Label(LoopbackManager.shared.mode.title, systemImage: "shield.lefthalf.filled")
                    }
                    NavigationLink { HistoryScreen() } label: { Label("操作记录", systemImage: "clock") }
                } footer: {
                    Text("回环隧道是可选的：内置扩展签名失败时，可改用外部 LocalDevVPN 等工具提供的 10.7.0.1 回环。")
                }
                CreditsSection()
            }
            .carrierScreen()
            .navigationTitle("安装")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $connection) { ConnectionScreen() }
            .safeAreaInset(edge: .bottom) { primaryAction }
            .alert("安装这个配置？", isPresented: $confirmInstall) {
                Button("安装", role: .destructive) {
                    if let profile = model.selectedProfile, let line = model.selectedLine,
                       model.installationBlocker == nil { model.install(profile, line: line) }
                }
                Button("取消", role: .cancel) { }
            } message: {
                Text("\(model.selectedLine?.maskedIdentity ?? "") → \(model.selectedProfile?.displayName ?? ""), 版本 \(model.selectedProfile?.version ?? ""). 连接可能中断。写入后请重启 iPhone。")
            }
            .alert("iPhone 已重启？", isPresented: $confirmRestart) {
                Button("验证") { model.connect(restartConfirmed: true) }
                Button("取消", role: .cancel) { }
            } message: { Text("请确认已重启 iPhone 并重新打开 LocalDevVPN。") }
        }
    }

    private var downloadInBar: Bool {
        !model.receiptUnreadable && model.receipt == nil && model.selectedProfile != nil && model.device != nil
    }
    @ViewBuilder private var primaryAction: some View {
        if !model.receiptUnreadable && (model.receipt != nil || (model.selectedProfile != nil && model.device != nil)) {
            VStack(spacing: 8) {
                if let pending = model.receipt {
                    Text(profileTitle(pending.targetID, version: pending.targetVersion)).font(.subheadline.weight(.semibold))
                    Button { confirmRestart = true } label: {
                        if model.busy { ProgressView("请稍候…").tint(.white) }
                        else { Label("验证安装", systemImage: "checkmark.circle") }
                    }.buttonStyle(CarrierActionStyle()).disabled(model.busy || !model.hasPairing)
                } else if let progress = model.downloadProgress {
                    CatalogProgressContent(progress: progress, cancel: model.cancelCatalogDownload)
                } else if let profile = model.selectedProfile {
                    Text("\(model.selectedLine?.maskedIdentity ?? "未选择 SIM") → \(profile.displayName) · \(profile.version)")
                        .font(.subheadline.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
                    if !model.catalog.isDownloaded {
                        Button(action: model.downloadCatalog) {
                            if model.busy { ProgressView("请稍候…").tint(.white) }
                            else { Label(model.downloadCanResume ? "继续下载" : "下载配置包 · 170 MB", systemImage: "arrow.down.circle") }
                        }.buttonStyle(CarrierActionStyle()).disabled(model.busy)
                    } else {
                        Button { confirmInstall = true } label: {
                            if model.busy { ProgressView("请稍候…").tint(.white) }
                            else { Label("安装配置", systemImage: "arrow.down.to.line") }
                        }.buttonStyle(CarrierActionStyle()).disabled(model.busy || model.installationBlocker != nil)
                    }
                }
            }.frame(maxWidth: .infinity).padding().background(.regularMaterial)
        }
    }

    private var preparation: some View {
        Section {
            if let device = model.device {
                Label("iPhone 已连接 · iOS \(device.version)", systemImage: "checkmark.circle")
                    .font(.subheadline).foregroundStyle(.secondary)
            } else {
                StepHeading(number: "1", title: "连接 iPhone", detail: "打开 Wi-Fi 和隧道（内置或外部），才能读取 SIM 与当前配置。")
                if let profile = model.selectedProfile {
                    Text("已选配置：\(profile.displayName) · \(profile.version)").font(.subheadline)
                }
                Button {
                    if model.hasPairing { model.connect() } else { connection = true }
                } label: {
                    Label(model.hasPairing ? "读取 SIM" : "配置连接", systemImage: "link")
                }.buttonStyle(CarrierActionStyle()).disabled(model.busy)
            }
        }
    }

    private var selection: some View {
        Group {
            Section {
                StepHeading(number: "2", title: "选择 SIM", detail: "配置只会应用于这条线路。")
                if let device = model.device, !device.lines.isEmpty {
                    Picker("SIM", selection: Binding(get: { model.selectedLine?.id ?? "" }, set: { model.selectLine($0) })) {
                        if model.selectedLine == nil { Text("选择 SIM").tag("") }
                        ForEach(device.lines) { line in Text("\(line.name) · \(line.maskedIdentity)").tag(line.id) }
                    }.disabled(model.busy)
                } else {
                    Text("没有找到 SIM。请在蜂窝网络设置中启用对应线路后刷新数据。")
                }
            }
            Section {
                StepHeading(number: "3", title: "选择配置", detail: "可以在目录中查看各项设置，以及俄罗斯运营商的适配列表。")
                if let profile = model.selectedProfile {
                    NavigationLink { ProfileDetail(profile: profile) } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(profile.displayName).font(.headline)
                            Text("\(profile.bundleName) · \(profile.version)").font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    if model.selectedLine != nil {
                        NavigationLink { ProfileComparisonScreen(profile: profile) } label: {
                            Label("与当前配置对比", systemImage: "arrow.left.arrow.right")
                        }
                    }
                    Button("换一个配置") { model.showProfiles() }.disabled(model.busy)
                } else {
                    Button { model.showProfiles() } label: {
                        Label("选择配置", systemImage: "square.grid.2x2")
                    }.buttonStyle(CarrierActionStyle()).disabled(model.busy)
                }
            }
            if model.selectedProfile != nil {
                Section {
                    StepHeading(number: "4", title: "安装并重启", detail: "写入过程中请不要关闭应用。")
                    if let blocker = model.installationBlocker {
                        Text(blocker).font(.subheadline).foregroundStyle(.secondary)
                    }
                } footer: { Text("写入后这里会出现「验证安装」按钮。") }
            }
        }
    }

    private func verification(_ pending: InstallReceipt) -> some View {
        Section {
            if let result = model.verification, result.outcome != .restartRequired {
                Label(result.title, systemImage: "exclamationmark.circle").font(.title3.bold())
                Text(result.guidance).font(.subheadline).foregroundStyle(.secondary)
            } else {
                StepHeading(number: "4", title: "重启并验证", detail: "已发送并不代表配置已经生效。")
                Text("1. 手动重启 iPhone。\n2. 重新打开 LocalDevVPN。\n3. 回到这里验证安装。")
                    .font(.subheadline).fixedSize(horizontal: false, vertical: true)
            }
            ValueRow(title: "预期", value: profileTitle(pending.targetID, version: pending.targetVersion))
            if let result = model.verification {
                if let line = result.active {
                    ValueRow(title: "生效", value: profileTitle(line.bundleID, version: line.version))
                    Text(line.maskedIdentity).font(.subheadline).foregroundStyle(.secondary)
                }
                Text("已读取：" + result.checkedAt.formatted(date: .abbreviated, time: .shortened))
                    .font(.caption).foregroundStyle(.secondary)
                if result.outcome != .restartRequired && model.canRestoreStock {
                    NavigationLink { RestoreProfileScreen() } label: {
                        Label("恢复原生配置", systemImage: "arrow.uturn.backward")
                    }
                }
            }
            if !model.hasPairing || model.verification?.outcome == .wrongDevice {
                Button("恢复连接") { connection = true }
            }
        } footer: {
            Text("确认结果后才能进行新的安装。如果连接变差，可以使用「恢复原生配置」。")
        }
    }
}

struct StepHeading: View {
    let number: String
    let title: String
    let detail: String
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label { Text(title) } icon: { Text(number).font(.subheadline.bold()) }
                .font(.title3.bold()).accessibilityLabel("第 \(number) 步 · \(title)")
            Text(detail).font(.subheadline).foregroundStyle(.secondary)
        }.padding(.vertical, 6)
    }
}

private func profileTitle(_ identifier: String, version: String) -> String {
    identifier.replacingOccurrences(of: "com.apple.", with: "") + (version.isEmpty ? "" : " · " + version)
}

struct RestoreProfileScreen: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @ViewState<Bool> private var confirm = false
    var body: some View {
        List {
            Section {
                Text("恢复运营商设置").font(.title2.bold())
                Text("iOS 会为该 SIM 选择原生配置。重置后需要重启，并在「安装」页验证。")
            }
            Section("选定的 SIM") {
                if let line = model.selectedLine {
                    ValueRow(title: "线路", value: line.name + " · " + line.maskedIdentity)
                    ValueRow(title: "当前", value: profileTitle(line.bundleID, version: line.version))
                }
                if let stock = model.stockProfile { ValueRow(title: "原生运营商", value: stock.bundleName) }
                else { Text("无法唯一确定原生运营商，重置不可用。").foregroundStyle(.secondary) }
            }
            Section {
                if model.receiptUnreadable { Text("上一次操作状态不可用，已禁止重置。") }
                else if model.receipt != nil && !model.canRestoreStock {
                    Text("请先在对应 SIM 上完成上一次操作，并检查连接。")
                }
                if !model.catalog.isDownloaded {
                    Button(model.downloadCanResume ? "继续下载" : "下载配置包 · 170 MB", action: model.downloadCatalog).disabled(model.busy)
                }
                Button("恢复原生配置", role: .destructive) { confirm = true }
                    .disabled(!model.canRestoreStock)
            } footer: { Text("请打开 LocalDevVPN。重置只会影响指定的 SIM。") }
            CatalogDownloadSection()
            if model.busy && model.downloadProgress == nil { ProgressView(model.status) }
            if !model.downloadRetryAvailable { OperationErrorContent() }
        }.carrierScreen().navigationTitle("恢复配置").navigationBarTitleDisplayMode(.inline)
            .alert("恢复原生配置？", isPresented: $confirm) {
                Button("重置", role: .destructive) { model.restoreStock(); dismiss() }
                Button("取消", role: .cancel) { }
            } message: { Text("\(model.selectedLine?.maskedIdentity ?? "") → \(model.stockProfile?.bundleName ?? ""). 连接可能暂时中断。") }
    }
}

struct ServiceCheckGuide: View {
    var body: some View {
        List {
            Section("配置是否已生效") {
                Text("重启后打开 LocalDevVPN，点「验证安装」。应用会把当前生效的包与同一 SIM 的写入记录对比。")
                Text("普通安装对比包名和版本；恢复原生配置时校验运营商，版本由 iOS 决定。").foregroundStyle(.secondary)
            }
            Section("移动数据") {
                Text("关闭 Wi-Fi 和 LocalDevVPN，选择用于数据的 SIM，然后在 Safari 中打开网页。")
            }
            Section("通话") {
                Text("用选定的 SIM 拨号，检查双向声音。若支持 VoWiFi，请在对应线路设置中打开「Wi-Fi 通话」后试拨。")
                Text("应用无法在这台 iPhone 上自动确认 VoLTE、VoWiFi 或 EVS 编解码。").foregroundStyle(.secondary)
            }
            Section("如果连接变差") {
                Text("在「安装」页选择对应 SIM，打开「恢复原生配置」。重置前请重新打开 Wi-Fi 和 LocalDevVPN。")
            }
        }.carrierScreen().navigationTitle("通信验证").navigationBarTitleDisplayMode(.inline)
    }
}

/// Lightweight public state, separate from profile verification and tied to visibility.
struct ConnectionStatusSection: View {
    @StateObject private var network = LiveNetworkModel()
    @Environment(\.scenePhase) private var scenePhase
    @ViewState<Bool> private var visible = false
    var body: some View {
        Section {
            if let technology = network.radio.dataTechnology {
                ValueRow(title: "数据线路网络", value: technology)
            }
            ValueRow(title: "网络路由", value: network.route)
        } header: { Text("iPhone 当前状态") } footer: {
            Text("路由会计算 VPN，不代表能上网。")
        }
        .onAppear { visible = true; network.start() }
        .onDisappear { visible = false; network.stop() }
        .onChange(of: scenePhase) { _, phase in
            guard visible else { return }
            if phase == .active { network.start() } else { network.stop() }
        }
    }
}
