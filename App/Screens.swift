import SwiftUI
import UniformTypeIdentifiers

struct ConnectionScreen: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var library: LibraryStore
    @ViewState<Bool> private var importing = false
    @ViewState<String?> private var importError: String? = nil
    private var hasPairing: Bool { model.hasPairing }
    @ViewState<Bool> private var deletingPairing = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 18) {
                        HStack(spacing: 12) {
                            Image(systemName: hasPairing ? "key.fill" : "link")
                                .foregroundStyle(CarrierStyle.accent).font(.title3)
                                .frame(width: 42, height: 42)
                                .background(CarrierStyle.accent.opacity(0.09), in: RoundedRectangle(cornerRadius: 13))
                            VStack(alignment: .leading, spacing: 3) {
                                Text(hasPairing ? "可以连接" : "请连接你的 iPhone").font(.headline)
                                Text(hasPairing ? "Remote Pairing 已保存" : "创建或导入一次密钥")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        if hasPairing {
                            Button {
                                model.connect()
                            } label: {
                                Label("读取 SIM", systemImage: "arrow.triangle.2.circlepath")
                            }.buttonStyle(CarrierActionStyle()).disabled(model.busy)
                        }
                        if hasPairing {
                            DisclosureGroup("连接设置") { pairingButtons }
                        } else { pairingButtons }
                        AutomaticPairingView(coordinator: model.pairing)
                        Divider()
                        if model.busy { ProgressView(model.status).font(.subheadline) }
                        else { Label(model.status, systemImage: "info.circle").font(.footnote).foregroundStyle(.secondary) }
                        OperationErrorContent()
                    }.padding(.vertical, 6)
                } header: {
                    Text("连接")
                } footer: {
                    Text("连接前请打开 Wi-Fi 和 LocalDevVPN。")
                }
                if let device = model.device {
                    Section("设备") {
                        ValueRow(title: "型号", value: device.product)
                        ValueRow(title: "iOS", value: device.version)
                        ValueRow(title: "SIM 已读取", value: String(device.lines.count))
                    }
                }
                ConnectionStatusSection()
                Section {
                    NavigationLink { SetupGuide() } label: { Label("如何准备 iPhone", systemImage: "list.number") }
                    NavigationLink { HistoryScreen() } label: { Label("操作记录", systemImage: "clock") }
                    if hasPairing {
                        Button("从本应用删除配对", role: .destructive) { deletingPairing = true }
                            .disabled(model.busy || model.receipt != nil)
                    }
                }
                if let error = library.errorMessage { Section { Text(error).font(.footnote).foregroundStyle(.red) } }
                CreditsSection()
            }
            .carrierScreen()
            .navigationTitle("连接")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.data], allowsMultipleSelection: false) { result in
                do {
                    guard let url = try result.get().first else { return }
                    let accessible = url.startAccessingSecurityScopedResource()
                    defer { if accessible { url.stopAccessingSecurityScopedResource() } }
                    let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                    guard size <= 2_000_000 else { throw CarrierError.message("配对文件太大。") }
                    try PairingStore.save(Data(contentsOf: url))
                    model.pairingChanged()
                } catch { importError = error.localizedDescription }
            }
            .alert("配对文件", isPresented: Binding(get: { importError != nil }, set: { if !$0 { importError = nil } })) {
                Button("知道了", role: .cancel) { importError = nil }
            } message: { Text(importError ?? "") }
            .alert("删除配对？", isPresented: $deletingPairing) {
                Button("删除", role: .destructive) {
                    do { try PairingStore.delete(); model.pairingChanged() }
                    catch { importError = error.localizedDescription }
                }
                Button("取消", role: .cancel) { }
            } message: { Text("下次连接前需要重新创建或导入配对。") }
        }
    }
    @ViewBuilder private var pairingButtons: some View {
        if PairingSupport.canCreate(onMajorVersion: ProcessInfo.processInfo.operatingSystemVersion.majorVersion) {
            Button(action: model.startAutomaticPairing) {
                Label(hasPairing ? "新建配对" : "在 iPhone 上创建配对", systemImage: "link.badge.plus")
            }.buttonStyle(CarrierActionStyle(prominent: !hasPairing))
                .disabled(model.busy || model.receiptUnreadable)
        } else if !hasPairing {
            Text("iOS 26 请从电脑导入配对文件。").font(.footnote).foregroundStyle(.secondary)
        }
        Button { importing = true } label: {
            Label(hasPairing ? "更换配对文件" : "从「文件」导入", systemImage: "square.and.arrow.down")
        }.buttonStyle(CarrierActionStyle(prominent: !hasPairing && !PairingSupport.canCreate(onMajorVersion: ProcessInfo.processInfo.operatingSystemVersion.majorVersion)))
            .disabled(model.busy || model.receipt != nil)
    }

}

