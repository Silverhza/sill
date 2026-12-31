# Sill · 内置 Tailscale

**简体中文** · [English](https://github.com/Silverhza/sill/blob/main/Tailscale/docs/README.en.md) · [繁體中文](https://github.com/Silverhza/sill/blob/main/Tailscale/docs/README.zh-Hant.md) · [日本語](https://github.com/Silverhza/sill/blob/main/Tailscale/docs/README.ja.md) · [한국어](https://github.com/Silverhza/sill/blob/main/Tailscale/docs/README.ko.md)

用 iPhone 或 iPad 远程连接自己的 Mac。这个 [Sill](https://github.com/Saffsanity/sill) 非官方分支把 Tailscale 集成到两端的应用内。**无需单独安装 Tailscale，也不占用系统 VPN**。开关默认关闭，只为 Sill 的远程连接提供网络。

## 下载

| 渠道 | iPhone / iPad | Mac 通用版 | IPA 订阅源 | 发行说明 |
| --- | --- | --- | --- | --- |
| Stable 正式版 | [未签名 IPA](https://github.com/Silverhza/sill/releases/latest/download/Sill-Tailscale-unsigned.ipa) | [下载 ZIP](https://github.com/Silverhza/sill/releases/latest/download/Sill-Tailscale-macOS.zip) | [stable.json](https://raw.githubusercontent.com/Silverhza/sill/feeds/stable.json) | [正式版](https://github.com/Silverhza/sill/releases/latest) |
| Nightly 每夜版 | [未签名 IPA](https://github.com/Silverhza/sill/releases/download/ios-nightly/Sill-Tailscale-nightly-unsigned.ipa) | [下载 ZIP](https://github.com/Silverhza/sill/releases/download/ios-nightly/Sill-Tailscale-macOS-nightly.zip) | [nightly.json](https://raw.githubusercontent.com/Silverhza/sill/feeds/nightly.json) | [每夜版](https://github.com/Silverhza/sill/releases/tag/ios-nightly) |

iOS / iPadOS 17 及以上，macOS 14 及以上。Mac 包支持 Apple 芯片和 Intel。每个 [Release](https://github.com/Silverhza/sill/releases) 均提供 SHA-256 校验文件。建议两端选择同一渠道，优先使用 Stable。

### LiveContainer 和兼容 AltStore 格式的订阅工具

在 LiveContainer 启用来源管理功能，在 **Sources → ＋** 粘贴下方的一个地址并添加。刷新后检查版本号和构建号，再点安装。不同版本的 LiveContainer 可能需要先启用 Sources 扩展。

**Stable 正式版**

```text
https://raw.githubusercontent.com/Silverhza/sill/feeds/stable.json
```

**Nightly 每夜版**

```text
https://raw.githubusercontent.com/Silverhza/sill/feeds/nightly.json
```

Stable 和 Nightly 的 IPA 订阅源彼此独立。在 Mac 上切换更新通道不会更改 iOS 订阅。如果没有看到新版本，请手动刷新所选来源并核对构建号。

切换时先停用旧源再添加新源。两个渠道沿用同一应用标识，可能互相覆盖。订阅源提供未签名 IPA，直接安装到系统需自行签名。小组件等扩展还需单独签名，App Group 功能取决于证书和安装方式。容器内运行时，扩展、后台能力及部分系统权限可能受限。

### Mac 安装和更新

解压 ZIP 后退出旧版，将 `Sill.app` 放入“应用程序”。这个构建使用临时签名，未经 Apple 公证。macOS 可能要求在“系统设置 → 隐私与安全性”中确认打开，换版本后可能需要重新授权屏幕录制和辅助功能。

进入 **Sill 设置 → 通用 → 更新通道**，可在稳定版和每夜版之间切换。首次默认跟随安装包，之后记住你的选择。开启自动检查后每天查询一次 `Silverhza/sill`，也可点“立即检查”。大多数用户可照常下载 ZIP 并手动替换应用。选择 Stable 可以从较新的 Nightly 切回正式版。

<a name="mac-signing"></a>

### 在 Mac 上给 Sill 签名（可选）

即使没有新版本，也可以给已安装的公开版签名。后续更新沿用同一张证书，有助于保留 macOS 授权。

1. 确认 Sill 位于 `/Applications/Sill.app`。打开 **Sill 设置 → 通用 → 本机签名**，查看签名状态、证书和有效期。点“如何获取证书”可打开本教程。如果本机已有有效的 Apple Development 证书和配套私钥，直接跳到第 3 步。
2. 在这台 Mac 上安装并打开 [Xcode](https://apps.apple.com/app/xcode/id497799835)，进入 **Xcode → Settings → Apple Accounts**（部分版本显示为 Accounts），登录 Apple 账户。选中个人团队（Personal Team），点 **Manage Certificates → + → Apple Development**，创建后点 **Done**。私钥留在这台 Mac 上，无需导出或上传。详见 [Apple 的 Xcode 证书指南](https://developer.apple.com/documentation/xcode/sharing-your-teams-signing-certificates)。
3. 回到“本机签名”，点“刷新”后选好证书，再点 **立即签名并重启** 并确认。首次更换签名身份时，macOS 可能要求重新授权屏幕录制、辅助功能或钥匙串访问，之后也可能再次询问。

有更新时（包括切换通道后），在 **Sill 设置 → 通用** 点 **更新并重启**。也可以在首次更新时直接确认证书。只要原证书和私钥仍可用，后续更新会自动复用，无需重选。手动用公开 ZIP 覆盖会改变签名。

Sill 会用 GitHub 提供的 SHA-256 校验下载的更新包。签名和更新只替换应用，保留设置、配对记录和 Tailscale 数据。旧版仅临时保留，用于失败时恢复，不另存备份 ZIP。

本分支的 **Nightly** 不含 Sill Camera 系统扩展，个人证书重签也无法恢复。虚拟手柄还需 Apple 授予 [Virtual HID](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.developer.hid.virtual.device) 权限。Stable 0.7.0 尚未包含这两项功能。

## 首次连接

1. 在 Mac 的 **Sill 设置 → 远程访问** 中启用远程访问，打开“在 Sill 内使用 Tailscale”，点登录，在浏览器里完成授权。等待出现本机地址和监听端口。无需打开互联网访问或在路由器上映射端口。
2. 在 iPhone 或 iPad 的连接页点 **Tailscale**，打开开关并登录同一个网络。如需管理员审批，请批准 `sill-mac` 和 `sill-ios`，并允许 iOS 节点访问 Mac 的远程端口，默认为 TCP 7455。
3. 按 Sill 的正常流程扫描配对码。也可以填写 Mac 显示的 Tailscale IP 或完整的 `*.ts.net` 域名、实际端口和配对码。旧设备若只有局域网地址，可先在局域网重连以获取新地址。
4. 在 iPhone 或 iPad 上允许 Sill 访问“本地网络”，然后点已配对的 Mac。要在局域网内测试远程连接，可长按这台 Mac，选择“远程连接”（Connect Remotely）。

### 在 Wi-Fi 和 Tailscale 之间切换

在 iOS 上启用内置 Tailscale 后，点选已保存的 Mac，Sill 会先通过 Bonjour 查找 Mac，或尝试与当前 Wi-Fi 同一子网的局域网地址。即使上次走的是 Tailscale，也会先尝试局域网。局域网不可达时，Sill 会尝试可用的 Tailscale 地址。

- **连接前**，Mac 列表中的“优先 Wi-Fi”或“优先 Tailscale”表示先尝试哪条路径。“节点在线”表示 Tailscale 可用。
- **串流中**，窗口选择栏的齿轮按钮会显示当前路径，例如 Wi-Fi 或 Tailscale。也可以在会话设置中查看连接信息。
- **离开 Wi-Fi 时**，如果局域网连接中断且 Tailscale 可用，Sill 会自动尝试通过 Tailscale 重连。画面和声音可能短暂中断。
- **重新接入 Wi-Fi 时**，Sill 会通过可信的 Bonjour 记录尝试连接，也可以从 Mac 签名的地址列表中选用同一子网的 IPv4 地址。确认是同一台 Mac 后，串流会自动切回 Wi-Fi。验证失败时继续使用 Tailscale。正在传输文件时，切换可能会推迟到传输结束。

选择“远程连接”（Connect Remotely）后，Sill 会优先尝试这台 Mac 已保存的 Tailscale 地址。只要还连着当时的 Wi-Fi，Sill 就会保留远程连接，方便测试。离开后再接入 Wi-Fi，Sill 可以自动切回局域网。

两端在应用内各自作为一个 Tailscale 节点运行。退出 Sill 后该端不再提供连接。关闭 Tailscale 会保留登录状态，清除本机身份后可在 [Tailscale 管理后台](https://login.tailscale.com/admin/machines) 撤销节点。

### Mac 上的 DERP 中继代理

启用 Mac 内置 Tailscale 后，Sill 默认通过本机 Clash（`127.0.0.1:7897`）连接 DERP 中继服务器。可在 **Sill 设置 → 远程访问 → Tailscale** 关闭代理，或修改主机和端口。请选择支持明文 HTTP CONNECT 的 HTTP 或混合端口。主机只填域名或 IP，不加协议前缀，不支持代理认证。点“应用”会重连 Mac 节点，可能中断串流。

仅 DERP 连接使用此代理。设备间的 UDP 直连、系统代理设置和 iOS 端均不受影响。代理连接失败时，Sill 会直接连接中继服务器，下次建立 DERP 连接时再尝试代理。状态显示最近一次 DERP 连接的情况，当前串流可能走其他路径。

## 跟随官方发布

[GitHub Actions](https://github.com/Silverhza/sill/actions/workflows/sill-tailscale.yml) 每 15 分钟检查上游的正式 Release 和滚动 Nightly。每个渠道根据已发布的精确提交独立同步、测试、构建和发布。GitHub 调度和 Mac 构建机排队会影响实际时间。手动运行从 `main` 选择 `stable`、`nightly` 或 `both`。

[构建与隔离设计](https://github.com/Silverhza/sill/blob/main/Tailscale/README.md) · [官方项目说明](https://github.com/Silverhza/sill/blob/main/README.md) · [Apache 2.0 许可证](https://github.com/Silverhza/sill/blob/main/LICENSE)
