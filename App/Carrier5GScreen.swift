import SwiftUI

/// 5G configuration reload.
///
/// This screen only stages files: it hands a rewritten copy of the stock carrier bundle
/// to the overlay directory and asks CommCenter to re-read. Whether the baseband actually
/// applies it is decided by iOS on the next boot, which is why the flow always ends with
/// "reboot and read the bundle version back" instead of claiming success here.
struct Carrier5GScreen: View {
    @ObservedObject private var store = CarrierBundleStore.shared

    @State private var selectedBundle = ""
    @State private var onlyExistingKeys = true
    @State private var enabledKeys: Set<String> = []
    @State private var customText = ""
    @State private var settings: [String: Any] = [:]
    @State private var message: String?
    @State private var messageIsError = false
    @State private var confirmApply = false
    @State private var confirmRemove = false
    @State private var restoreCandidate: CarrierBundleStore.BackupRecord?
    @State private var working = false

    var body: some View {
        List {
            authorisationSection
            if store.authorized {
                targetSection
                keysSection
                customSection
                actionSection
                backupSection
            }
            notesSection
        }
        .carrierScreen()
        .navigationTitle("5G 配置重载")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if !store.authorized { await store.authorize() }
            store.refresh()
            if selectedBundle.isEmpty {
                selectedBundle = store.overlayEntries.first ?? store.stockBundles.first ?? ""
            }
            loadSettings()
        }
        .onChange(of: selectedBundle) { _, _ in loadSettings() }
        .alert("写入运营商覆盖包？", isPresented: $confirmApply) {
            Button("写入", role: .destructive) { apply() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("会先把现有覆盖目录备份进 App 沙盒，再写入 \(selectedBundle)。写入后需要重启 iPhone 才会真正生效，期间可能短暂失去信号。")
        }
        .alert("移除这个覆盖包？", isPresented: $confirmRemove) {
            Button("移除", role: .destructive) { removeOverlay() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("移除后 iOS 会回到系统自带的运营商包。建议先备份。")
        }
        .alert("还原这份备份？", isPresented: Binding(
            get: { restoreCandidate != nil },
            set: { if !$0 { restoreCandidate = nil } }
        )) {
            Button("还原", role: .destructive) {
                if let record = restoreCandidate { restore(record) }
                restoreCandidate = nil
            }
            Button("取消", role: .cancel) { restoreCandidate = nil }
        } message: {
            Text("会用备份里的文件覆盖当前覆盖目录中的同名包。")
        }
    }

    // MARK: - Sections

    private var authorisationSection: some View {
        Section {
            HStack(spacing: 12) {
                Image(systemName: store.writable ? "lock.open.fill" : "lock.fill")
                    .foregroundStyle(store.writable ? .green : .secondary)
                VStack(alignment: .leading, spacing: 3) {
                    Text(store.statusLine).font(.subheadline.weight(.semibold))
                    Text(store.writable ? "可以写入覆盖目录" : "只能读，或完全没拿到权限")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Button {
                Task {
                    working = true
                    await store.authorize()
                    store.refresh()
                    if selectedBundle.isEmpty {
                        selectedBundle = store.overlayEntries.first ?? store.stockBundles.first ?? ""
                    }
                    loadSettings()
                    working = false
                }
            } label: {
                if working { ProgressView("授权中…") } else { Label("获取目录权限", systemImage: "key.horizontal") }
            }
            .disabled(working)

            if !store.logs.isEmpty {
                DisclosureGroup("授权过程") {
                    ForEach(Array(store.logs.enumerated()), id: \.offset) { _, line in
                        Text(line).font(.caption2.monospaced()).foregroundStyle(.secondary)
                    }
                }
            }
        } header: {
            Text("第一步 · 拿到运营商目录")
        } footer: {
            Text("覆盖目录 /private/var/mobile/Library/Carrier Bundles/Overlay 不在本 App 的沙盒里，必须先通过沙盒逃逸拿到作用域，才能像普通文件一样读写。")
        }
    }

    private var targetSection: some View {
        Section {
            if store.stockBundles.isEmpty {
                Text("没有读到系统运营商包。可能是目录权限没拿到，先回去点一次“获取目录权限”。")
                    .font(.subheadline).foregroundStyle(.secondary)
            } else {
                Picker("目标运营商包", selection: $selectedBundle) {
                    ForEach(store.stockBundles, id: \.self) { name in
                        Text(name.replacingOccurrences(of: ".bundle", with: "")).tag(name)
                    }
                }
                if !store.overlayEntries.isEmpty {
                    ValueRow(title: "覆盖目录现有", value: "\(store.overlayEntries.count) 个")
                }
                if !settings.isEmpty {
                    let existing = Carrier5GProfile.existingKeys(in: settings)
                    let missing = Carrier5GProfile.missingKeys(in: settings)
                    ValueRow(title: "包内 5G 键", value: "\(existing.count) 个")
                    if !missing.isEmpty {
                        Text("缺少：" + missing.map(\.key).joined(separator: "、"))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                } else {
                    Text("读不到这个包的 carrier.plist").font(.caption).foregroundStyle(.secondary)
                }
            }
        } header: {
            Text("第二步 · 选运营商包")
        } footer: {
            Text("写入时会把系统包整份复制到覆盖目录，再改其中的 5G 键，其余字段原样保留。")
        }
    }

    private var keysSection: some View {
        Section {
            Toggle("只改包里已有的键", isOn: $onlyExistingKeys)
            ForEach(visibleSpecs) { spec in
                Toggle(isOn: Binding(
                    get: { enabledKeys.contains(spec.key) },
                    set: { on in
                        if on { enabledKeys.insert(spec.key) } else { enabledKeys.remove(spec.key) }
                    }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(spec.title)
                        Text(spec.key).font(.caption2.monospaced()).foregroundStyle(.secondary)
                        Text(spec.detail).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            if visibleSpecs.isEmpty {
                Text("这个包里一个已知的 5G 键都没有。换成“只改已有的键 = 关”可以强行写入，但不保证基带接受。")
                    .font(.caption).foregroundStyle(.secondary)
            }
        } header: {
            Text("第三步 · 5G 开关")
        }
    }

    private var customSection: some View {
        Section {
            TextEditor(text: $customText)
                .font(.system(.caption, design: .monospaced))
                .frame(minHeight: 90)
            if !customIssues.isEmpty {
                ForEach(customIssues) { issue in
                    Text("\(issue.line)：\(issue.message)").font(.caption2).foregroundStyle(.red)
                }
            }
            Button("填入常用键模板") {
                customText = Carrier5GProfile.candidates
                    .prefix(3)
                    .map { "\($0.key) = true" }
                    .joined(separator: "\n")
            }
            .font(.caption)
        } header: {
            Text("第四步 · 自定义键值（可选）")
        } footer: {
            Text("一行一个 Key = Value。true/false 会自动识别成布尔，数字识别成整数，其余按字符串写入。")
        }
    }

    private var actionSection: some View {
        Section {
            Button {
                confirmApply = true
            } label: {
                Label("备份并写入覆盖包", systemImage: "square.and.arrow.down.on.square")
            }
            .disabled(store.busy || !store.writable || selectedBundle.isEmpty)

            Button {
                let sent = store.requestReload()
                message = sent.isEmpty
                    ? "没有可用的重载通知，直接重启 iPhone。"
                    : "已发出 \(sent.count) 个重载通知。真正生效请重启 iPhone 后回读版本。"
                messageIsError = false
            } label: {
                Label("请求 CommCenter 重载", systemImage: "arrow.triangle.2.circlepath")
            }

            Button {
                _ = try? store.backupOverlay()
                message = "已备份当前的覆盖目录。"
                messageIsError = false
            } label: {
                Label("只备份，不改动", systemImage: "externaldrive.badge.timemachine")
            }
            .disabled(!store.writable)

            if store.overlayEntries.contains(selectedBundle) {
                Button(role: .destructive) {
                    confirmRemove = true
                } label: {
                    Label("移除这个覆盖包", systemImage: "trash")
                }
                .disabled(!store.writable)
            }

            if let message {
                Text(message).font(.subheadline)
                    .foregroundStyle(messageIsError ? .red : .secondary)
            }
        } header: {
            Text("第五步 · 写入")
        } footer: {
            Text("写入前会自动备份一次，所以这里不需要你手动先备份。备份放在 App 沙盒里，卸载 App 会一起删掉。")
        }
    }

    private var backupSection: some View {
        Section {
            if store.backups.isEmpty {
                Text("还没有备份").font(.caption).foregroundStyle(.secondary)
            }
            ForEach(store.backups) { record in
                Button {
                    restoreCandidate = record
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(record.createdAt.formatted(date: .abbreviated, time: .shortened))
                            .font(.subheadline.weight(.semibold))
                        Text(record.bundleNames.isEmpty ? "空备份" : record.bundleNames.joined(separator: "、"))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                .disabled(!store.writable)
            }
        } header: {
            Text("备份与回滚")
        }
    }

    private var notesSection: some View {
        Section {
            Text("""
            • 这一层改的是 carrier bundle，不是基带固件：iOS 重启后读覆盖包，基带按新参数重新注册网络。
            • 广播级 5G 能力最终由运营商、SIM 与所在小区的配置共同决定。改包能让系统显示并允许协商 NR，但小区没开 SA 时一样上不去。
            • 改错可能掉网、掉 IMS。备份能回滚，但前提是 App 不被卸载。
            • 沙盒权限这一步依赖 hotd0g（GPL-3.0）。它覆盖 iOS 15.0–27.3 RC，苹果修补后这条路会失效。
            • 写入用到的目录权限只在本进程有效，每次冷启动都要重新授权。
            """)
            .font(.footnote)
            .foregroundStyle(.secondary)
        } header: {
            Text("要提前知道的事")
        }
    }

    // MARK: - Derived

    private var visibleSpecs: [Carrier5GProfile.KeySpec] {
        onlyExistingKeys
            ? Carrier5GProfile.existingKeys(in: settings)
            : Carrier5GProfile.candidates
    }

    private var customIssues: [Carrier5GProfile.Issue] {
        Carrier5GProfile.parseOverrides(customText).issues
    }

    // MARK: - Actions

    private func loadSettings() {
        guard !selectedBundle.isEmpty else {
            settings = [:]
            enabledKeys = []
            return
        }
        settings = store.carrierSettings(for: selectedBundle)
        // Seed the switches from the bundle's current values, so "no change" is the default.
        var on: Set<String> = []
        for spec in Carrier5GProfile.candidates {
            if let value = settings[spec.key] as? Bool, value { on.insert(spec.key) }
        }
        enabledKeys = on
    }

    private func apply() {
        working = true
        defer { working = false }
        do {
            var keys: [String: Any] = [:]
            for spec in visibleSpecs {
                keys[spec.key] = enabledKeys.contains(spec.key)
            }
            let parsed = Carrier5GProfile.parseOverrides(customText)
            for (key, value) in parsed.values { keys[key] = value }

            if !store.overlayEntries.isEmpty {
                _ = try store.backupOverlay()
            }
            try store.install(.init(stockBundle: selectedBundle, keys: keys, alsoWriteTopLevel: true))
            let sent = store.requestReload()
            message = "已写入 \(keys.count) 个键到 \(selectedBundle)，发出 \(sent.count) 个重载通知。重启 iPhone 后再读一次当前配置确认。"
            messageIsError = false
        } catch {
            message = error.localizedDescription
            messageIsError = true
        }
    }

    private func removeOverlay() {
        do {
            _ = try store.backupOverlay()
            try store.removeOverlay(named: selectedBundle)
            let sent = store.requestReload()
            message = "已移除 \(selectedBundle)，发出 \(sent.count) 个重载通知。"
            messageIsError = false
        } catch {
            message = error.localizedDescription
            messageIsError = true
        }
    }

    private func restore(_ record: CarrierBundleStore.BackupRecord) {
        do {
            try store.restore(record)
            let sent = store.requestReload()
            message = "已还原备份，发出 \(sent.count) 个重载通知。"
            messageIsError = false
        } catch {
            message = error.localizedDescription
            messageIsError = true
        }
    }
}