struct AutomaticPairingView: View {
    @ObservedObject var coordinator: PairingCoordinator
    var body: some View {
        if coordinator.running {
            VStack(alignment: .leading, spacing: 12) {
                ProgressView(coordinator.phase).font(.subheadline)
                Text("在 设置 → 隐私与安全性 → 开发者模式 中选择「\(coordinator.hostName)」，并在系统窗口中确认代码。")
                    .font(.footnote).foregroundStyle(.secondary)
                if let pin = coordinator.pin {
                    Text(pin).font(.system(.largeTitle, design: .monospaced).bold()).tracking(6)
                        .accessibilityLabel("配对代码：" + pin.map(String.init).joined(separator: " "))
                    Button("复制代码") {
                        UIPasteboard.general.setItems([["public.utf8-plain-text": pin]], options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(120)])
                    }
                    Text("代码也会显示在系统后台任务卡片上。如果没有卡片，请回到这里复制代码，再到「设置」中输入。")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                if let notice = coordinator.backgroundNotice { Text(notice).font(.footnote).foregroundStyle(.orange) }
                Button("取消配对", role: .cancel) { coordinator.cancel() }
            }.padding(.vertical, 8)
        }
    }
}

struct ProfilesScreen: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var library: LibraryStore
    @ViewState<String> private var query = ""
    @ViewState<Bool> private var onlyFavorites = false
    @AppStorage("profiles.russiaOnly") private var russiaOnly = true
    @AppStorage("profiles.russianOperator") private var operatorID = RussianOperator.all.rawValue
    @AppStorage("profiles.operatorAutomatic") private var automaticOperator = true
    @ViewState<[CarrierProfile]> private var available: [CarrierProfile] = []
    private var selectedOperator: RussianOperator { automaticOperator ? model.inferredOperator ?? .all : RussianOperator(rawValue: operatorID) ?? .all }
    private var filtered: [CarrierProfile] {
        available.filter { profile in
            (!onlyFavorites || library.favorites.contains(profile.identifier)) &&
            (!russiaOnly || model.catalog.research.isCandidate(profile, operator: selectedOperator, hardware: model.device?.hardware)) &&
            ProfileSearch.matches(profile, query: query, research: model.catalog.research)
        }
    }
    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 10) {
                        Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                        TextField("名称、版本或运营商", text: $query)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                            .accessibilityLabel("搜索配置")
                        if !query.isEmpty {
                            Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                                .buttonStyle(.borderless).frame(minWidth: 44, minHeight: 44).accessibilityLabel("清除搜索")
                        }
                    }.frame(minHeight: 44)
                    if !query.isEmpty && russiaOnly {
                        Button("搜索整个目录") { russiaOnly = false; onlyFavorites = false }
                            .font(.subheadline)
                    }
                }
                Section {
                    Text("打开配置查看设置，然后点「选择安装」。")
                        .font(.subheadline).foregroundStyle(.secondary)
                    if let line = model.selectedLine {
                        Label("为 \(line.name) · \(line.maskedIdentity)", systemImage: "simcard").font(.subheadline)
                    } else {
                        Button("连接 iPhone 以按型号匹配") { model.showInstallation() }
                    }
                    NavigationLink { CompareProfilesScreen() } label: { Label("对比两个配置", systemImage: "arrow.left.arrow.right") }
                    Toggle("仅收藏", isOn: $onlyFavorites)
                }
                Section {
                    Toggle("俄罗斯运营商", isOn: $russiaOnly)
                    if russiaOnly {
                        OperatorFilterPicker()
                        Text("按选定运营商筛选。服务能否使用取决于 SIM 和网络。")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    if model.catalog.researchError != nil { Text("配置说明加载失败。").foregroundStyle(.orange) }
                }
                Section("\(filtered.count) 个配置") {
                    ForEach(filtered) { profile in
                        NavigationLink { ProfileDetail(profile: profile) } label: {
                            ProfileCatalogRow(profile: profile,
                                operators: model.catalog.research.rules(for: profile, operator: selectedOperator).first(where: \.candidate)?.operatorNames,
                                favorite: library.favorites.contains(profile.identifier))
                        }
                    }
                    if filtered.isEmpty {
                        if russiaOnly {
                            ContentUnavailableView("没有找到配置", systemImage: "line.3.horizontal.decrease.circle",
                                description: Text("换个关键词，或关闭「俄罗斯运营商」筛选。"))
                        } else { ContentUnavailableView.search(text: query) }
                    }
                }
                CreditsSection()
            }
            .carrierScreen()
            .navigationTitle("配置")
            .scrollDismissesKeyboard(.interactively)
            .task { refresh() }
            .onReceive(model.$device) { _ in DispatchQueue.main.async { refresh() } }
        }
    }
    private func refresh() { available = model.catalog.available(for: model.device) }
}

