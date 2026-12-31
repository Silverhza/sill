# Sill · 內建 Tailscale

[简体中文](https://github.com/Silverhza/sill#readme) · [English](https://github.com/Silverhza/sill/blob/main/Tailscale/docs/README.en.md) · **繁體中文** · [日本語](https://github.com/Silverhza/sill/blob/main/Tailscale/docs/README.ja.md) · [한국어](https://github.com/Silverhza/sill/blob/main/Tailscale/docs/README.ko.md)

用 iPhone 或 iPad 遠端連線到自己的 Mac。這個 [Sill](https://github.com/Saffsanity/sill) 非官方分支在兩端的 App 都內建了 Tailscale，**無須另外安裝 Tailscale，也不會占用系統 VPN**。這項功能預設關閉，啟用後只供 Sill 遠端連線使用。

## 下載

| 更新頻道 | iPhone / iPad | Mac 通用版 | IPA 訂閱來源 | 版本說明 |
| --- | --- | --- | --- | --- |
| Stable 正式版 | [未簽署的 IPA](https://github.com/Silverhza/sill/releases/latest/download/Sill-Tailscale-unsigned.ipa) | [下載 ZIP](https://github.com/Silverhza/sill/releases/latest/download/Sill-Tailscale-macOS.zip) | [stable.json](https://raw.githubusercontent.com/Silverhza/sill/feeds/stable.json) | [正式版](https://github.com/Silverhza/sill/releases/latest) |
| Nightly 每夜版 | [未簽署的 IPA](https://github.com/Silverhza/sill/releases/download/ios-nightly/Sill-Tailscale-nightly-unsigned.ipa) | [下載 ZIP](https://github.com/Silverhza/sill/releases/download/ios-nightly/Sill-Tailscale-macOS-nightly.zip) | [nightly.json](https://raw.githubusercontent.com/Silverhza/sill/feeds/nightly.json) | [每夜版](https://github.com/Silverhza/sill/releases/tag/ios-nightly) |

系統需求為 iOS 或 iPadOS 17 以上、macOS 14 以上。Mac 通用版支援 Apple 晶片和 Intel 處理器。每個[發行版本](https://github.com/Silverhza/sill/releases)都附有 SHA-256 校驗檔。建議兩端選用相同的更新頻道，優先使用 Stable。

### LiveContainer 與支援 AltStore 格式的訂閱工具

在 LiveContainer 啟用來源管理功能，前往 **Sources → ＋**，貼上下方其中一個網址並加入來源。重新整理後，確認版本號碼和組建編號，再點一下「安裝」。部分版本的 LiveContainer 需要先啟用 Sources 擴充功能。

**Stable 正式版**

```text
https://raw.githubusercontent.com/Silverhza/sill/feeds/stable.json
```

**Nightly 每夜版**

```text
https://raw.githubusercontent.com/Silverhza/sill/feeds/nightly.json
```

Stable 和 Nightly 各有獨立的 IPA 訂閱來源。在 Mac 上切換更新頻道不會變更 iOS 的訂閱。若沒看到新版本，請手動重新整理所選的來源，並核對組建編號。

切換頻道時，請先停用舊來源，再加入新來源。兩個頻道使用相同的 App 識別碼，安裝時可能會互相覆蓋。訂閱來源提供的 IPA 尚未簽署，若要直接安裝到系統上，請先自行簽署。小工具等延伸功能也需要個別簽署。App 群組（App Group）能否運作，取決於憑證和安裝方式。在容器內執行時，延伸功能、背景執行及部分系統權限可能會受限。

### 在 Mac 上安裝與更新

將 ZIP 解壓縮，結束舊版 Sill，再把 `Sill.app` 移到「應用程式」檔案夾。這個版本採用臨時簽署（ad hoc），未經 Apple 公證。macOS 可能會要求你前往「系統設定 → 隱私權與安全性」確認開啟。更換版本後，可能需要重新授予螢幕錄製和輔助使用權限。

前往 **Sill 設定 → 一般 → 更新頻道（Update channel）**，即可在正式版和每夜版之間切換。第一次開啟時，預設頻道取決於安裝的版本，之後會記住你的選擇。開啟自動檢查後，Sill 每天會向 `Silverhza/sill` 查詢一次，也可以按一下「立即檢查」。大多數使用者可以照常下載 ZIP 並手動替換 App。即使目前的 Nightly 版本較新，也可以選擇 Stable 切回正式版。

<a name="mac-signing"></a>

### 在 Mac 上為 Sill 簽署（選用）

即使沒有新版本，也可以為已安裝的公開版簽署。往後更新沿用同一張憑證，有助於保留 macOS 授權。

1. 確認 Sill 位於 `/Applications/Sill.app`。前往 **Sill 設定 → 一般 → 本機簽署**，查看簽署狀態、憑證和有效期限。按一下「如何取得憑證」即可開啟本教學。如果這台 Mac 已有有效的 Apple Development 憑證和對應的私密金鑰，請直接前往第 3 步。
2. 在這台 Mac 上安裝並開啟 [Xcode](https://apps.apple.com/app/xcode/id497799835)，前往 **Xcode → Settings → Apple Accounts**（部分版本顯示為 Accounts），登入 Apple 帳號。選擇個人團隊（Personal Team），按一下 **Manage Certificates → + → Apple Development**，建立憑證後按 **Done**。私密金鑰會留在這台 Mac 上，無須匯出或上傳。詳見 [Apple 的 Xcode 憑證指南](https://developer.apple.com/documentation/xcode/sharing-your-teams-signing-certificates)。
3. 回到「本機簽署」，按一下「重新整理」並選好憑證，再按 **立即簽署並重新啟動** 並確認。首次變更簽署身分時，macOS 可能要求重新授予螢幕錄製、輔助使用或鑰匙圈存取權限，日後仍可能再次詢問。

有更新時（包括切換頻道後），請前往 **Sill 設定 → 一般**，按一下 **更新并重启**。也可以在第一次更新時直接確認憑證。只要原憑證和私密金鑰仍可用，之後更新會自動沿用，無須重新選擇。手動以公開 ZIP 中的 App 覆蓋會改變簽章。

Sill 會用 GitHub 提供的 SHA-256 驗證下載的更新檔。簽署和更新只替換 App，保留設定、配對記錄和 Tailscale 資料。舊版只會暫存以供失敗時還原，不會另存備份 ZIP。

本分支的 **Nightly** 未包含 Sill Camera 系統延伸功能，使用個人憑證重新簽署也無法恢復。虛擬遊戲控制器還需要 Apple 授予 [Virtual HID](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.developer.hid.virtual.device) 權限。Stable 0.7.0 尚未包含這兩項功能。

## 第一次連線

1. 在 Mac 上前往 **Sill 設定 → 遠端存取**，啟用「遠端存取」和「在 Sill 內使用 Tailscale」。按一下「登入 Tailscale」，在瀏覽器完成授權，等到畫面顯示這台 Mac 的位址和監聽連接埠。無須開啟「允許來自網際網路的連線」，也無須在路由器設定連接埠轉送。
2. 在 iPhone 或 iPad 的連線畫面點一下 **Tailscale**，開啟開關並登入同一個 Tailscale 網路。如果網路需要管理員核准，請管理員核准 `sill-mac` 和 `sill-ios`，並允許 iOS 節點連線到 Mac 的遠端存取連接埠，預設為 TCP 7455。
3. 依照 Sill 的一般配對流程掃描配對碼。也可以手動輸入 Mac 上顯示的 Tailscale IP 位址或完整的 `*.ts.net` 網域名稱，再輸入實際的連接埠號碼和配對碼。若先前配對的裝置只儲存了區域網路位址，請先在同一個區域網路內重新連線，取得新位址。
4. 在 iPhone 或 iPad 上允許 Sill 存取「區域網路」，再點選已配對的 Mac。要在同一個區域網路內測試遠端連線，可長按這台 Mac，選擇「遠端連線」（Connect Remotely）。

### 在 Wi-Fi 和 Tailscale 之間切換

在 iOS 上啟用內建 Tailscale 後，點選已儲存的 Mac，Sill 會先透過 Bonjour 尋找 Mac，或嘗試與目前 Wi-Fi 位於同一子網路的區域網路位址。即使上次使用 Tailscale，這次也會優先嘗試區域網路。若無法連線，Sill 會嘗試可用的 Tailscale 位址。

- **連線前**，Mac 清單中的「优先 Wi-Fi」或「优先 Tailscale」表示 Sill 會先嘗試哪條路徑。「节点在线」表示 Tailscale 可用。
- **串流時**，視窗選擇列上齒輪按鈕的文字會顯示目前的連線路徑，例如 Wi-Fi 或 Tailscale。你也可以在工作階段設定中查看連線資訊。
- **離開 Wi-Fi 時**，如果區域網路連線中斷且 Tailscale 可用，Sill 會自動嘗試透過 Tailscale 重新連線。畫面和聲音可能短暫中斷。
- **重新連上 Wi-Fi 時**，Sill 會透過可信任的 Bonjour 記錄，或從 Mac 簽署的位址清單中選用同一子網路內的 IPv4 位址。確認是同一台 Mac 後，串流會自動切回 Wi-Fi。若驗證失敗，則繼續使用 Tailscale。正在傳輸檔案時，可能會等到傳輸完成才切換。

選擇「遠端連線」（Connect Remotely）後，Sill 會優先嘗試這台 Mac 已儲存的 Tailscale 位址。只要仍連著當時的 Wi-Fi，Sill 就會維持遠端連線，方便你測試。離開後再連上 Wi-Fi，Sill 就能自動切回區域網路。

兩端的 Sill 各自以一個 Tailscale 節點執行。結束其中一端的 Sill 後，該端便不再提供連線。關閉 Tailscale 會保留登入狀態。清除本機的節點身分後，可前往 [Tailscale 管理主控台](https://login.tailscale.com/admin/machines)撤銷該節點的授權。

### Mac 上的 DERP 中繼代理伺服器

啟用 Mac 內建的 Tailscale 後，Sill 預設會透過本機的 Clash（`127.0.0.1:7897`）連線到 DERP 中繼伺服器。你可以在 **Sill 設定 → 遠端存取 → Tailscale** 關閉代理功能，或變更主機和連接埠。請選用支援明文 HTTP CONNECT 的 HTTP 或混合連接埠。主機欄位只需填入網域名稱或 IP 位址，請勿加上通訊協定前綴。此功能不支援代理伺服器驗證。按一下「套用」會讓 Mac 節點重新連線，可能導致串流中斷。

只有 DERP 連線會使用這個代理伺服器。裝置間的 UDP 直接連線、系統代理伺服器設定和 iOS 端均不受影響。若無法透過代理伺服器連線，Sill 會直接連線到中繼伺服器，並在下次建立 DERP 連線時再次嘗試使用代理伺服器。狀態欄顯示最近一次 DERP 連線的情況，目前的串流可能使用其他路徑。

## 自動同步官方版本

[GitHub Actions](https://github.com/Silverhza/sill/actions/workflows/sill-tailscale.yml) 每 15 分鐘檢查一次上游的正式發行版和持續更新的 Nightly。兩個頻道各自依照官方發布時的確切 Git 提交，同步原始碼、執行測試、建置並發布。實際時間取決於 GitHub 排程和 Mac 建置主機的等候時間。若要手動執行，請在 `main` 分支選擇 `stable`、`nightly` 或 `both`。

[建置流程與程式碼隔離設計](BUILD.zh-Hant.md) · [官方專案說明](https://github.com/Silverhza/sill/blob/main/README.md) · [Apache 2.0 授權條款](https://github.com/Silverhza/sill/blob/main/LICENSE)
