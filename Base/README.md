# 底层基线 · 18PM5G 2.0（用户汉化版）

> 这是本项目**唯一底层**。后续所有迭代（UI、原生 5G、刷入能力）都必须以本包为基础，不得另起炉灶、不得用 AI 自造 UI 替换原有汉化界面。

## 基线文件

| 项 | 值 |
|---|---|
| 文件 | `18PM5G-2.0-base.zip` |
| SHA256 | `24559d825fc1e07160f2ca12535357927a7adc397b7ad35bd862b3483589fac8` |
| 内部 App | `Payload/CarrierSelector.app` |
| Bundle ID | `dev.carrierselector.ios` |
| 显示名 | `18PM5G` |
| 版本 | 2.0.0 (build 18) |
| 最低系统 | iOS 26.0 |
| 本地化 | zh-Hans（Localizable.strings 76839 B，约 629 条） |

## 基线身份核对（勿改）

- `CFBundleIdentifier = dev.carrierselector.ios`
- `CFBundleDisplayName = 18PM5G`
- `CFBundleShortVersionString = 2.0.0`
- `CFBundleVersion = 18`

## 迭代原则

1. **保留原生汉化 UI 与回环布局**：内部隧道暂停，仅走外部回环 `10.7.0.1:49152`。
2. **去掉 5G 配置重载逻辑**：不在 App 内做 5G 开关重载。
3. **原生 5G 定义（对齐 AirIPCC）**：刷入 CarrierLab 能力内核（5G SA / VoNR / IMS 全开）+ 国行原生文件覆盖显示层（CarrierName / LocalizedStrings / 版本号 / 图标）。结果 = 5G 数据走 CarrierLab 能力，「关于本机 → 运营商」仍显示国行原生运营商。
4. **官方整包安装**：InstallationProxy + `PackageType=CarrierBundle`，写入 `PublicStaging` 后整包安装，不走 Overlay exploit。
5. **UI 增强**：四网（电信/移动/联通/广电）原生 5G 入口、一键刷入、强刷模式；均叠加在汉化 UI 之上，不替换原布局。

## 校验

```bash
shasum -a 256 Base/18PM5G-2.0-base.zip
# 期望：24559d825fc1e07160f2ca12535357927a7adc397b7ad35bd862b3483589fac8
```