struct ProfileDetail: View {
    let profile: CarrierProfile
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var library: LibraryStore
    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text(profile.regionLabel).font(.system(.title, design: .monospaced, weight: .bold))
                            .foregroundStyle(CarrierStyle.accent).frame(width: 68, height: 68)
                            .background(CarrierStyle.accent.opacity(0.09), in: RoundedRectangle(cornerRadius: 22))
                        Spacer()
                        Text("v" + profile.version).font(.caption.monospaced().weight(.semibold))
                            .padding(10).background(CarrierStyle.accent.opacity(0.07), in: Capsule())
                    }
                    Text(profile.displayName).font(.system(.largeTitle, design: .rounded, weight: .bold))
                    Text(profile.bundleName).font(.subheadline).foregroundStyle(.secondary)
                }.padding(.vertical, 12)
                LabeledContent("版本", value: profile.version)
                Button { library.toggle(profile) } label: {
                    Label(library.favorites.contains(profile.identifier) ? "取消收藏" : "收藏",
                          systemImage: library.favorites.contains(profile.identifier) ? "star.fill" : "star")
                }.disabled(!library.ready)
            }
            if model.selectedLine != nil {
                Section {
                    NavigationLink { ProfileComparisonScreen(profile: profile) } label: {
                        Label("与当前配置对比", systemImage: "arrow.left.arrow.right")
                    }
                }
            }
            Section {
                NavigationLink { CompareProfilesScreen(first: profile) } label: { Label("与另一个配置对比", systemImage: "square.on.square") }
            }
            ProfileResearchSections(profile: profile)
            if let error = library.errorMessage { Section { Text(error).foregroundStyle(.red) } }
        }
        .carrierScreen()
        .navigationTitle("配置").navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 8) {
                Button {
                    if model.receipt != nil { model.showInstallation() }
                    else { model.choose(profile) }
                } label: {
                    Label(model.receipt == nil ? "选择安装" : "前往当前安装", systemImage: "arrow.right")
                }.buttonStyle(CarrierActionStyle()).disabled(model.busy)
                Text("下一步选择 SIM 并确认").font(.caption).foregroundStyle(.secondary)
            }.padding().background(.regularMaterial)
        }
    }
}

struct HistoryScreen: View {
    @EnvironmentObject private var library: LibraryStore
    var body: some View {
        List {
            Section {
                Picker("SIM", selection: Binding(get: { library.historyFilter ?? "all" }, set: { library.filterHistory($0 == "all" ? nil : $0) })) {
                    Text("全部 SIM").tag("all")
                    ForEach(Array(library.historySIMs.enumerated()), id: \.element.id) { index, sim in
                        Text("\(sim.label) · \(index + 1)").tag(sim.id)
                    }
                    Text("不绑定 SIM").tag("legacy")
                }
            }
            if let error = library.errorMessage { Text(error).foregroundStyle(.red) }
            if library.history.isEmpty { ContentUnavailableView("还没有操作", systemImage: "clock", description: Text("当前筛选没有记录。")) }
            ForEach(library.history) { event in
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(event.title).font(.headline)
                        Text(event.detail).font(.subheadline)
                        Text(event.date, format: .dateTime.day().month().year().hour().minute()).font(.caption).foregroundStyle(.secondary)
                    }
                    if let context = event.context {
                        Text(context.simLabel).font(.subheadline).foregroundStyle(.secondary)
                        ValueRow(title: "原值", value: package(context.previousID, context.previousVersion))
                        ValueRow(title: "目标", value: package(context.targetID, context.targetVersion))
                        if let active = context.activeID { ValueRow(title: "验证时", value: package(active, context.activeVersion ?? "")) }
                    }
                }
            }
        }.carrierScreen().navigationTitle("历史").toolbar(.visible, for: .navigationBar)
    }
    private func package(_ id: String, _ version: String) -> String {
        id.replacingOccurrences(of: "com.apple.", with: "") + (version.isEmpty ? " · 版本由 iOS 决定" : " · " + version)
    }
}

