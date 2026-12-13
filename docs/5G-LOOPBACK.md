# 回环 + 5G 配置重载 · 实现说明

这份工程在 CarrierSelector 2.0.0 (18) 的基础上加了两层，互不干扰：

| 层 | 管什么 | 代码位置 |
|---|---|---|
| 回环隧道 | 让 App 能连上 `10.7.0.1:49152` 读设备 | `TunnelProv/`、`App/LoopbackManager.swift`、`App/LoopbackScreen.swift` |
| 5G 配置重载 | 写运营商覆盖包，让基带按新参数重读 | `Core/CarrierBundleStore.swift`、`Core/Carrier5GProfile.swift`、`Core/Hotd0gShim.*`、`Core/Hotd0gBridge.swift` |

主应用标识 `dev.carrierselector.ios`，扩展标识 `dev.carrierselector.ios.TunnelProv`，连接地址仍是 `10.7.0.1:49152`，原有安装 / 配对 / 配置目录逻辑没有改动。

## 一、回环是怎么实现的

`PacketTunnelProvider` 建一条 utun，只把 `10.7.0.1/32` 一条路由指进隧道，然后对每个包做一件事：**交换 IPv4 源地址和目的地址，重算首部校验和，原样回灌**。

于是 App 发出一个 SYN，收到的是从 `10.7.0.1` 回来的 SYN-ACK，其内核 TCP 栈自己完成握手。不需要在扩展里写 TCP 栈，也不需要碰配对数据。这也是 LocalDevVPN、WrapPin 用的同一条路子。

- 接口 `10.7.0.1/32`，对端 `10.7.0.2/32`，MTU 1400，前缀被限制在 /24–/32（写更宽会把真实流量吸进隧道）。
- 扩展不推 DNS，避免回环变成系统解析器。
- 主机侧 `LoopbackManager` 负责这份配置。连接前统一走 `ensureRoute()`，按用户选的隧道模式决策：
  - **自动（默认）**：先探测 `10.7.0.1:49152` 是否已连通——若外部 LocalDevVPN/代理工具已把 `10.7.0.1/32` 回环起来，直接复用，不碰内置扩展；探测不到才启动内置。
  - **内置**：只用 `TunnelProv.appex`，行为同旧版。
  - **外部**：只探测已有路由，**绝不保存/启动内置扩展**。iOS 同时只允许一条 VPN，这个模式保证内置扩展不会挤掉你已连好的外部隧道。
- 模式选择持久化在 `UserDefaults`，入口在「安装」页底部的隧道设置项（不再是强制第一步）。内置扩展签名失败时切到「外部」即可。

## 二、5G 是怎么实现的

5G 不是靠改一个开关就能开，链路是三件套：

```
/System/Library/Carrier Bundles/iPhone/<name>.bundle   系统原包（只读）
        ↓ 整份复制
/private/var/mobile/Library/Carrier Bundles/Overlay/<name>.bundle   覆盖包（可写，优先级更高）
        ↓ 改 5G 相关键 + der/pri 权限
CommCenter 重读 → 基带按新参数注册
```

`CarrierBundleStore` 做的事：

1. **授权**：`Hotd0gBridge` 让 `siriactionsd` 解析一个伪造的 bookmark，换回该目录的 sandbox extension，进程内 consume 之后 `FileManager` 就能直接读写。先试书签路由，失败再走 `fid=<inode>` 路由（干净设备上父目录不可 stat，只有 inode 路由能过）。
2. **备份**：把 Overlay 里现有内容整体复制进 App 沙盒 `Documents/CarrierBundleBackups/<时间戳>/`，附 `manifest.json`。
3. **写入**：把目标系统包整份复制到临时目录，只改 `carrier.plist` 里的 5G 键（顶层 + `CarrierSettings`），其余字段原样保留，再落到 Overlay。
4. **权限**：bundle 目录 `0755`、plist `0644`、`.der` / `.pri` `0600`。权限不对 CommCenter 会直接拒绝加载，这一步不是可选项。
5. **重载**：`notify_post` 发几个候选通知名。**没有 root 就没法结束 CommCenter 进程，所以真正的确认方式是重启后回读当前包版本。**

### 5G 键

