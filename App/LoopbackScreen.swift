import SwiftUI

/// First step on the install screen: bring the loopback tunnel up.
///
/// The transport connects to 10.7.0.1:49152 with no fallback. When the tunnel is down the
/// app sits on "connecting" forever, which is what users reported. So the switch lives
/// above everything else and every connect attempt goes through the same manager.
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
                            Text("第一步 · 回环 VPN").font(.headline)
                            Text(loopback.statusText).font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    Toggle("回环隧道", isOn: tunnelBinding)
                        .disabled(loopback.busy)
                    if loopback.isTransitioning || loopback.busy {
                        ProgressView().tint(CarrierStyle.accent)
                    }
                    if let error = loopback.lastError, !error.isEmpty {
                        Text(error).font(.caption).foregroundStyle(.red)
                    }
                }
                .padding(.vertical, 4)
            } footer: {
                Text("隧道只在 10.7.0.1/32 这一条路由上反射数据包，不会接管其它流量。没有它，读取 SIM 会一直停在“正在连接”。")
            }

            Section("隧道参数") {
                ValueRow(title: "接口地址", value: LoopbackManager.iface + "/32")
                ValueRow(title: "对端地址", value: LoopbackManager.peer + "/32")
                ValueRow(title: "设备端口", value: String(LoopbackManager.devicePort))
                ValueRow(title: "扩展标识", value: LoopbackManager.providerBundleIdentifier)
            }

            Section {
                Button {
                    Task { await loopback.probe() }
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

                Button {
                    Task { await loopback.reinstall() }
                } label: {
                    Label("重装隧道配置", systemImage: "arrow.clockwise")
                }
                .disabled(loopback.busy)

                if let url = URL(string: "App-Prefs:root=General&path=VPN") {
                    Link(destination: url) {
                        Label("打开系统 VPN 设置", systemImage: "gear")
                    }
                }
            } header: {
                Text("诊断")
            } footer: {
                Text("连通性检测只是向设备端口做一次 TCP 握手，不发送任何配对数据。")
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
                • 隧道由本 App 自带的 TunnelProv 扩展提供，不再需要外装 LocalDevVPN。
                • 扩展签名必须带 NetworkExtension（packet-tunnel-provider）权限，普通免费 Apple ID 签不出来。
                • 如果开关打开后状态仍是“未开启”，先看系统设置里那条 VPN 配置是否被允许。
                """)
                .font(.footnote)
                .foregroundStyle(.secondary)
            }
        }
        .carrierScreen()
        .navigationTitle("回环 VPN")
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

/// Compact version of the same switch, shown as step 1 on the install screen.
struct LoopbackStepCard: View {
    @ObservedObject private var loopback = LoopbackManager.shared

    var body: some View {
        Section {
            StepHeading(number: "1", title: "开启回环 VPN",
                        detail: "隧道起来之后，下面的连接才能真正到达 10.7.0.1。")
            HStack {
                Image(systemName: loopback.statusSymbol)
                    .foregroundStyle(loopback.isConnected ? .green : .secondary)
                Text(loopback.statusText).font(.subheadline)
                Spacer()
                Toggle("", isOn: Binding(
                    get: { loopback.isConnected },
                    set: { wantsOn in
                        Task {
                            if wantsOn { _ = await loopback.ensureStarted() } else { loopback.stop() }
                        }
                    }
                ))
                .labelsHidden()
                .disabled(loopback.busy)
            }
            NavigationLink {
                LoopbackScreen()
            } label: {
                Label("回环设置与诊断", systemImage: "shield.lefthalf.filled")
            }
            if let error = loopback.lastError, !error.isEmpty {
                Text(error).font(.caption).foregroundStyle(.red)
            }
        } footer: {
            Text("和「连接 iPhone」是同一个开关：打开后连接、读取 SIM、安装配置都会先确认隧道在线。")
        }
        .task {
            await loopback.refresh()
        }
    }
}
