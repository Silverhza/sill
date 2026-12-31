# Sill 的 Tailscale 整合與發布流程

[简体中文](https://github.com/Silverhza/sill/blob/main/Tailscale/README.md) · [English](https://github.com/Silverhza/sill/blob/main/Tailscale/docs/BUILD.en.md) · **繁體中文** · [日本語](https://github.com/Silverhza/sill/blob/main/Tailscale/docs/BUILD.ja.md) · [한국어](https://github.com/Silverhza/sill/blob/main/Tailscale/docs/BUILD.ko.md)

[下載、LiveContainer 訂閱來源、安裝與配對](README.zh-Hant.md) · [執行 GitHub Actions](https://github.com/Silverhza/sill/actions/workflows/sill-tailscale.yml)

## 同步策略

[main](https://github.com/Silverhza/sill/tree/main) 追蹤官方 Nightly，[ios-stable](https://github.com/Silverhza/sill/tree/ios-stable) 追蹤正式版。後者沿用最初的分支名稱，現在也包含 Mac 版。兩個分支各自以 `Tailscale/upstream` 記錄上游標籤和提交。整合程式碼以 `main:Tailscale/` 為準。修改後，手動選擇 `both` 即可重新建置兩個頻道的版本。

- 系統在每小時的第 7、22、37、52 分鐘各檢查一次，實際執行時間取決於 GitHub 排程。同步流程只處理已發布的版本。正式版依 `vX.Y.Z` 標籤辨識，若有多個版本待處理，每次依版本順序處理一個。Nightly 會從[官方版本說明](https://github.com/Saffsanity/sill/releases/tag/nightly)讀取提交 ID，建置時再與實際標籤核對。若 Nightly 標籤在兩次檢查之間多次移動，就無法補發已被取代的中間版本。
- `release.py` 選擇版本並檢查安裝套件、校驗檔與訂閱來源。若檔案完整且上游版本未變，就會略過建置。手動執行時，會取得所選頻道的最新版本並強制重新封裝。若 GitHub 因儲存庫長期沒有活動而暫停排程，可在 Actions 重新啟用。
- `merge.sh` 在暫時簽出的工作目錄中保留整合目錄、儲存庫首頁 `.github/README.md` 和目標分支的工作流程檔案。其餘納入版本控制的檔案都會逐一與上游比對。若有人直接修改上游檔案、標籤指向的提交變動，或整合所需的介面有變更，檢查程序就會中止建置。
- 隔離的唯讀編譯工作通過後，發布工作才會重建並核對相同的 Git 樹，新增一筆以上游提交為父提交之一的同步記錄，再以一般方式推送到對應分支。發布工作不會執行編譯產生的二進位檔。使用 GitHub Actions 預設的權杖即可，無須提供 Tailscale 金鑰或 Apple 憑證。
- `publish.py` 檢查兩端的套件識別碼、版本、組建編號、頻道、提交與校驗值，發布後再驗證 GitHub 上的檔案雜湊值。每個正式版各自保留 `ios-vX.Y.Z` 標籤，Nightly 則只更新 `ios-nightly` 預覽版。兩種安裝套件和 SHA-256 校驗檔也會以 Actions 成品的形式保留 90 天。
- iOS 組建編號等於上游指定版本的歷史提交總數，加上 `Tailscale/ios-build-offset` 中的偏移量，目前為 2。若要以同一個上游提交發布 iOS 修正，可遞增偏移量。在本機手動發布時，只有 Mac 版的所有建置輸入都未變更，才可沿用上一次發布的 Mac 安裝套件。
- `feed.py` 從實際的 IPA 讀取版本和隱私權使用說明，寫入 LiveContainer 使用的 `buildNumber` 與 AltStore 使用的 `buildVersion`。每個發行版本都附有 JSON 檔。安裝套件通過驗證後，流程會在獨立的 [feeds 分支](https://github.com/Silverhza/sill/tree/feeds)同步更新該頻道的訂閱檔與 Mac 版發布資訊。Stable 與 Nightly 的 IPA 訂閱來源彼此獨立。部分用戶端需要手動重新整理來源並安裝更新。

## 程式碼隔離

上游的 `Sources/`、`iOSClient/`、`Package.swift`、封裝指令稿，以及根目錄的 README 均維持原樣。直接建置上游專案會得到原版 Sill。下列指令稿只會修改 `.build/` 內的副本。

| 目錄或指令稿 | 用途 |
| --- | --- |
| `Bridge/` | 將 [tsnet](https://tailscale.com/docs/features/tsnet) 以 Go 靜態函式庫的形式連結到兩端，不會建立系統 VPN。iOS 只負責發起連線，macOS 專用檔案則負責接收入站連線。兩端都沿用 Sill 的 TLS、憑證釘選與配對機制。 |
| `prepare.py`、`SillTailscale.swift` | 整合 iOS 連線畫面、登入狀態與連線邏輯。使用者啟用功能後，遠端連線的 `100.64.0.0/10`、`fd7a:115c:a1e0::/48`、`*.ts.net` 候選位址只會透過已授權的節點清單解析。連線經由一次性的本機回送連接埠轉送。若連線失敗，仍可嘗試其他候選位址。 |
| `Tailscale/iOS/` | 整合 iOS 的位址選擇與自動重新連線流程，保留 Sill 的配對、憑證固定與重試次數限制。 |
| `Mac/`、`mac-project.py` | 處理 Mac 設定、節點生命週期及 SwiftPM 連結。只有在「遠端存取」已開啟且 Sill 成功繫結連接埠後，才會允許將送往此節點 Tailscale IP 的連線轉送至本機 `127.0.0.1` 的相同連接埠。關閉遠端存取或更換連接埠會撤銷原有授權。Sill 的配對資訊和經過簽署的位址更新都會包含節點位址。 |
| `Tailscale/Updates/` | 提供獨立的 Mac 版更新檢查、快取與頻道切換介面。只接受 `Silverhza/sill` 對應頻道的標籤、狀態和固定 ZIP 路徑。若 GitHub API 限制請求頻率，則改讀同一儲存庫 `feeds` 分支的 `mac-stable.json` 或 `mac-nightly.json`，並套用相同的驗證規則。透過 Git 樹 ID 區分同一版本的不同組建。官方安裝程式要求原作者的簽章。此目錄另含選用的本機簽署安裝工具。 |

公開的 Mac ZIP 採用臨時簽署，未經 Apple 公證，仍可手動安裝。若要在本機簽署，請將 Sill 安裝在 `/Applications/Sill.app`，並在這台 Mac 上[使用 Xcode 建立 Apple Development 憑證](https://developer.apple.com/documentation/xcode/sharing-your-teams-signing-certificates)。若已有有效的憑證和對應的私密金鑰，即可略過建立步驟，無須匯出或上傳私密金鑰。

在 **Sill 設定 → 一般 → 本機簽署** 查看簽署狀態、憑證和有效期限。按一下「如何取得憑證」可開啟教學。即使沒有新版本，也可以按 **立即簽署並重新啟動** 為已安裝的公開版簽署。有更新時（包括切換頻道後），請按 **更新并重启**。初次確認憑證後，只要憑證和私密金鑰仍可用，之後更新會自動沿用。手動以公開 ZIP 中的 App 覆蓋會改變簽章。

Sill 會比對 GitHub 提供的 SHA-256，確認 ZIP 無誤後在本機簽署，私密金鑰不會離開這台 Mac。更新只替換 App，保留設定、配對記錄和 Tailscale 資料。安裝期間只暫存舊版以便失敗時還原，系統不會保留備份 ZIP。首次變更簽署身分時，macOS 可能要求重新授權或允許取用鑰匙圈，日後仍可能再次詢問。

本分支的 **Nightly** 未包含 Sill Camera 系統延伸功能，使用個人憑證重新簽署也無法恢復。虛擬遊戲控制器還需要 Apple 授予 [Virtual HID](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.developer.hid.virtual.device) 權限。Stable 0.7.0 尚未包含這兩項功能。

請在 iOS 上允許 Sill 存取區域網路。啟用內建 Tailscale 後，以一般方式連線到已儲存的 Mac 時，Sill 會優先使用 Bonjour 或與目前 Wi-Fi 位於同一子網路的區域網路位址，再嘗試上次連線成功的 Tailscale 位址。Mac 清單中的「优先 Wi-Fi」和「优先 Tailscale」表示嘗試連線的順序。「节点在线」表示節點可用。串流開始後，視窗選擇列的齒輪按鈕和工作階段設定中的連線資訊會顯示實際路徑。

若無法透過區域網路連線，Sill 會嘗試使用 Tailscale。串流期間若 Wi-Fi 連線中斷，Sill 會自動嘗試透過可用的 Tailscale 位址重新連線。畫面和聲音可能短暫中斷。重新連上 Wi-Fi 後，Sill 會維持目前的串流，透過可信任的 Bonjour 記錄嘗試建立新連線，也可以從 Mac 簽署的位址清單中選用同一子網路內的 IPv4 位址。確認是同一台 Mac 後，才會自動切回區域網路。檔案傳輸可能會延後切換。選擇「遠端連線」（Connect Remotely）會優先嘗試已儲存的 Tailscale 位址，並在目前的 Wi-Fi 上維持遠端連線。離開後再連上 Wi-Fi，才會恢復自動切換。

只有建置 Mac 版時，`MacProxy/prepare.py` 才會將鎖定版本的 Tailscale 模組解壓縮至 `.build/ts-mac/`，核對版本號與 DERP 用戶端原始碼檔案的 SHA-256 後修改副本。Go 透過 `-modfile` 使用這份副本。升級 Tailscale 時，請重新檢查整合位置與雜湊值。只有 DERP 中繼連線使用代理伺服器。建立連線的整個過程（含 HTTP CONNECT 與 TLS）限時 3 秒，失敗時改為直接連線到中繼伺服器。若代理連線建立後 5 秒內斷線重連，也會先直接連線一次，後續新連線再嘗試使用代理伺服器。套用設定會讓節點重新連線。裝置間的 UDP 直接連線、系統代理伺服器設定與 iOS 端均不受影響。

登入狀態保存在應用程式支援目錄中，並排除於系統備份之外。Mac 使用 `~/Library/Application Support/SillTsnet-Mac/`，iOS 使用 App 的私有目錄。升級 Go 模組時，請重新檢查 `NetstackDialTCP` 與監聽器的行為，並重新執行測試。

## 在本機重現建置流程

在配備 Apple 晶片的 Mac 上安裝 Xcode 27.1 或更新的相容版本、Python 3，以及 Go 1.27.4 或更新版本。請完整複製儲存庫，保留 Git 歷史記錄。切換到對應分支後，在儲存庫根目錄執行下列指令。

```bash
Tailscale/Tests/run.sh
Tailscale/Mac/test.sh
Tailscale/Updates/test.sh
(cd Tailscale/Bridge && go test -race -tags=ts_omit_logtail ./...)
python3 -m unittest discover -s Tailscale/Tests -p 'test_*.py'
Tailscale/build.sh
Tailscale/mac-build.sh
```

IPA、Mac 通用版 ZIP 和校驗檔都位於 `.build/tailscale/`。測試會使用本機控制服務和真正的 tsnet 節點，無須個人帳號。使用 `xcrun simctl list devices available` 找到可用的 iOS 模擬器，再執行 `Tailscale/Tests/Simulator/run.sh <UDID>`，即可測試本機授權、IPv4、IPv6、MagicDNS、TLS 1.3、憑證釘選與重新啟動。要測試完整串流，仍需兩台實體裝置及相應的授權。