`Carrier5GProfile` 里列的是真实出现在运营商 `carrier.plist` 中的键：

`Show5G`、`Show5GPlus`、`Enable5G`、`Supports5GNSA`、`Supports5GSA`、`5GStandaloneAllowed`

不是每个包都有这些键——没上过 5G 的运营商包里根本没有。所以界面默认开「只改包里已有的键」，避免写入不存在的键把包弄坏。需要硬写时可以关掉这个开关，或者用自定义行 `Key = true`。

改包能让系统显示并允许协商 NR，但小区没开 SA、SIM 没开通对应业务时一样上不去——这一层不在 App 能控制的范围内。

## 三、两个硬前提

1. **隧道二选一即可**。内置 `TunnelProv.appex` 的签名必须带 `NetworkExtension` → `packet-tunnel-provider`（付费账号，或 TrollStore / 越狱 ldid 注入；免费 Apple ID 签不出来）。若内置签名失败，把隧道模式切到「外部」：先连好 LocalDevVPN，或在 Shadowrocket / Surge / Loon 里加入 `10.7.0.1/32` 回环，App 就走那条路，不会再尝试拉起内置扩展。回环层只要求「有任意一条到 10.7.0.1 的路由」，不挑来源。
2. **hotd0g 通道需要平台权限**。它通过 `com.apple.siri.VoiceShortcuts.xpc` 拿沙盒扩展，普通 sideload 签名连不上这个 XPC 服务（界面里会直接显示“连不上系统服务”）。实测可用路径：TrollStore 安装，或越狱环境。注意：hotd0g 只影响 5G 配置重载那一层，**与回环 VPN 无关**——外部隧道模式下 5G 重载仍可能因 hotd0g 权限不足而不可用，但读 SIM / 装配置等基础功能正常。

覆盖范围（以 hotd0g 上游说明为准）：iOS 15.0 – 27.3 (RC)。苹果修补后这条路立即失效，与工程本身无关。

## 四、用起来是什么顺序

1. 装 App（签名带上面的权限）。
2. 打开 App → 安装页第一张卡「第一步 · 回环 VPN」→ 打开开关。状态变「回环隧道已连接」。
3. 点「连通性检测」，应返回 `隧道可用：10.7.0.1:49152 握手成功`。
4. 进「回环设置与诊断」→「5G 配置重载」：
   1. 获取目录权限 → 状态显示“已授权，可读写运营商覆盖目录”
   2. 选目标运营商包（会显示该包里检测到几个 5G 键）
   3. 勾 5G 开关
   4. 备份并写入
   5. 请求 CommCenter 重载
5. 重启 iPhone → 回到安装页读 SIM，确认当前包版本已经变成你写的那份。
6. 不行就在「备份与回滚」里点那条备份还原，或者移除覆盖包。

## 五、出问题怎么退

- 覆盖包写坏、掉网、掉 IMS：进「备份与回滚」还原；App 打不开就删掉 `Overlay/<name>.bundle`（文件 App 访问不到的话用 TrollStore 的文件管理器）。
- 卸载 App 会一起删掉备份，动手前先确认备份成功。
- 回环起不来：看 设置 → 通用 → VPN 与设备管理，确认那条「18PM5G 回环」存在且被允许；扩展没签名成功时这里根本不会出现。

## 六、许可

`Core/Hotd0gShim.h` / `.m` 来自 [lostfnm/hotd0g](https://github.com/lostfnm/hotd0g)，**GPL-3.0**，文件头版权声明原样保留。把它们链进 App 之后，**分发这个二进制需要按 GPL-3.0 提供对应源码**。CarrierSelector 本身是 MIT；两者共存时以 GPL-3.0 为准的部分是含 shim 的整个二进制。自己用不涉及分发，随便。

## 七、没验证的部分（先说清楚）

- 本工程在 Linux 上只做了静态检查，**没有编译过、没有在真机上跑过**。iOS 产物必须在 macOS + Xcode 上编。
- `notify_post` 那几个通知名是否真的会让 CommCenter 重读，没有真机验证；文档里给的是“重启确认”，不是“点一下就好”。
- hotd0g 在 27.3 RC 之后的行为以上游为准，这里没有做版本分支判断，连不上会在授权日志里直接暴露。
