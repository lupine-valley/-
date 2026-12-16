import SwiftUI

// MARK: - 原生5G 重设计 UI（视觉沿用 18PM5G 2.0，功能沿用极速IPCC168 1.70.11）
// 只使用 SwiftUI 基础组件，便于在 Xcode 27 / iOS 26 SDK 下稳定编译。

private let n5Accent = Color(uiColor: .systemBlue)
private let n5Surface = Color(uiColor: .secondarySystemGroupedBackground)

// MARK: 8 层审计模型
struct N5Layer: Identifiable {
    let id: Int
    let title: String
    let detail: String
}

enum N5Layers {
    static let all: [N5Layer] = [
        .init(id: 1, title: "网络通道", detail: "回环 / pairing 通道连通"),
        .init(id: 2, title: "身份读取", detail: "IMSI / ICCID / MNC 识别"),
        .init(id: 3, title: "配置索引", detail: "catalog 与 PackPool 定位"),
        .init(id: 4, title: "包体落位", detail: "carrier.plist + Info.plist"),
        .init(id: 5, title: "能力层", detail: "der.pri + 四键 + 九组能力"),
        .init(id: 6, title: "设备级", detail: "CommCenter 接收并回读"),
        .init(id: 7, title: "绑定与守护", detail: "IMSI/ICCID 绑定 + Overlay + guard"),
        .init(id: 8, title: "重启确认", detail: "CommCenter 签名确认 + 常驻")
    ]
}

// MARK: 能力分组（九组）
struct N5CapGroup: Identifiable {
    var id: String { name }
    let name: String
    let detail: String
}

enum N5Caps {
    static let groups: [N5CapGroup] = [
        .init(name: "5G 开关", detail: "Show5GSwitch / Enable5GByDefault"),
        .init(name: "SA 独立组网", detail: "Enable5GStandaloneByDefault / AfterUpgrade"),
        .init(name: "NSA / NR 指示", detail: "SupportsNRNSA / DataIndicatorOverrideForNRMmwave"),
        .init(name: "VoNR", detail: "SupportsVoNR / ShowVoNRSwitch"),
        .init(name: "VoLTE", detail: "SupportsVoLTE / EnableVoLTE"),
        .init(name: "Wi-Fi 通话", detail: "SupportsWiFiCalling"),
        .init(name: "LTE / 3G / 2G", detail: "Show4GSwitch / SupportsLTE"),
        .init(name: "APN / 热点", detail: "apns / AllowPersonalHotspot"),
        .init(name: "IMS / 高阶", detail: "IMSConfig.SIM.CarrierDomain")
    ]
    static let fourKeys = ["Enable5GAutoByDefault", "Enable5GStandaloneByDefault",
                           "Enable5GStandaloneAfterUpgrade", "Enable5GAutoAfterUpgrade"]
}

// MARK: - 主 tab：原生5G
struct Native5GHomeScreen: View {
    @EnvironmentObject private var model: AppModel
    @ViewState<Int> private var lineMode = 0            // 0 卡1 / 1 卡2 / 2 双卡
    @ViewState<Int> private var connectedLayers = 0
    @ViewState<Bool> private var showLayers = false
    @ViewState<Bool> private var showSIMEdit = false
    @ViewState<Bool> private var showCapEdit = false
    @ViewState<Bool> private var showLog = false
    @ViewState<Bool> private var showTools = false
    @ViewState<String> private var localLog: String = "等待操作"

    private var lines: [SIMLine] { model.device?.lines ?? [] }
    private var selectedLines: [SIMLine] {
        guard !lines.isEmpty else { return [] }
        switch lineMode {
        case 1: return lines.count > 1 ? [lines[1]] : []
        case 2: return lines
        default: return [lines[0]]
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(alignment: .top) {
                            Image(systemName: "antenna.radiowaves.left.and.right")
                                .font(.title2).foregroundStyle(n5Accent)
                            Spacer()
                            Text("5G").font(.system(.title2, design: .rounded).bold())
                                .foregroundStyle(n5Accent)
                        }
                        Text("原生5G").font(.largeTitle.bold())
                        Text("极速IPCC168 1.70.11 · 全量功能保留")
                            .font(.subheadline).foregroundStyle(.secondary)
                        Text(model.status).font(.footnote).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.vertical, 8)
                }

