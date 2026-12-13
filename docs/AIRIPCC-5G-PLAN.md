# 18PM5G 2.0 · AirIPCC 式原生 5G 落地规划

> 唯一底层：`Base/18PM5G-2.0-base.zip`（SHA256 `24559d825fc1e07160f2ca12535357927a7adc397b7ad35bd862b3483589fac8`），已打 tag `base-2.0-hans`。
> 源码 `repo18` 与底层 IPA 的 5 个核心资源哈希完全一致（同源），在该源码上改 UI + 重编，100% 保留汉化界面。

---

## 一、原生 5G 的定义（对齐 AirIPCC，不再改动）

> **能力层 = CarrierLab；显示层 = 国行原生。5G 上网走 CarrierLab 能力，「关于本机 → 运营商」仍显示国行原生运营商。**

AirIPCC 的做法（二进制已核实）：刷入 `CarrierLab.ipcc` 作为能力内核，再用国行 `460xx.plist` 覆盖显示与 APN/IMS 参数，得到"5G 全开但身份是国行"的 bundle。字段证据：

| 层 | 来源 | 关键字段 |
|---|---|---|
| 能力层 | CarrierLab.bundle | `IMSConfig.Media`、`SupportsImsCapability=True`、`AttachAPN`、`SupportsIMSSignalingIndication` |
| 能力层 | 国行 46011 模板 | `Enable5GAutoByDefault=True`、`Enable5GStandaloneByDefault=True`、`Show5GSwitch=True`、`ShowVoNRSwitch=True`、`EnableVoNRByDefault=True` |
| 显示层 | 国行原生 | `CarrierName=中国电信/中国移动/中国联通/中国广电`、`LocalizedStrings[zh-Hans]`、`CFBundleShortVersionString`（运营商版本）、图标 |
| SIM 匹配 | 国行原生 | `SupportedSIMs=46011 / 46000~(46002,46007,46008) / 46001~(46006,46009) / 46015` |

**18PM5G 的落地差异**：AirIPCC 用 airlift exploit 写系统 Overlay + symlink；18PM5G 走**官方 InstallationProxy 整包安装**（正规、隐私优先）。所以等价实现是——**把「CarrierLab 能力内核 + 国行显示层」融合成一份整包 bundle**，整包刷入。最终结果一致：能力全开、身份原生。

---

## 二、现状核对（已到位 / 需修复）

| 项 | 状态 | 说明 |
|---|---|---|
| 底层基线入库 | ✅ 完成 | commit `747611a` + tag `base-2.0-hans` |
| 源码同源 | ✅ 确认 | 5 个资源哈希与底层 IPA 一致 |
| 四网 UI（电信/移动/联通/广电） | ✅ 已有 | `HomeScreen.swift` OperatorCard + 能力标签 |
| 一键刷入向导（4 步） | ✅ 已有 | `FlashWizardView` |
| 强刷模式页 | ✅ 已有 | `ForceFlashView` |
| 内部隧道暂停 / 纯外部回环 | ✅ 已有 | `LoopbackManager` 只探测 `10.7.0.1:49152` |
| 5G 配置重载逻辑 | ✅ 已移除 | project.yml 排除 Carrier5GScreen/CarrierBundleStore |
| **catalog 下载 URL** | ❌ **失效** | 指向刚删除的 `catalog-cn5g-v3` release → "服务器未提供配置包"根因 |
| **电信 SA 开关** | ⚠️ 偏差 | `Show5GStandaloneSwitch=False`，应改 `True` 才完整开 SA |
| **本地化显示层** | ⚠️ 缺失 | 四网 bundle 缺 `LocalizedStrings[zh-Hans]`，状态栏名可能回退 |

---

## 三、执行步骤（本轮）

1. **重建 catalog**：以 `catalog_slim` 为基础，对四网 bundle 统一修正能力字段（SA 开关全开、VoNR 全开、CarrierLab IMS 媒体层），补齐国行 `LocalizedStrings` 显示层。保持单包 < 64MB、total < 64_000_000 约束。
2. **发布稳定 release**：catalog 仓库新建 release（固定 tag），上传 `embedded_catalog-cn5g.zip`。
3. **更新源码**：`CatalogStore.swift` 的 `archiveURL` 指向新 release，`digest` 更新为新 zip 的 SHA256。
4. **云编译 IPA**：打 `v2.0-...` tag 触发 GitHub Actions，下载 unsigned IPA + 校验。
5. **交付**：IPA + SHA256 + 实测指引。

---

## 四、UI 改造清单（对齐用户强调的定义）

- 四网卡能力标签明确标注 **"CarrierLab 能力内核 · 国行原生显示"**，让"刷 CarrierLab、关于本机原生"在界面上可解释。
- 一键刷入向导第③步文案：**"能力层：CarrierLab 5G SA/VoNR 全开 · 显示层：国行原生"**。
- 强刷页保留"忽略 SIM 识别"解决空白卡，写后回读校验 + 回执兜底。
- 全程不动原有汉化布局与回环结构，只在 `HomeScreen.swift` / 现有向导 / 强刷页叠加。

---

## 五、边界与风险（诚实标注）

- CBSignature2/3 保留；整包安装后真机签名校验仍需实测。
- 双卡逐张写入，`SupportedSIMs` 精确匹配各自 PLMN。
- 27.2/27.3 标"待测"，不虚标；27.0–27.21 为既有实测区间。
- 电信 SA 需所在地有 SA 覆盖；卡贴机注册网络仍靠卡贴模式（QPE/CPE/TMSI）。