struct GuideScreen: View {
    @EnvironmentObject private var model: AppModel
    @ViewState<String> private var query = ""
    private let entries: [APNEntry] = Bundle.main.url(forResource: "apn", withExtension: "json")
        .flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode([APNEntry].self, from: $0) } ?? []
    var body: some View {
        NavigationStack {
            List {
                Section {
                    NavigationLink { SetupGuide() } label: { Label("准备与连接", systemImage: "link") }
                    NavigationLink { ServiceCheckGuide() } label: { Label("安装后如何验证通信", systemImage: "checklist") }
                    NavigationLink { DiagnosticsScreen(diagnostics: model.diagnostics) } label: { Label("技术报告", systemImage: "doc.text") }
                    NavigationLink { HistoryScreen() } label: { Label("操作记录", systemImage: "clock") }
                    NavigationLink { AboutScreen() } label: { Label("关于应用与许可", systemImage: "info.circle") }
                }
                ForEach(["俄罗斯", "白俄罗斯"], id: \.self) { country in
                    Section(country) {
                        ForEach(entries.filter { $0.country == country && (query.isEmpty || $0.name.localizedStandardContains(query)) }, id: \.name) { entry in
                            NavigationLink(entry.name) {
                                List {
                                    Section("APN 与 MMS") { Text(entry.details).textSelection(.enabled).font(.body.monospaced()) }
                                    Section("在哪里填写") {
                                        Text("设置 → 蜂窝网络 → 对应线路 → 蜂窝数据网络。")
                                        Text("只有运营商包允许手动编辑时该入口才可用。IMS/VoLTE/Wi-Fi 通话的取值由配置包决定。").foregroundStyle(.secondary)
                                    }
                                    Section { Text("最新设置可以咨询运营商。").font(.footnote) }
                                }.carrierScreen().navigationTitle(entry.name)
                            }
                        }
                    }
                }
                CreditsSection()
            }.carrierScreen().navigationTitle("帮助").searchable(text: $query, prompt: "查找运营商")
        }
    }
}

struct SetupGuide: View {
    var body: some View {
        List {
            Section("1 · 准备") {
                Text("应用支持 iOS 26.0 及以上，包括 iOS 27。")
                Text("通过侧载安装 CarrierSelector，安装 LocalDevVPN 并打开 Wi-Fi。")
                Text("在 iOS 27 上打开 LocalDevVPN，点「在 iPhone 上创建配对」。在 设置 → 隐私与安全性 → 开发者模式 中选择 CarrierSelector 服务，输入应用显示的代码。连接校验通过后密钥会自动保存。")
                Text("在 iOS 26 上，用电脑的 idevice_pair 或 iLoader 为这台 iPhone 生成 Remote Pairing 文件，保存到「文件」，再导入应用。iOS 27 同样支持导入。")
                Link("在电脑上获取配对", destination: URL(string: "https://github.com/jkcoxson/idevice_pair")!)
            }
            Section("2 · 连接") {
                Text("在「安装」页导入 Remote Pairing。打开 LocalDevVPN，设备地址 10.7.0.1，允许访问本地网络后点「读取 SIM」。")
                Text("请使用这台 iPhone 自己的 Remote Pairing。").foregroundStyle(.secondary)
            }
            Section("3 · 安装") {
                Text("在「安装」页选择 SIM 并点「选择配置」，在目录中打开配置后点「选择安装」。下载配置包，确认 SIM 与配置，再点「安装配置」。传输过程中不要关闭应用。")
            }
            Section("4 · 验证") {
                Text("手动重启 iPhone。重新打开 LocalDevVPN，进入应用点「验证安装」。")
            }
            Section("恢复配置") {
                Text("在「安装」页选择 SIM 后点「恢复原生配置」。需要 LocalDevVPN、Remote Pairing 和已下载的目录。写入后重启 iPhone、打开 VPN，再点「验证安装」。")
                Text("如果无法确定 SIM 的原生运营商，重置不可用。")
            }
        }.carrierScreen().navigationTitle("准备中").navigationBarTitleDisplayMode(.inline).toolbar(.visible, for: .navigationBar)
    }
}

struct AboutScreen: View {
    var body: some View {
        List {
            Section("CarrierSelector · \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—")") {
                Text("通过 LocalDevVPN 选择、安装并验证运营商配置。")
            }
            Section("许可") {
                ForEach(["CarrierSelector", "idevice", "ZIPFoundation", "CarrierSIM"], id: \.self) { name in
                    NavigationLink(name) {
                        ScrollView {
                            Text(Bundle.main.url(forResource: name + "-LICENSE", withExtension: "txt")
                                .flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? "许可不可用")
                            .font(.footnote.monospaced()).textSelection(.enabled).padding()
                        }.navigationTitle(name)
                    }
                }
                Text("运营商包的权利归 Apple 所有，需从原始项目目录单独下载。").font(.footnote)
            }
            CreditsSection()
        }.carrierScreen().navigationTitle("关于应用")
    }
}