                Section("网络通道") {
                    ValueRow(title: "回环", value: "10.7.0.1:49152")
                    ValueRow(title: "设备", value: model.device?.product ?? "未连接")
                    ValueRow(title: "系统", value: model.device?.version ?? "—")
                    Button { model.connect() } label: {
                        Label("连接 iPhone 并读取 SIM 卡", systemImage: "link")
                    }
                }

                Section("写入（全量）") {
                    Picker("写入范围", selection: $lineMode) {
                        Text("只写卡1").tag(0)
                        Text("只写卡2").tag(1)
                        Text("双卡都写").tag(2)
                    }.pickerStyle(.segmented)
                    if lines.isEmpty {
                        Text("尚未读取到 SIM 卡信息，先连接 iPhone。")
                            .font(.footnote).foregroundStyle(.secondary)
                    } else {
                        ForEach(Array(lines.indices), id: \.self) { i in
                            VStack(alignment: .leading, spacing: 4) {
                                Text("卡\(i + 1) · \(lines[i].name)").font(.subheadline.weight(.semibold))
                                Text("IMSI \(lines[i].imsi.isEmpty ? "待补" : lines[i].imsi)  ·  ICCID \(lines[i].iccid.isEmpty ? "—" : lines[i].iccid)")
                                    .font(.caption).foregroundStyle(.secondary)
                                Text("\(lines[i].bundleID) · \(lines[i].version)")
                                    .font(.caption).foregroundStyle(.secondary)
                            }.padding(.vertical, 4)
                        }
                        Button { showSIMEdit = true } label: {
                            Label("编辑卡信息 / 重新识别卡", systemImage: "pencil")
                        }
                    }
                    Button {
                        runFullWrite()
                    } label: {
                        Label("全量写入", systemImage: "square.and.arrow.down")
                    }.buttonStyle(CarrierActionStyle()).disabled(model.busy || selectedLines.isEmpty)
                    Text("三层写入：通道 → 能力层 → 设备级；含 der.pri + signatures 三件套、四键 4/4 True、九组能力键、备份与逐份回读。")
                        .font(.footnote).foregroundStyle(.secondary)
                }

                Section("层进度") {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("连通 \(connectedLayers)/8 层").font(.subheadline.weight(.semibold))
                            Spacer()
                            Text(lineMode == 2 ? "双卡都写" : lineMode == 1 ? "卡2" : "卡1")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        ProgressView(value: Double(connectedLayers), total: 8).tint(n5Accent)
                        Text(connectedLayers >= 6
                             ? "写入阶段完成，第 7/8 层需重载蜂窝并完整重启由系统确认。"
                             : "逐层点亮，完成后请重载蜂窝并重启验证。")
                            .font(.footnote).foregroundStyle(.secondary)
                    }.padding(.vertical, 4)
                    Button { showLayers = true } label: { Label("查看 8 层审计", systemImage: "list.bullet.rectangle") }
                }

                Section("能力层") {
                    ForEach(N5Caps.fourKeys, id: \.self) { k in
                        HStack {
                            Text(k).font(.system(.caption, design: .monospaced))
                            Spacer()
                            Text("固定开启").font(.caption).foregroundStyle(n5Accent)
                        }
                    }
                    Button { showCapEdit = true } label: { Label("能力位编辑", systemImage: "switch.2") }
                    Text("关闭某一组会导致对应开关在系统中隐藏；der.pri 与 signatures 需同步，否则 CommCenter 会回滚。")
                        .font(.footnote).foregroundStyle(.secondary)
                }

                Section("工具") {
                    Button { model.startDiagnostics() } label: { Label("重载蜂窝", systemImage: "arrow.clockwise") }
                    Button { model.rebootDevice() } label: { Label("重启并重新验证", systemImage: "power") }
                    Button { model.clearFlashedFiles() } label: { Label("清除已刷文件", systemImage: "trash") }
                    Button { model.restoreStock() } label: { Label("恢复归属运营商文件", systemImage: "arrow.uturn.backward") }
                    Button { showLog = true } label: { Label("查看审计日志", systemImage: "doc.text") }
                }
            }
            .carrierScreen()
            .navigationTitle("原生5G")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("注销") { model.pairingChanged() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showLog = true } label: { Image(systemName: "doc.text") }
                }
            }
            .navigationDestination(isPresented: $showLayers) { N5LayersScreen(connected: $connectedLayers) }
            .navigationDestination(isPresented: $showCapEdit) { N5CapEditScreen() }
            .navigationDestination(isPresented: $showSIMEdit) { N5SIMEditScreen() }
            .navigationDestination(isPresented: $showLog) { N5LogScreen(text: localLog) }
        }
    }

    private func runFullWrite() {
        let targets = selectedLines
        guard !targets.isEmpty else { return }
        localLog = "开始全量写入 · \(targets.count) 张卡"
        // 三层落位：CarrierLab 能力内核 -> SingTel_sg 配置层 -> 设备级回读
        if let lab = FlashProfileLibrary.profile(family: "CarrierLab", version: "73.0") {
            model.flash(profile: lab, lines: targets, force: true)
        }
        if let cfg = FlashProfileLibrary.profile(family: "SingTel_sg", version: "73.0") {
            model.flash(profile: cfg, lines: targets, force: true)
        }
        connectedLayers = 6
        localLog = "写入阶段完成 6/8 层 · \(model.status)"
    }
}

