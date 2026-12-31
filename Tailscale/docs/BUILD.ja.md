# Sill への Tailscale の組み込みとリリース手順

[简体中文](https://github.com/Silverhza/sill/blob/main/Tailscale/README.md) · [English](https://github.com/Silverhza/sill/blob/main/Tailscale/docs/BUILD.en.md) · [繁體中文](https://github.com/Silverhza/sill/blob/main/Tailscale/docs/BUILD.zh-Hant.md) · **日本語** · [한국어](https://github.com/Silverhza/sill/blob/main/Tailscale/docs/BUILD.ko.md)

[ダウンロード、LiveContainer の配信ソース、インストールとペアリング](README.ja.md) · [GitHub Actions を実行](https://github.com/Silverhza/sill/actions/workflows/sill-tailscale.yml)

## 上流との同期

[main](https://github.com/Silverhza/sill/tree/main) は公式の Nightly に、[ios-stable](https://github.com/Silverhza/sill/tree/ios-stable) は公式の安定版に追従します。後者は初期のブランチ名を引き継いでおり、現在は Mac 版も含みます。各ブランチの `Tailscale/upstream` に、上流のタグとコミットを記録します。両ブランチで使う統合コードの基準は `main:Tailscale/` です。変更後に `both` を指定して手動実行すると、両方のチャンネルを再ビルドできます。

- 毎時 7 分、22 分、37 分、52 分に更新を確認します。実際の実行時刻は GitHub のスケジュールによって前後します。対象は公開済みのリリースに限ります。安定版では `vX.Y.Z` 形式のタグを対象とし、未処理のバージョンが複数あるときは古い順に 1 回に 1 件ずつ処理します。Nightly では[公式リリースノート](https://github.com/Saffsanity/sill/releases/tag/nightly)からコミット ID を取得し、ビルド時に実際のタグの参照先と照合します。次の確認を待つ間に Nightly のタグが更新されると、見逃したビルドを後から公開することはできません。
- `release.py` は対象バージョンを選び、配布パッケージ、チェックサムファイル、配信ソースを確認します。すべてそろっていて上流のバージョンに変更がなければ、処理をスキップします。手動実行では、指定した各チャンネルの最新版を毎回パッケージ化し直します。リポジトリに長期間動きがなく、GitHub が定期実行を停止した場合は、Actions から再度有効にできます。
- `merge.sh` は一時的なチェックアウトで、統合コードのディレクトリ、リポジトリのトップページに表示する `.github/README.md`、同期先ブランチのワークフローファイルを保持します。それ以外の Git 管理下のファイルは、上流のファイルと 1 つずつ照合します。上流由来の部分が直接編集されていたり、タグの参照先や統合コードの組み込みに使うインターフェイスが変わっていたりすると、検証に失敗し、ビルドを中止します。
- 独立した読み取り専用のビルドジョブが成功すると、公開ジョブが同じ Git ツリーを再構成して照合します。上流のコミットを親に持つ同期コミットを追加し、対象ブランチに通常の手順でプッシュします。公開ジョブは生成したバイナリを実行しません。GitHub Actions の標準トークンだけで実行でき、Tailscale のキーや Apple の証明書は不要です。
- `publish.py` は、両アプリのバンドル ID、バージョン、ビルド番号、チャンネル、コミット、チェックサムを確認し、公開後に GitHub 上のファイルのハッシュ値を検証します。安定版はリリースごとに `ios-vX.Y.Z` タグを残します。Nightly は `ios-nightly` のプレリリースのみを更新します。両方のインストールパッケージと SHA-256 チェックサムファイルは、Actions の成果物としても 90 日間保存されます。
- iOS のビルド番号は、上流の指定コミットから履歴をたどって数えたコミット総数に、`Tailscale/ios-build-offset` の値（現在は 2）を加えたものです。同じ上流コミットを使って iOS 版の修正を配布する場合は、この値を増やします。ローカルで手動リリースを行う際、前回の Mac 版パッケージを再利用できるのは、Mac 版のビルドに使うファイルや設定に変更がない場合に限ります。
- `feed.py` は実際の IPA からバージョンとプライバシー権限の使用目的を読み取り、LiveContainer 用の `buildNumber` と AltStore 用の `buildVersion` を書き込みます。各リリースには JSON が付属します。パッケージの検証後、独立した [feeds ブランチ](https://github.com/Silverhza/sill/tree/feeds)で該当する配信ソースと Mac 版のリリース情報を同時に更新します。Stable と Nightly では IPA の配信ソースが分かれています。クライアントによっては、ソースの更新とインストールを手動で行う必要があります。

## 上流コードと統合コードの分離

上流の `Sources/`、`iOSClient/`、`Package.swift`、パッケージ作成スクリプト、ルートの README はそのまま維持します。上流のプロジェクトから直接ビルドすると、オリジナル版が生成されます。以下のスクリプトが変更を加えるのは `.build/` 内のコピーだけです。

| ディレクトリ・スクリプト | 役割 |
| --- | --- |
| `Bridge/` | Go の静的ライブラリとして [tsnet](https://tailscale.com/docs/features/tsnet) を両アプリにリンクします。システム VPN は作成しません。iOS 版は接続の開始のみを担当し、macOS 専用のコードが着信接続を受け付けます。どちらも Sill の TLS、証明書ピンニング、ペアリングの仕組みを引き継ぎます。 |
| `prepare.py`、`SillTailscale.swift` | iOS の接続画面、ログイン状態の管理、接続処理を担当します。Tailscale を有効にすると、リモート接続の候補のうち `100.64.0.0/10`、`fd7a:115c:a1e0::/48`、`*.ts.net` に該当する宛先は、承認済みノードの一覧だけを使って解決します。接続ごとに 1 回限りのループバックポートを使って転送し、失敗したときはほかの候補を試せます。 |
| `Tailscale/iOS/` | iOS での接続先アドレスの選択と自動再接続を制御します。Sill のペアリング、証明書ピンニング、再試行回数の上限は維持します。 |
| `Mac/`、`mac-project.py` | Mac 版の設定、ノードの起動と停止、SwiftPM でのリンクを担当します。リモートアクセスが有効で、Sill がポートのバインドに成功したときだけ、このノードの Tailscale IP からローカルの `127.0.0.1` の同じポートへの転送を許可します。リモートアクセスをオフにするかポートを変更すると、以前の転送許可を取り消します。Sill のペアリング情報と署名付きのアドレス更新にはノードのアドレスが含まれます。 |
| `Tailscale/Updates/` | Mac 版の更新確認、キャッシュ、チャンネル切り替え画面を独立して実装しています。`Silverhza/sill` の対象チャンネルに対応するタグ、公開状態、所定の ZIP パスを確認します。GitHub API のレート制限に達すると、同じリポジトリの `feeds` ブランチから `mac-stable.json` または `mac-nightly.json` を取得し、同じ基準で検証します。同じバージョンの新しいビルドは Git ツリー ID で識別します。公式インストーラには原作者の署名が必要です。このディレクトリには、任意で使えるローカル署名用のインストーラも含まれます。 |

Mac 版の公開 ZIP はアドホック署名付きで、Apple の公証は受けていません。従来どおり手動でインストールできます。この Mac で署名する場合は Sill を `/Applications/Sill.app` に置き、[Xcode で Apple Development 証明書を作成](https://developer.apple.com/documentation/xcode/sharing-your-teams-signing-certificates)します。有効な証明書と対応する秘密鍵がすでにあれば作成は不要です。秘密鍵を書き出したりアップロードしたりする必要はありません。

**Sill の設定 → 一般 → ローカル署名** で署名の状態、証明書、有効期限を確認できます。「証明書の取得方法」で手順が開きます。更新がなくても **今すぐ署名して再起動** でインストール済みの公開版に署名できます。チャンネルの切り替えを含む更新には **Update & Restart** を使います。初回に証明書を確認すると、以降は証明書と秘密鍵が有効な限り自動で使われます。公開 ZIP 内のアプリで上書きすると署名が変わります。

Sill は ZIP の SHA-256 を GitHub の公開値と照合し、この Mac で署名します。秘密鍵は Mac に残ります。更新で入れ替わるのはアプリ本体だけで、設定、ペアリング情報、Tailscale のデータは保持されます。失敗時の復旧用に旧版を一時的に保持しますが、バックアップ ZIP は残りません。初めて署名を切り替えたときやその後に、macOS が権限の再設定やキーチェーンへのアクセス許可を求めることがあります。

このフォークの **Nightly** には Sill Camera システム機能拡張が含まれず、個人の証明書で再署名しても復元できません。仮想ゲームコントローラには Apple の [Virtual HID](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.developer.hid.virtual.device) の使用許可も必要です。Stable 0.7.0 にはどちらの機能もまだありません。

iOS では Sill にローカルネットワークへのアクセスを許可してください。内蔵の Tailscale を有効にして保存済みの Mac に通常の手順で接続するときは、前回接続できた Tailscale アドレスよりも、Bonjour で見つかった Mac や現在の Wi-Fi と同じサブネットにある LAN アドレスを優先します。Mac 一覧の「Wi-Fi first」と「Tailscale first」は接続を試す順序を示し、「Node online」はノードを利用できることを示します。ストリーミング中の経路は、ウインドウ選択バーの歯車ボタンと、セッション設定の接続情報に表示されます。

LAN で接続できなければ Tailscale を試します。ストリーミング中に Wi-Fi が切断されると、利用可能な Tailscale アドレスで自動的に再接続を試みます。映像や音声が一時的に途切れることがあります。Wi-Fi に再接続すると、Sill は Tailscale でのストリーミングを維持しながら、信頼できる Bonjour の登録情報か、Mac が署名したアドレス一覧にある同一サブネットの IPv4 アドレスを使って新しい接続を確立します。同じ Mac だと確認できた場合にのみ、自動で LAN に戻ります。ファイル転送中は切り替えを待つことがあります。「リモートで接続」（Connect Remotely）を選ぶと、保存済みの Tailscale アドレスを優先し、現在の Wi-Fi ではリモート接続を維持します。Wi-Fi を離れてから再接続すると、自動切り替えが再び有効になります。

Mac 版のビルド時に限り、`MacProxy/prepare.py` が固定バージョンの Tailscale モジュールを `.build/ts-mac/` に展開し、バージョン番号と DERP クライアントのソースファイルの SHA-256 を照合してからコピーに変更を加えます。Go は `-modfile` でこのコピーを参照します。Tailscale の更新時には、変更箇所とハッシュ値を再確認してください。プロキシを使うのは DERP 中継サーバーへの接続だけです。HTTP CONNECT と TLS を含む接続処理全体の制限時間は 3 秒で、失敗した場合は中継サーバーに直接接続します。プロキシ経由の接続が確立してから 5 秒以内に切断と再接続が起きた場合も、1 回だけ直接接続を試し、その後の新規接続では再びプロキシを試します。設定を適用するとノードが再接続します。端末間の UDP 直接接続、システムのプロキシ設定、iOS 版の通信には影響しません。

ログイン情報はアプリケーションサポート用のディレクトリに保存し、システムバックアップの対象から除外します。Mac では `~/Library/Application Support/SillTsnet-Mac/`、iOS ではアプリ専用のディレクトリを使用します。Go モジュールを更新するときは、`NetstackDialTCP` と待ち受け処理の動作を再確認し、テストを再実行してください。

## ローカルでのビルドとテスト

Apple シリコン搭載の Mac に、Xcode 27.1 以降の互換バージョン、Python 3、Go 1.27.4 以降をインストールしてください。Git の全履歴を含めてリポジトリをクローンし、対象ブランチに切り替えてから、リポジトリのルートで次のコマンドを実行します。

```bash
Tailscale/Tests/run.sh
Tailscale/Mac/test.sh
Tailscale/Updates/test.sh
(cd Tailscale/Bridge && go test -race -tags=ts_omit_logtail ./...)
python3 -m unittest discover -s Tailscale/Tests -p 'test_*.py'
Tailscale/build.sh
Tailscale/mac-build.sh
```

IPA、Mac ユニバーサル版の ZIP、チェックサムファイルは `.build/tailscale/` に出力されます。テストではローカルの制御サーバーと実際の tsnet ノードを使うため、個人アカウントは必要ありません。

iOS シミュレータでテストするには、`xcrun simctl list devices available` でシミュレータの UDID を調べ、`Tailscale/Tests/Simulator/run.sh <UDID>` を実行してください。ローカルでの認証、IPv4、IPv6、MagicDNS、TLS 1.3、証明書ピンニング、再起動を検証できます。実際のストリーミングを確認するには、実機を 2 台用意し、それぞれに必要な権限を付与してください。
