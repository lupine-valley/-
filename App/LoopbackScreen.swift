import SwiftUI

/// Optional settings screen for the device route (10.7.0.1:49152).
///
/// The route can come from the in-app TunnelProv extension or from an external VPN
/// (LocalDevVPN / Shadowrocket / Surge). iOS permits only one VPN at a time, so the user
/// picks a mode: auto (reuse whatever is up), builtin-only, or external-only. Every
/// connection attempt resolves through LoopbackManager.ensureRoute().
struct LoopbackScreen: View {
    @ObservedObject private var loopback = LoopbackManager.shared

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 12) {
                        Image(systemName: loopback.statusSymbol)
                            .font(.title2)
                            .foregroundStyle(loopback.isConnected ? .green : CarrierStyle.accent)
                            .frame(width: 46, height: 46)
                            .background((loopback.isConnected ? Color.green : CarrierStyle.accent).opacity(0.10),
                                        in: RoundedRectangle(cornerRadius: 14))
                        VStack(alignment: .leading, spacing: 3) {
                            Text("回环 VPN").font(.headline)
                            Text(loopback.statusText).font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    Picker("隧道来源", selection: $loopback.mode) {
                        ForEach(TunnelMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    Text(loopback.mode.detail)
                        .font(.caption).foregroundStyle(.secondary)
                    HStack {
                        Text("当前生效").font(.subheadline).foregroundStyle(.secondary)
                        Spacer()
                        Text(loopback.activeRoute).font(.subheadline.weight(.semibold))
                    }
                    if loopback.mode != .external {
                        Toggle("内置隧道", isOn: tunnelBinding)
                            .disabled(loopback.busy)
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
                Text("自动：先复用已连通的隧道，连不上再启动内置扩展。外部：完全不碰内置隧道，用你已连好的 LocalDevVPN 等工具。iOS 同时只允许一条 VPN，两者不能并存。")
            }

            Section("隧道参数") {
                ValueRow(title: "接口地址", value: LoopbackManager.iface + "/32")
                ValueRow(title: "对端地址", value: LoopbackManager.peer + "/32")
                ValueRow(title: "设备端口", value: String(LoopbackManager.devicePort))
                ValueRow(title: "扩展标识", value: LoopbackManager.providerBundleIdentifier)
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

                if loopback.mode != .external {
                    Button {
                        Task { await loopback.reinstall() }
                    } label: {
                        Label("重装内置隧道配置", systemImage: "arrow.clockwise")
                    }
                    .disabled(loopback.busy)
                }

                if let url = URL(string: "App-Prefs:root=General&path=VPN") {
                    Link(destination: url) {
                        Label("打开系统 VPN 设置", systemImage: "gear")
                    }
                }
            } header: {
                Text("诊断")
            } footer: {
                Text("连通性检测只是向设备端口做一次 TCP 握手，不发送任何配对数据。它会先按你选的模式确保路由可用。")
            }

            Section {
                NavigationLink {
                    Carrier5GScreen()
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Label("5G 配置重载", systemImage: "antenna.radiowaves.left.and.right")
                            .font(.headline)
                        Text("写入运营商覆盖包，让基带按新的能力位重读配置")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text("运营商配置")
            } footer: {
                Text("这一步和回环是两条线：回环负责让 App 连上设备，5G 配置负责让基带换一套运营商参数。")
            }

            Section("说明") {
                Text("""
                • 内置隧道由本 App 的 TunnelProv 扩展提供，签名必须带 NetworkExtension（packet-tunnel-provider）权限，普通免费 Apple ID 签不出来。
                • 内置签名失败时，切到「外部」模式：先打开 LocalDevVPN，或在 Shadowrocket / Surge / Loon 里加入 10.7.0.1/32 回环，App 就走那条路，不会再尝试拉起内置扩展。
                • 「自动」模式先探测已有隧道，探测不到才启动内置扩展；这是默认选项。
                • iOS 同时只允许一条 VPN，内置与外部不能同时连。
                """)
                .font(.footnote)
                .foregroundStyle(.secondary)
            }
        }
        .carrierScreen()
        .navigationTitle("回环与隧道")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            // Poll instead of trusting notifications alone: the status of a freshly saved
            // profile only settles a moment after the profile is installed.
            while !Task.isCancelled {
                await loopback.refresh()
                try? await Task.sleep(nanoseconds: 2_000_000_000)
            }
        }
    }

    private var tunnelBinding: Binding<Bool> {
        Binding(
            get: { loopback.isConnected },
            set: { wantsOn in
                Task {
                    if wantsOn {
                        _ = await loopback.ensureStarted()
                    } else {
                        loopback.stop()
                    }
                }
            }
        )
    }
}
