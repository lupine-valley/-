import SwiftUI

struct CurrentProfileScreen: View {
    @EnvironmentObject private var model: AppModel
    var body: some View {
        List {
            if let line = model.selectedLine {
                let exact = ProfileCatalogLookup.exact(identifier: line.bundleID, version: line.version, device: model.device, profiles: model.catalog.profiles)
                let versions = ProfileCatalogLookup.versions(identifier: line.bundleID, device: model.device, profiles: model.catalog.profiles)
                Section("在 \(line.maskedIdentity) 上生效") {
                    ValueRow(title: "配置包", value: line.bundleID.replacingOccurrences(of: "com.apple.", with: ""))
                    ValueRow(title: "版本", value: line.version)
                    if let profile = exact.first {
                        NavigationLink("打开配置设置") { ProfileDetail(profile: profile) }
                    } else {
                        Text("目录中没有这个版本，其他版本的设置可能不同。").foregroundStyle(.secondary)
                    }
                }
                Section("目录中的版本") {
                    ForEach(versions) { profile in
                        NavigationLink { ProfileDetail(profile: profile) } label: {
                            HStack {
                                Text(profile.version)
                                if profile.version == line.version { Label("生效中", systemImage: "checkmark").font(.caption).foregroundStyle(.secondary) }
                            }
                        }
                    }
                    if versions.isEmpty { Text("没有找到该 iPhone 型号的版本。").foregroundStyle(.secondary) }
                }
            } else {
                ContentUnavailableView("选择 SIM", systemImage: "simcard", description: Text("请先读取 iPhone 数据并选择线路。"))
            }
        }.carrierScreen().navigationTitle("当前配置").navigationBarTitleDisplayMode(.inline)
    }
}

struct CompareProfilesScreen: View {
    @EnvironmentObject private var model: AppModel
    @ViewState<CarrierProfile?> private var first: CarrierProfile?
    @ViewState<CarrierProfile?> private var second: CarrierProfile?
    @ViewState<Int?> private var choosing: Int?
    init(first: CarrierProfile? = nil) { _first = ViewState(initialValue: first) }
    var body: some View {
        List {
            Section {
                Button { choosing = 1 } label: { choice("第一个配置", profile: first) }
                Button { choosing = 2 } label: { choice("第二个配置", profile: second) }
                if first != nil && second != nil {
                    Button("交换") { let old = first; first = second; second = old }
                }
            } footer: {
                Text(model.device == nil ? "未连接时对比包的所有变体，主板之间的差异会单独标注。" : "对比的是已连接 iPhone 的设置。")
            }
            if let first, let second {
                let comparison = ProfileComparison(first: first, second: second, device: model.device,
                    profiles: model.catalog.profiles, research: model.catalog.research)
                ComparisonSections(comparison: comparison, firstLabel: "第一个", secondLabel: "第二个")
            }
        }.carrierScreen().navigationTitle("对比配置").navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: Binding(get: { choosing != nil }, set: { if !$0 { choosing = nil } })) {
            ProfileChooser { profile in
                if choosing == 1 { first = profile } else { second = profile }
                choosing = nil
            }
        }
    }
    private func choice(_ title: String, profile: CarrierProfile?) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.headline)
            Text(profile.map { $0.bundleName + " · " + $0.version } ?? "从目录选择")
                .font(.subheadline).foregroundStyle(.secondary)
        }.padding(.vertical, 4)
    }
}

private struct ProfileChooser: View {
    let select: (CarrierProfile) -> Void
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @ViewState<String> private var query = ""
    @ViewState<[CarrierProfile]> private var profiles = []
    var body: some View {
        NavigationStack {
            List {
                ForEach(profiles.filter { ProfileSearch.matches($0, query: query, research: model.catalog.research) }) { profile in
                    Button { select(profile) } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(profile.displayName).foregroundStyle(.primary)
                            Text(profile.bundleName + " · " + profile.version).font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                }
            }.carrierScreen().navigationTitle("选择配置")
                .searchable(text: $query, prompt: "名称、版本或运营商")
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } } }
                .task { profiles = model.catalog.available(for: model.device) }
        }
    }
}

struct OperatorFilterPicker: View {
    @EnvironmentObject private var model: AppModel
    @AppStorage("profiles.russianOperator") private var manual = RussianOperator.all.rawValue
    @AppStorage("profiles.operatorAutomatic") private var automatic = true
    var body: some View {
        Picker("运营商", selection: Binding(get: { automatic ? "automatic" : manual }, set: { value in
            automatic = value == "automatic"
            if !automatic { manual = value }
        })) {
            Text(model.inferredOperator.map { "按 SIM：" + $0.title } ?? "按 SIM：未确定").tag("automatic")
            ForEach(RussianOperator.allCases) { Text($0.title).tag($0.rawValue) }
        }
        if automatic && model.inferredOperator == nil {
            Text("显示俄罗斯全部运营商，也可以手动选择。").font(.footnote).foregroundStyle(.secondary)
        }
    }
}
