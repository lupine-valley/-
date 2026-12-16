import SwiftUI

/// Settings screen for the device route (10.7.0.1:49152).
///
/// Two modes are available: an external VPN (LocalDevVPN / Shadowrocket / Surge) or
/// the App's own TunnelProv packet-tunnel extension. Every connection attempt resolves
/// through LoopbackManager.ensureRoute(), which dispatches on the selected mode.
struct LoopbackScreen: View {
    @ObservedObject private var loopback = LoopbackManager.shared

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 12) {
                        Image(systemName: loopback.statusSymbol)
                            .font(.title2)
                            .foregroundStyle(loopback.isConnected ? Color.green : CarrierStyle.accent)
                            .frame(width: 46, height: 46)
                            .background((loopback.isConnected ? Color.green : CarrierStyle.accent).opacity(0.10),
                                        in: RoundedRectangle(cornerRadius: 14))
                        VStack(alignment: .leading, spacing: 3) {
                            Text("回环 VPN").font(.headline)
                            Text(loopback.statusText).font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    HStack {
                        Text("当前生效").font(.subheadline).foregroundStyle(.secondary)
                        Spacer()
                        Text(loopback.activeRoute).font(.subheadline.weight(.semibold))
                    }
                    if loopback.isTransitioning || loopback.busy {
                        ProgressView().tint(CarrierStyle.accent)
                    }
                    if let error = loopback.lastError, !error.isEmpty {
                        Text(error).font(.caption).foregroundStyle(.red)
                    }
                }
                .padding(.vertical, 4)
            } footer: {
                Text(loopback.mode.detail)
            }

            Section {
                Picker("回环方式", selection: $loopback.mode) {
                    ForEach(TunnelMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                Text(loopback.mode.detail).font(.footnote).foregroundStyle(.secondary)
            } header: {
                Text("回环方式")
            } footer: {
                Text("默认「外部回环」，不占用 iOS 唯一的 VPN 通道。切换到「内置回环」会由本 App 启动自带隧道，无需外部工具。")
            }

            if loopback.mode == .builtin {
                Section {
                    Button {
                        Task { await loopback.reinstall() }
                    } label: {
                        Label("重建内置隧道配置", systemImage: "arrow.clockwise")
                    }
                    .disabled(loopback.busy)
                    Button(role: .destructive) {
                        loopback.stop()
                    } label: {
                        Label("关闭内置隧道", systemImage: "xmark.shield")
                    }
                } header: {
                    Text("内置隧道")
                } footer: {
                    Text("首次启动会向系统添加一条 VPN 配置并请求授权，请在弹窗中允许。若提示「未能启动」，说明当前签名证书缺少 NetworkExtension 权限，请切回外部回环。")
                }
            }

            Section("隧道参数") {
                ValueRow(title: "接口地址", value: LoopbackManager.iface + "/32")
                ValueRow(title: "对端地址", value: LoopbackManager.peer + "/32")
                ValueRow(title: "设备端口", value: String(LoopbackManager.devicePort))
            }

            Section {
                Button {
                    Task {
                        await loopback.ensureRoute()
                        await loopback.probe()
                    }
                } label: {
                    if loopback.probing {
                        ProgressView("检测中…")
                    } else {
                        Label("连通性检测", systemImage: "waveform.path.ecg")
                    }
                }
                .disabled(loopback.probing)

                if let result = loopback.probeResult {
                    Text(result).font(.subheadline).foregroundStyle(.secondary)
                }

                if let url = URL(string: "App-Prefs:root=General&path=VPN") {
                    Link(destination: url) {
                        Label("打开系统 VPN 设置", systemImage: "gear")
                    }
                }
            } header: {
                Text("诊断")
            } footer: {
                Text("连通性检测只是向设备端口做一次 TCP 握手，不发送任何配对数据，也不改动你的 VPN 配置。")
            }

            Section("说明") {
                Text("""
                • 内置回环：由本 App 自带的隧道扩展反射 10.7.0.1/32，装了直接用、无需外部 VPN 工具；需要签名证书带 NetworkExtension（packet-tunnel-provider）权限（如巨魔/企业证书），免费 Apple ID 可能起不来。
                • 外部回环：先打开 LocalDevVPN，或在 Shadowrocket / Surge / Loon 里加入 10.7.0.1/32 回环，App 就走那条路。
                • iOS 同时只允许一条 VPN，两种方式二选一；切回外部回环时本 App 会主动释放内置隧道占用的通道。
                """)
                .font(.footnote)
                .foregroundStyle(.secondary)
            }
        }
        .carrierScreen()
        .navigationTitle("回环与隧道")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            // Poll so the route status stays current without trusting notifications alone.
            while !Task.isCancelled {
                await loopback.refresh()
                try? await Task.sleep(nanoseconds: 2_000_000_000)
            }
        }
    }
}
