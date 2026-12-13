import SwiftUI

/// Settings screen for the external device route (10.7.0.1:49152).
///
/// This build is external-loopback-only. The route is provided by an external VPN
/// (LocalDevVPN / Shadowrocket / Surge) that maps 10.7.0.1/32 to the App; the in-app
/// TunnelProv packet-tunnel extension has been removed. Every connection attempt
/// resolves through LoopbackManager.ensureRoute(), which only probes the route and
/// never installs or starts a VPN configuration.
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
                Text("本版本只使用外部回环：先打开 LocalDevVPN，或让代理工具提供 10.7.0.1/32 回环。App 不会启动任何内置 VPN。")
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
                • 本版本已移除内置隧道扩展：免费 Apple ID 签不出 NetworkExtension（packet-tunnel-provider）权限，内置扩展还会抢占 iOS 唯一的 VPN 通道、造成卡顿。
                • 请用外部回环：先打开 LocalDevVPN，或在 Shadowrocket / Surge / Loon 里加入 10.7.0.1/32 回环，App 就走那条路。
                • iOS 同时只允许一条 VPN；本 App 不再安装或启动任何 VPN 配置，不会与你已有的外部 VPN 冲突。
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