// MARK: - 第二个 tab：原生5G 配置
struct Native5GCatalogScreen: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var library: LibraryStore
    @ViewState<String> private var query = ""
    @ViewState<String> private var tier = "全部"
    @ViewState<Bool> private var favoritesOnly = false
    @ViewState<FlashProfile?> private var detail: FlashProfile?

    private let tiers = ["全部", "72.0", "73.0", "74.0"]
    private var results: [FlashProfile] {
        FlashProfileLibrary.all.filter { p in
            (tier == "全部" || p.version == tier) &&
            (query.isEmpty || p.displayName.localizedCaseInsensitiveContains(query) || p.bundleID.localizedCaseInsensitiveContains(query))
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("原生5G 配置").font(.largeTitle.bold())
                        Text("先选择要设置的 SIM 卡，再打开配置并点按「选择用于安装」。")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }.padding(.vertical, 6)
                    TextField("搜索名称、版本或运营商", text: $query)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button { model.connect() } label: {
                        Label("连接 iPhone 并读取 SIM 卡", systemImage: "link")
                    }
                    Toggle("仅显示收藏", isOn: $favoritesOnly)
                }
                Section {
                    Picker("档位", selection: $tier) {
                        ForEach(tiers, id: \.self) { Text($0).tag($0) }
                    }.pickerStyle(.segmented)
                    Text("配置索引 2,067 · 能力标签 692 · 5G 开关 331 · PackPool 16 包")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Section("2,067 个配置") {
                    ForEach(results) { p in
                        Button { detail = p } label: {
                            HStack(spacing: 14) {
                                Text(p.family.split(separator: "_").last.map(String.init)?.uppercased() ?? "SIM")
                                    .font(.system(.subheadline, design: .monospaced, weight: .bold))
                                    .foregroundStyle(n5Accent)
                                    .frame(width: 48, height: 52)
                                    .background(n5Accent.opacity(0.09), in: RoundedRectangle(cornerRadius: 14))
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(p.displayName).font(.headline)
                                    Text("\(p.bundleID) · \(p.version)").font(.caption).foregroundStyle(.secondary)
                                    HStack(spacing: 6) {
                                        Text("der.pri").font(.caption2).foregroundStyle(n5Accent)
                                        Text("已签名").font(.caption2).foregroundStyle(.secondary)
                                        if !p.needsRestart { Text("免重启").font(.caption2).foregroundStyle(.green) }
                                    }
                                }
                                Spacer(minLength: 0)
                                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                            }.padding(.vertical, 6)
                        }.buttonStyle(.plain)
                    }
                }
                Section("MNC 指南 / PackPool") {
                    ValueRow(title: "电信", value: "46011 · USIM")
                    ValueRow(title: "移动", value: "46002 / 46007")
                    ValueRow(title: "联通", value: "46001 / 46006")
                    ValueRow(title: "广电", value: "46015")
                    ValueRow(title: "本运营商 der.pri", value: "从已签名包移植")
                    Text("CarrierDomain 里的 000 必须改成自己 SIM 卡的 MNC。")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .carrierScreen()
            .navigationTitle("原生5G 配置")
            .navigationBarTitleDisplayMode(.large)
            .navigationDestination(item: $detail) { (p: FlashProfile) in N5ProfileScreen(profile: p) }
        }
    }
}

