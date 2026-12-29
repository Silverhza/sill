# Sill iOS · 应用内 Tailscale

这是 [Sill](https://github.com/Saffsanity/sill) 的非官方 iPhone 和 iPad 构建。Mac 上继续安装官方 Sill 和 Tailscale。iOS 客户端使用 [tsnet](https://tailscale.com/docs/features/tsnet) 在应用内加入同一个网络，不申请系统 VPN 配置。

| 渠道 | 未签名 IPA | SHA-256 | 对应源码 |
| --- | --- | --- | --- |
| 正式版 | [下载最新版](https://github.com/Silverhza/sill/releases/latest/download/Sill-Tailscale-unsigned.ipa) | [校验文件](https://github.com/Silverhza/sill/releases/latest/download/Sill-Tailscale-unsigned.ipa.sha256) | [ios-stable](https://github.com/Silverhza/sill/tree/ios-stable) |
| Nightly | [下载最新测试版](https://github.com/Silverhza/sill/releases/download/ios-nightly/Sill-Tailscale-nightly-unsigned.ipa) | [校验文件](https://github.com/Silverhza/sill/releases/download/ios-nightly/Sill-Tailscale-nightly-unsigned.ipa.sha256) | [main](https://github.com/Silverhza/sill/tree/main) |

每个正式版在 [Releases](https://github.com/Silverhza/sill/releases) 中独立保留。Nightly 使用滚动的预发布标签 `ios-nightly`。两条线沿用 Sill 的包标识，若签名时使用相同的应用标识，安装一个版本可能覆盖另一个版本。IPA 需自行签名后安装。包含小组件的版本还需签名内嵌扩展，相关 App Group 功能取决于签名工具和开发者权限。

## 第一次使用

1. 在 Mac 上打开官方 Tailscale，确认在线。在官方 Sill 中开启“远程访问”（Remote Access），无需为此打开公网端口。
2. 在 iPhone 或 iPad 的 Sill 连接页，点“添加 Mac”上方的 **Tailscale**，开启“在 Sill 内使用 Tailscale”。点击登录，在浏览器完成授权后返回。需要管理员批准的网络，请允许新节点 `sill-ios` 加入。
3. 像平时一样配对。若手动输入配对码，可填 Mac 的 Tailscale IPv4、IPv6 或完整 MagicDNS 域名，例如 `mac.example.ts.net`。按 Mac 实际设置填写端口，默认为 TCP 7455。请确认网络访问规则允许新节点连接该端口。
4. 在外网打开已配对的 Mac。若两端在同一局域网，可以长按已配对的 Mac 并选“远程连接”（Connect Remotely）测试。局域网、USB 和其他地址沿用上游选择规则，Sill 可能优先连通其他可用路径。

开关默认关闭。关闭后保留登录身份，重新开启可复用。清除身份只移除本机保存的数据，可在 [Tailscale 管理后台](https://login.tailscale.com/admin/machines) 删除旧节点。状态目录位于应用私有的 Application Support 内，已排除系统备份。构建不使用 Tailscale 密钥或 Apple 签名证书。

## 版本和自动更新

[GitHub Actions](https://github.com/Silverhza/sill/actions/workflows/sill-tailscale.yml) 每小时的第 7、22、37、52 分钟检查一次。GitHub 调度和 macOS 排队可能产生延迟。每个渠道独立检查、打包、同步和发布。

- 正式版只跟随官方已发布的 `vX.Y.Z` 版本。若同时有多次更新，定时运行按版本顺序逐个处理。
- Nightly 读取官方 [nightly 发行说明](https://github.com/Saffsanity/sill/releases/tag/nightly) 中的提交 ID，构建时还会核对移动标签。开发分支的普通提交不会触发同步。
- 上游源码和发布文件均未变化时跳过构建。若发布中断，定时任务会检查并补发缺失的产物。每次构建另存一份带上游提交号的 Actions 产物，保留 90 天。
- 手动重打包请从 `main` 的 **Run workflow** 选择 `both`、`stable` 或 `nightly`。手动运行取最新发布版本，即使没有更新也会重新打包。
- 只有构建通过后才会推送新源码。若接口变化或校验失败，工作流会停止。若 GitHub 因仓库长期无活动暂停定时工作流，请在 Actions 中重新启用。

## 维护

两条分支的 `Tailscale/upstream` 记录官方标签和确切提交。集成代码以 `main:Tailscale/` 为准，构建正式版时由工作流同步。对公共集成的修改请提交到 `main` 再手动运行两个渠道。保留 fork 的工作流，不自动引入上游发布任务。

- `prepare.py` 复制官方 iOS 工程到 `.build/tailscale/source`，仅在副本添加入口和拨号适配。直接打开未处理的 Xcode 工程仍是官方客户端。
- `SillTailscale.swift` 负责开关、状态、登录与路由。在应用内功能开启时，Sill 对 `100.64.0.0/10`、`fd7a:115c:a1e0::/48` 及 `*.ts.net` 的远程拨号会走独立的本地单次 TCP 监听。该候选地址失败时不会经系统解析重拨。Sill 可继续尝试其他候选地址。
- `Bridge/` 根据已授权的节点表查找目标，用用户态网络栈转发字节流。原版的 TLS、证书固定、配对和会话协议保持不变。升级 Go 模块时需复查 tsnet 的 `NetstackDialTCP` 接口，并重跑测试。
- `release.py` 选版，`merge.sh` 对照上游并暂存源码，`build.sh` 编译，`package.sh` 检查未签名包，`publish.py` 校验并发布到 fork。自动化只需默认 GitHub Actions 令牌，编译任务仅有读取权限。

在 Apple 芯片 Mac 上安装 Xcode 27.1 或更新的兼容版本、Python 3、Go 1.27.4 或更高版本。完整克隆需要包含提交历史。切换到相应分支，在仓库根目录执行以下命令。

```bash
Tailscale/Tests/run.sh
(cd Tailscale/Bridge && go test -tags=ts_omit_logtail ./...)
python3 -m unittest discover -s Tailscale/Tests -p 'test_*.py'
Tailscale/build.sh
```

IPA 与校验文件位于 `.build/tailscale/`。还可用 `xcrun simctl list devices available` 找到现有的 iOS 模拟器，运行 `Tailscale/Tests/Simulator/run.sh <UDID>`。该测试使用本地控制服务、两个 tsnet 节点及 TLS 回显端点，覆盖登录、IPv4、IPv6、MagicDNS、证书固定和重启。真机串流需要另行使用自己网络中的 Mac 测试。
