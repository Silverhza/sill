# Sill 的 Tailscale 集成和发布流程

**简体中文** · [English](https://github.com/Silverhza/sill/blob/main/Tailscale/docs/BUILD.en.md) · [繁體中文](https://github.com/Silverhza/sill/blob/main/Tailscale/docs/BUILD.zh-Hant.md) · [日本語](https://github.com/Silverhza/sill/blob/main/Tailscale/docs/BUILD.ja.md) · [한국어](https://github.com/Silverhza/sill/blob/main/Tailscale/docs/BUILD.ko.md)

[下载、LiveContainer 订阅源、安装与配对](https://github.com/Silverhza/sill#readme) · [运行 GitHub Actions](https://github.com/Silverhza/sill/actions/workflows/sill-tailscale.yml)

## 同步策略

[main](https://github.com/Silverhza/sill/tree/main) 跟随官方 Nightly，[ios-stable](https://github.com/Silverhza/sill/tree/ios-stable) 跟随正式版。后者沿用初版分支名，现在也包含 Mac。两条分支的 `Tailscale/upstream` 记录上游标签和提交。集成代码以 `main:Tailscale/` 为准，改动后手动运行 `both` 可重建两条线。

- 每小时第 7、22、37、52 分钟各检查一次，实际运行时间取决于 GitHub 调度。只处理已发布的版本。正式版识别 `vX.Y.Z`，积压时每次按版本顺序处理一个。Nightly 读取[官方发行说明](https://github.com/Saffsanity/sill/releases/tag/nightly)中的提交 ID，构建时再与实际标签核对。滚动标签在两次检查之间被覆盖的旧构建无法补发。
- `release.py` 选版并检查安装包、校验文件和订阅源。内容完整且上游版本未变时跳过。手动运行取各渠道最新版本，强制重新打包。若 GitHub 因长期无活动暂停定时任务，可在 Actions 中重新启用。
- `merge.sh` 在临时检出中保留集成目录、仓库首页 `.github/README.md` 和目标分支的工作流文件。其余受版本控制的文件逐项对照上游。若有人直接改了上游部分、标签移动或待注入的接口变化，校验会终止构建。
- 只有隔离的只读编译任务通过后，发布任务才会重建并核对相同 Git 树，追加带上游父提交的同步记录，正常推送到相应分支。发布任务不运行二进制产物。默认 GitHub Actions 令牌即可，无需提供 Tailscale 密钥或 Apple 证书。
- `publish.py` 检查两端的包标识、版本、构建号、渠道、提交和校验值，发布后验证 GitHub 的文件哈希。正式版独立保留 `ios-vX.Y.Z` 标签，Nightly 只更新 `ios-nightly` 预发布。两种安装包和 SHA-256 也会作为 Actions 产物保留 90 天。
- iOS 构建号等于从指定上游版本回溯得到的 Git 提交总数加上 `Tailscale/ios-build-offset` 中的偏移量，当前为 2。基于同一上游提交发布 iOS 修复时，可递增偏移量。本地手动发布时，只有 Mac 构建所需的全部输入都未改变，才可复用上次发布的 Mac 安装包。
- `feed.py` 从实际 IPA 读取版本和隐私权限说明，写入 LiveContainer 使用的 `buildNumber` 和 AltStore 使用的 `buildVersion`。每个 Release 附带 JSON。安装包校验通过后，在独立的 [feeds 分支](https://github.com/Silverhza/sill/tree/feeds) 同时更新对应的订阅文件与 Mac 发布信息。Stable 与 Nightly 的 IPA 订阅源各自独立。部分客户端需要手动刷新来源并安装更新。

## 代码隔离

上游的 `Sources/`、`iOSClient/`、`Package.swift`、打包脚本和根目录 README 保持原样。直接从上游工程构建会得到原版。以下脚本只在 `.build/` 的副本上应用修改。

| 目录或脚本 | 职责 |
| --- | --- |
| `Bridge/` | [tsnet](https://tailscale.com/docs/features/tsnet) 以 Go 静态库链接到两端，不创建系统 VPN。iOS 只拨号，macOS 专用文件接收入站连接。两端沿用 Sill 的 TLS、证书固定和配对。 |
| `prepare.py`、`SillTailscale.swift` | iOS 连接页面、登录状态和拨号适配。用户启用后，远程连接的 `100.64.0.0/10`、`fd7a:115c:a1e0::/48`、`*.ts.net` 候选地址只从已授权节点表解析。经一次性的回环端口转发，失败时可继续尝试其他候选地址。 |
| `Tailscale/iOS/` | 接入 iOS 的地址选择和自动重连流程，保留 Sill 的配对、证书固定和重试限制。 |
| `Mac/`、`mac-project.py` | Mac 设置、节点生命周期及 SwiftPM 链接。远程访问已开启且 Sill 绑定成功后，才允许从本节点的 Tailscale IP 到本机 `127.0.0.1` 同端口的转发。关闭或换端口会撤销旧授权。Sill 的配对和已签名地址更新会包含节点地址。 |
| `Tailscale/Updates/` | 独立的 Mac 更新检查、缓存和切换界面。只认 `Silverhza/sill` 对应渠道的标签、状态和固定 ZIP 路径。GitHub API 限流时会读取同一仓库 `feeds` 分支的 `mac-stable.json` 或 `mac-nightly.json`，按相同规则验证。用 Git 树 ID 区分同版本的新构建。官方安装器要求原作者的签名。此目录另含可选的本机签名更新工具。 |

公开的 Mac ZIP 使用临时签名，未经 Apple 公证，可照常手动安装。若要在本机签名，请将 Sill 安装到 `/Applications/Sill.app`，并在这台 Mac 上[用 Xcode 创建 Apple Development 证书](https://developer.apple.com/documentation/xcode/sharing-your-teams-signing-certificates)。已有有效证书和配套私钥可跳过创建，无需导出或上传私钥。

在 **Sill 设置 → 通用 → 本机签名** 查看签名状态、证书和有效期。点“如何获取证书”可查看教程。即使没有新版本，也可以点 **立即签名并重启** 给当前公开版签名。有更新时（包括切换通道后）用 **更新并重启**。首次确认证书后，只要证书和私钥仍可用，后续更新就会沿用。手动用公开 ZIP 覆盖会改变签名。

Sill 按 GitHub 提供的 SHA-256 校验 ZIP，在本机签名，私钥不会离开 Mac。更新只替换应用，保留设置、配对记录和 Tailscale 数据。安装期间仅临时保留旧版以便失败时恢复，不保存备份 ZIP。首次更换签名身份时，macOS 可能要求重新授权或允许访问钥匙串，之后也可能再次询问。

本分支的 **Nightly** 不含 Sill Camera 系统扩展，个人证书重签也无法恢复。虚拟手柄还需 Apple 授予 [Virtual HID](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.developer.hid.virtual.device) 权限。Stable 0.7.0 尚未包含这两项功能。

请允许 Sill 访问本地网络。启用 iOS 内置 Tailscale 后，正常连接已保存的 Mac 时，Sill 会先通过 Bonjour 查找 Mac 或尝试与当前 Wi-Fi 同一子网的局域网地址，再尝试上次连接成功的 Tailscale 地址。连接列表中的“优先 Wi-Fi”和“优先 Tailscale”表示拨号顺序。“节点在线”表示节点可用。串流开始后，窗口选择栏的齿轮按钮和会话设置中的连接信息显示实际路径。

局域网不可达时，Sill 会尝试 Tailscale。串流中 Wi-Fi 连接中断后，若有可用的 Tailscale 地址，Sill 会自动尝试重连，画面和声音可能短暂中断。重新接入 Wi-Fi 后，Sill 会保持 Tailscale 串流，同时通过可信的 Bonjour 记录或 Mac 签名的地址列表中同一子网的 IPv4 地址尝试建立新连接。确认是同一台 Mac 后才会自动切回局域网。文件传输可能使切换推迟。选择“远程连接”（Connect Remotely）会优先尝试已保存的 Tailscale 地址，并在当前 Wi-Fi 上维持远程连接。离开后再接入 Wi-Fi，Sill 才会恢复自动切换。

仅在构建 Mac 版时，`MacProxy/prepare.py` 将锁定版本的 Tailscale 解压到 `.build/ts-mac/`，校验版本号和 DERP 客户端源码的 SHA-256 后，在副本上应用修改。Go 通过 `-modfile` 引用该副本。升级 Tailscale 时须复查接入点和哈希值。代理仅用于 DERP 中继，整个连接建立过程（含 HTTP CONNECT 和 TLS）限时 3 秒。失败时直接连接中继服务器。若代理连接成功后 5 秒内断线重连，也会先直连一次，之后新建连接再尝试代理。应用设置会重连节点。设备间的 UDP 直连、系统代理设置和 iOS 端均不受影响。

登录状态保存在应用支持目录中，并排除系统备份。Mac 使用 `~/Library/Application Support/SillTsnet-Mac/`，iOS 使用应用私有目录。升级 Go 模块时需复查 `NetstackDialTCP` 和监听行为，并重跑测试。

## 本地复现

在 Apple 芯片 Mac 上安装 Xcode 27.1 或更新的兼容版本、Python 3 和 Go 1.27.4 或更高版本。完整克隆需要包含 Git 历史，切到相应分支，在仓库根目录执行以下命令。

```bash
Tailscale/Tests/run.sh
Tailscale/Mac/test.sh
Tailscale/Updates/test.sh
(cd Tailscale/Bridge && go test -race -tags=ts_omit_logtail ./...)
python3 -m unittest discover -s Tailscale/Tests -p 'test_*.py'
Tailscale/build.sh
Tailscale/mac-build.sh
```

IPA、通用 Mac ZIP 和校验文件位于 `.build/tailscale/`。测试使用本地控制服务和真实 tsnet 节点，无需个人账号。可用 `xcrun simctl list devices available` 找到 iOS 模拟器，运行 `Tailscale/Tests/Simulator/run.sh <UDID>`，测试本地授权、IPv4、IPv6、MagicDNS、TLS 1.3、证书固定和重启。完整串流需两台实际设备及对应授权。