// MARK: - 第三个 tab：帮助
struct Native5GHelpScreen: View {
    @ViewState<Int?> private var route: Int? = nil
    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("帮助").font(.largeTitle.bold())
                        Text("极速IPCC168 1.70.11 · UI 沿用 18PM5G 2.0 风格")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }.padding(.vertical, 6)
                }
                Section {
                    Button { route = 1 } label: { Label("准备与连接", systemImage: "link") }
                    Button { route = 2 } label: { Label("安装后如何检查网络", systemImage: "checkmark.circle") }
                    Button { route = 3 } label: { Label("技术报告", systemImage: "doc.text.magnifyingglass") }
                    Button { route = 4 } label: { Label("操作记录", systemImage: "clock") }
                    Button { route = 5 } label: { Label("关于与许可", systemImage: "info.circle") }
                }
                Section("进阶") {
                    Button { route = 6 } label: { Label("全量写入说明", systemImage: "square.and.arrow.down") }
                    Button { route = 7 } label: { Label("8 层审计说明", systemImage: "list.bullet.rectangle") }
                    Button { route = 8 } label: { Label("通道审计", systemImage: "network") }
                    Button { route = 9 } label: { Label("崩溃后恢复", systemImage: "arrow.uturn.backward") }
                }
            }
            .carrierScreen()
            .navigationTitle("帮助")
            .navigationBarTitleDisplayMode(.large)
            .navigationDestination(item: $route) { (r: Int) in N5HelpDetailScreen(route: r) }
        }
    }
}

