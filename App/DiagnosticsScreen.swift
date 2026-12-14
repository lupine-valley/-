import SwiftUI

struct DiagnosticsScreen: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject var diagnostics: DiagnosticsModel
    @StateObject private var network = LiveNetworkModel()
    @StateObject private var direct = DirectTelephonyModel()
    @ViewState<Bool> private var visible = false
    @ViewState<DiagnosticMode> private var selectedMode = .registration
    private let registration: [DiagnosticMetric] = [.registration, .network, .roaming, .imsVoice, .imsWiFi, .imsServices]
    private let radio: [DiagnosticMetric] = [.rsrp, .sinr]
    private let service: [DiagnosticMetric] = [.volteCapability, .vowifiCapability, .vonrCapability, .saSetting, .epdg, .ikeState, .ikeError]
    private let call: [DiagnosticMetric] = [.callNetwork, .sdpCodec]
    private var measuredSlots: [String] { diagnostics.slots.filter { slot in diagnostics.readings.values.contains { $0.slot == slot } } }

    var body: some View {
        Group {
            List {
                Section {
                    ValueRow(title: "数据线路", value: network.radio.dataTechnology ?? "iOS 未提供网络类型")
                    if !network.radio.otherTechnologies.isEmpty {
                        ValueRow(title: "其他蜂窝线路", value: network.radio.otherTechnologies.joined(separator: ", "))
                    }
                    ValueRow(title: "网络路由", value: network.route)
                } header: { Text("iPhone 当前状态") } footer: {
                    Text("iOS 会自动刷新这些数据。路由会把 VPN 计算在内，不代表能上网。")
                }
                Section {
                    if direct.running { ProgressView(direct.phase) }
                    else { Text(direct.phase).font(.subheadline).foregroundStyle(.secondary) }
                    Button { direct.refresh() } label: { Label("刷新状态", systemImage: "arrow.clockwise") }
                        .disabled(direct.waitingForCall)
                    if !direct.running {
                        ShareLink(item: diagnostics.report + "\n\n" + direct.report) {
                            Label("分享报告", systemImage: "square.and.arrow.up")
                        }.disabled(diagnostics.running)
                    }
                } header: { Text("直接读取状态") } footer: {
                    Text("无需配对和 VPN。界面打开时每 15 秒刷新一次。IMS 已连接本身并不代表语音已注册或 VoLTE/VoWiFi 可用。")
                }
                ForEach([0, 1, 2], id: \.self) { slot in
                    let values = direct.readings.filter { $0.slot == slot }
                    if !values.isEmpty {
                        Section {
                            ForEach(values.filter { $0.status == .value }) { reading in
                                ValueRow(title: reading.metric.title, value: reading.text)
                            }
                            if !values.contains(where: { $0.status == .value }) {
                                Text("这条线路的数据不可用").foregroundStyle(.secondary)
                            }
                            if values.contains(where: { $0.status != .value }) {
                                DisclosureGroup("iOS 返回") {
                                    ForEach(values.filter { $0.status != .value }) { reading in
                                        ValueRow(title: reading.metric.title, value: reading.text)
                                    }
                                }
                            }
                        } header: { Text(slot == 0 ? "蜂窝服务" : "SIM \(slot) · 当前状态") } footer: {
                            if let date = values.map(\.date).min() {
                                Text("已读取：" + date.formatted(date: .omitted, time: .standard))
                            }
                        }
                    }
                }
                Section {
                    Picker("验证", selection: $selectedMode) {
                        ForEach(DiagnosticMode.allCases) { Text($0.title).tag($0) }
                    }.pickerStyle(.segmented).disabled(diagnostics.running)
                    Text((diagnostics.running ? diagnostics.mode : selectedMode).instructions)
                        .font(.subheadline).foregroundStyle(.secondary)
                    if diagnostics.running {
                        ProgressView(diagnostics.phase)
                        Button { diagnostics.stop() } label: { Label("停止", systemImage: "stop.fill") }
                            .buttonStyle(CarrierActionStyle(prominent: false)).disabled(diagnostics.stopping)
                        if diagnostics.stats.commCenter > 0 {
                            Label("正在接收通信事件", systemImage: "waveform.path").font(.subheadline)
                        } else if diagnostics.stats.total > 0 {
                            Text("日志已连接，正在等待通信事件…").font(.subheadline).foregroundStyle(.secondary)
                        }
                    } else {
                        Button { model.startDiagnostics(mode: selectedMode) } label: { Label("采集日志", systemImage: "waveform.path.ecg") }
                            .buttonStyle(CarrierActionStyle()).disabled(model.busy || !model.hasPairing)
                        if diagnostics.ended != nil { Text(diagnostics.phase).font(.subheadline).foregroundStyle(.secondary) }
                    }
                    if !model.hasPairing {
                        Text("要读取日志，请先在「安装」页添加配对并打开 LocalDevVPN。").font(.footnote).foregroundStyle(.secondary)
                    }
                    if let error = diagnostics.error { Text(error).font(.footnote).foregroundStyle(.red) }
                } header: { Text("IMS 与通话日志") } footer: {
                    Text("最多采集 90 秒的新事件。系统隐藏的值应用无法获取。")
                }
                if diagnostics.ended != nil && diagnostics.stats.commCenter > 0 {
                    Section {
                        ForEach([DiagnosticMetric.imsVoice, .imsWiFi, .rsrp, .sinr, .sdpCodec]) { metric in
                            ValueRow(title: metric.title, value: (diagnostics.stats.coverage[metric] ?? DiagnosticFieldCoverage()).status)
                        }
                    } header: { Text("指标可用性") } footer: {
                        Text("「iOS 隐藏」表示该字段的值被隐藏；「无结果」表示有事件，但没能解析出明确指标。")
                    }
                }
                if !diagnostics.profiles.isEmpty {
                    Section {
                        ForEach(diagnostics.profiles.keys.sorted(), id: \.self) { slot in
                            ValueRow(title: slotTitle(slot), value: diagnostics.profiles[slot] ?? "")
                        }
                    } header: { Text("已安装的配置") } footer: {
                        Text("从 iPhone 读取。配置的能力可在目录中查看。")
                    }
                }
                ForEach(measuredSlots, id: \.self) { slot in
                    Section {
                        metricRows(registration + radio + call, slot: slot)
                        if service.contains(where: { diagnostics.reading($0, slot: slot) != nil }) {
                            DisclosureGroup("更多") { metricRows(service, slot: slot) }
                        }
                    } header: { Text(slotTitle(slot) + " · 通信事件") } footer: {
                        Text("最近收到的事件，时间显示在数值下方。服务支持与 SIP/SDP 参数不能证明通话质量。")
                    }
                }
                if diagnostics.ended != nil && !diagnostics.stats.hasDetailedMetrics {
                    Section {
                        Label("没有详细指标", systemImage: "info.circle")
                        Text("本次会话的日志中没有解析出 IMS、信号或通话参数。上方是 iOS 的直接返回；更多测量可用 Field Test。").font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                Section {
                    Button {
                        UIPasteboard.general.setItems([["public.utf8-plain-text": "*3001#12345#*"]], options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(120)])
                    } label: { Label("复制 Field Test 代码", systemImage: "doc.on.doc") }
                } footer: { Text("在「电话」应用中粘贴代码并点击拨号。") }
                if diagnostics.started != nil || diagnostics.ended != nil {
                    Section {
                        DisclosureGroup("验证信息") {
                            if let device = diagnostics.deviceDescription { Text(device).font(.subheadline) }
                            ValueRow(title: "日志事件", value: String(diagnostics.stats.total))
                            ValueRow(title: "通信事件", value: String(diagnostics.stats.commCenter))
                            ValueRow(title: "隐藏的值", value: String(diagnostics.stats.redacted))
                            ValueRow(title: "含已解析指标", value: String(diagnostics.stats.parsed))
                            ValueRow(title: "重连次数", value: String(diagnostics.stats.reconnectAttempts))
                            ShareLink(item: diagnostics.report + "\n\n" + direct.report) { Label("分享报告", systemImage: "square.and.arrow.up") }
                                .disabled(diagnostics.running)
                        }
                    } footer: { Text("报告只包含系统版本、计数、服务状态和错误码，不含 SIM 号码和日志内容。") }
                }
                CreditsSection()
            }
            .carrierScreen().navigationTitle("技术报告").navigationBarTitleDisplayMode(.inline)
            .onAppear { visible = true; network.start(); direct.start() }
            .onDisappear { visible = false; network.stop(); direct.stop() }
            .onChange(of: scenePhase) { _, phase in
                guard visible else { return }
                if phase == .active { network.start(); direct.start() } else { network.stop(); direct.stop() }
            }
        }
    }
    private func slotTitle(_ slot: String) -> String {
        slot == "kOne" ? "SIM 1" : slot == "kTwo" ? "SIM 2" : "未识别 SIM"
    }
    @ViewBuilder private func metricRows(_ metrics: [DiagnosticMetric], slot: String) -> some View {
        ForEach(metrics.filter { diagnostics.reading($0, slot: slot) != nil }) { metric in
            if let reading = diagnostics.reading(metric, slot: slot) {
                VStack(alignment: .leading, spacing: 5) {
                    ValueRow(title: metric.title, value: reading.value)
                    Text((reading.timestampIsReceipt ? "已获取：" : "事件：") + reading.date.formatted(date: .abbreviated, time: .standard))
                        .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }.padding(.vertical, 3)
            }
        }
    }
}
