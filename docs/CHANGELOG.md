# 变更版本记录

## 2.03（极速IPCC 原生5G 重设计 UI）
- 版本按迭代规则从 2.02 递增到 2.03；底层仍为用户汉化底包 `18PM5G-2.0-base.zip` 的同源源码工程，不换底、不注入 dylib。
- 视觉沿用 18PM5G 2.0：`systemGroupedBackground` 浅灰底、`insetGrouped` 白色分组卡、`systemBlue` 强调色、大标题导航、`CarrierActionStyle` 蓝色胶囊主按钮。
- 三个 tab 改为「原生5G / 原生5G 配置 / 帮助」；18PM5G 原功能页（一键 hero、四步流程、六区块工作台、配置目录原筛选）从入口摘除，源码保留但不再展示。
- 极速IPCC168 1.70.11 功能全集落地为 `App/Native5GScreens.swift`：三层写入（通道/能力层/设备级）、8 层审计与 6/8→8/8 进度、四键 4/4 True、九组能力键编辑、卡1/卡2/双卡都写、编辑卡信息与重新识别、重载蜂窝、重启并重新验证、清除已刷文件、恢复归属运营商文件、技术报告、日志、配置详情与收藏、MNC 指南与 PackPool。
- 写入能力直接复用同源底层 `AppModel.flash / connect / rebootDevice / clearFlashedFiles / restoreStock / startDiagnostics` 与 `FlashProfileLibrary` 内置 6 个已签名 .ipcc，不是纯 UI 模拟。
- 产物版本随 MARKETING_VERSION=2.03。

## 2.02（内置回环 VPN · 免激活码）
- 版本按迭代规则从 2.01 递增到 2.02；无激活码、无授权校验，安装后直接使用。
- 从本仓库同源历史恢复 `TunnelProv` packet-tunnel 扩展（MIT 工程自有源码），恢复 `NETunnelProviderManager` 隧道管理；扩展反射 10.7.0.1/32 提供本地回环，无需外部 VPN 工具。
- 回环改为「内置 / 外部」双模式，默认外部（不抢占 iOS 唯一的 VPN 通道）；切换持久化，切回外部时主动释放内置隧道。首页与「回环与隧道」页均可切换。
- 三个功能页与「安装配置」六区块工作台 UI 保持不变，仅回环设置页增补内置隧道的重置/关闭入口与说明。
- 构建与校验脚本改为断言扩展已正确嵌入（原先断言不得嵌入）。
- 注意：内置隧道需要签名证书带 `com.apple.developer.networking.networkextension`（packet-tunnel-provider）权限；免费 Apple ID 签发的证书可能起不来，此时切回外部回环即可。
- 产物版本随 MARKETING_VERSION=2.02。

## 2.01（工作台版 · 首次迭代交付）
- 版本从底包 2.0 迭代为 2.01（依次 2.02、2.03…）。
- 基于用户汉化底包 `18PM5G-2.0-base.zip`（SHA256 `24559d82…fac8`），只重构「安装配置」tab 为六区块工作台，其余三个 tab 不动。
- 六区块：①回环/WiFi 状态提醒 ②设备连接与配对 ③卡槽识别（卡1/卡2/双卡）④一键强刷（SingTel_sg/Vodafone_au/CarrierLab 各 72/73，默认 SingTel_sg 73 + CarrierLab 73）⑤自定义运营商配置 ⑥清除与工具。
- 强刷内置 6 个已签名 .ipcc 离线可用，支持空白灰卡强制覆盖、双卡串行、写入回读与重启验证。
- 产物版本随 MARKETING_VERSION=2.01。

## 强刷临时版

- 安装配置页底部「工具」区新增「强刷模式」入口。
- 强刷页「目标配置文件」由滚轮选择器改为可搜索列表，支持按名称 / PLMN / 包名过滤；过滤导致当前选中项消失时自动落到首个匹配项，避免出现空白或灰色不可替换项。
- 强刷页新增「清除上次回执 · 重新强刷」，避免回执卡住导致按钮变灰无法再次刷入。
- 安装通道保持不变：官方 .ipcc 归档、版本自动 +1、沿用本卡 bundle 标识、写入后回读。