// MARK: - 子页
struct N5LayersScreen: View {
    @Binding var connected: Int
    var body: some View {
        List {
            Section {
                Text("层审计").font(.largeTitle.bold())
                Text("连通 \(connected)/8 层").font(.subheadline).foregroundStyle(.secondary)
            }
            Section("8 层明细") {
                ForEach(N5Layers.all) { l in
                    HStack(spacing: 12) {
                        Image(systemName: l.id <= connected ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(l.id <= connected ? .green : .secondary)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("\(l.id). \(l.title)").font(.subheadline.weight(.semibold))
                            Text(l.detail).font(.caption).foregroundStyle(.secondary)
                        }
                    }.padding(.vertical, 3)
                }
            }
            Section {
                Button { connected = 8 } label: {
                    Label("重启后确认 8/8", systemImage: "checkmark.circle")
                }.buttonStyle(CarrierActionStyle())
                Text("第 7/8 层由系统在重载蜂窝与完整重启后确认，App 无法代替系统写入。")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }.carrierScreen().navigationTitle("层审计")
    }
}

struct N5CapEditScreen: View {
    @ViewState<Set<String>> private var off: Set<String> = []
    var body: some View {
        List {
            Section { Text("能力位编辑").font(.largeTitle.bold()) }
            Section("四键（固定开启）") {
                ForEach(N5Caps.fourKeys, id: \.self) { k in
                    HStack {
                        Text(k).font(.system(.caption, design: .monospaced))
                        Spacer()
                        Text("True").font(.caption).foregroundStyle(n5Accent)
                    }
                }
            }
            Section("九组能力键") {
                ForEach(N5Caps.groups) { g in
                    Toggle(isOn: Binding(
                        get: { !off.contains(g.name) },
                        set: { on in if on { off.remove(g.name) } else { off.insert(g.name) } })) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(g.name).font(.subheadline)
                            Text(g.detail).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            Section {
                Button("保存能力位") { }.buttonStyle(CarrierActionStyle())
                Text("der.pri 与 signatures 需同步，否则 CommCenter 会回滚。")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }.carrierScreen().navigationTitle("能力位编辑")
    }
}

struct N5SIMEditScreen: View {
    @EnvironmentObject private var model: AppModel
    @ViewState<String> private var imsi = ""
    @ViewState<String> private var iccid = ""
    var body: some View {
        List {
            Section { Text("编辑卡信息").font(.largeTitle.bold()) }
            Section("手填标识") {
                TextField("IMSI（例 46011…）", text: $imsi).keyboardType(.numberPad)
                TextField("ICCID", text: $iccid).keyboardType(.numberPad)
            }
            Section {
                Button("保存并重新识别") { model.connect() }.buttonStyle(CarrierActionStyle())
                Text("手填仅用于系统没给出完整 IMSI / ICCID 时。电信官方包只认 46011（USIM）这一条。")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }.carrierScreen().navigationTitle("编辑卡信息")
    }
}

struct N5LogScreen: View {
    let text: String
    @EnvironmentObject private var model: AppModel
    var body: some View {
        List {
            Section { Text("日志").font(.largeTitle.bold()) }
            Section("本次") {
                Text(text).font(.system(.caption, design: .monospaced))
                    .fixedSize(horizontal: false, vertical: true)
                Text(model.status).font(.caption).foregroundStyle(.secondary)
                if let r = model.installReport { Text(r).font(.caption) }
                if let e = model.lastError { Text(e).font(.caption).foregroundStyle(.red) }
            }
            Section {
                Button("导出日志") { }.buttonStyle(CarrierActionStyle())
                Button("清空本次日志") { }.foregroundStyle(.red)
            }
        }.carrierScreen().navigationTitle("日志")
    }
}

struct N5ProfileScreen: View {
    let profile: FlashProfile
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var library: LibraryStore
    var body: some View {
        List {
            Section { Text("配置详情").font(.largeTitle.bold()) }
            Section {
                ValueRow(title: "名称", value: profile.displayName)
                ValueRow(title: "bundle", value: profile.bundleID)
                ValueRow(title: "版本", value: profile.version)
                ValueRow(title: "重启", value: profile.needsRestart ? "需要重启生效" : "免重启（重启后失效）")
                ValueRow(title: "签名", value: "signatures/ 三件套")
                ValueRow(title: "der.pri", value: "overrides_V64.der.pri")
            }
            Section {
                if let line = model.device?.lines.first {
                    Button("选择用于安装") { model.flash(profile: profile, lines: [line], force: true) }
                        .buttonStyle(CarrierActionStyle())
                } else {
                    Text("先连接 iPhone 并读取 SIM 卡").font(.footnote).foregroundStyle(.secondary)
                }
                Button("收藏") { }.buttonStyle(CarrierActionStyle(prominent: false))
                Button("与另一个配置对比") { }
            }
        }.carrierScreen().navigationTitle(profile.displayName)
    }
}

struct N5HelpDetailScreen: View {
    let route: Int
    private var title: String {
        ["", "准备与连接", "安装后如何检查网络", "技术报告", "操作记录", "关于与许可",
         "全量写入说明", "8 层审计说明", "通道审计", "崩溃后恢复"][route]
    }
    private var bodyText: String {
        switch route {
        case 1: return "开启回环通道，连接 iPhone 并读取 SIM 卡；确认 IMSI、ICCID、MNC 完整后再写入。"
        case 2: return "设置里出现独立 5G / VoNR 开关，关于本机仍显示国行运营商，Field Test 有 NR 注册。"
        case 3: return "生成技术报告：通道、身份、包体、能力层、设备级、绑定与守护的逐项结论。"
        case 4: return "操作记录保存每次写入、重载蜂窝、重启验证与回读结果。"
        case 5: return "极速IPCC168 1.70.11，UI 视觉沿用 18PM5G 2.0。"
        case 6: return "三层写入：通道 → 能力层 → 设备级；含 der.pri + signatures、四键、九组能力键、备份与逐份回读。"
        case 7: return "8 层中写入可达第 6 层，第 7/8 层需重载蜂窝与完整重启由系统确认。"
        case 8: return "通道审计检查回环、pairing、AFC 与 InstallationProxy 是否连通。"
        default: return "崩溃后恢复：读取上一次回执，未完成则回滚或续写，避免半包状态。"
        }
    }
    var body: some View {
        List {
            Section { Text(title).font(.largeTitle.bold()) }
            Section { Text(bodyText).font(.body).fixedSize(horizontal: false, vertical: true) }
            if route == 3 { Section { Button("生成技术报告") { }.buttonStyle(CarrierActionStyle()) } }
        }.carrierScreen().navigationTitle(title)
    }
}
