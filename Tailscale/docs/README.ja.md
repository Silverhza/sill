# Sill · Tailscale 内蔵版

[简体中文](https://github.com/Silverhza/sill#readme) · [English](https://github.com/Silverhza/sill/blob/main/Tailscale/docs/README.en.md) · [繁體中文](https://github.com/Silverhza/sill/blob/main/Tailscale/docs/README.zh-Hant.md) · **日本語** · [한국어](https://github.com/Silverhza/sill/blob/main/Tailscale/docs/README.ko.md)

iPhone や iPad から自分の Mac にリモート接続できます。この [Sill](https://github.com/Saffsanity/sill) の非公式フォークでは、両方のアプリに Tailscale を組み込みました。**Tailscale を別途インストールする必要はありません。システムの VPN はほかの用途に使えます。** 初期設定ではオフで、オンにしても Tailscale を使うのは Sill のリモート接続だけです。

## ダウンロード

| チャンネル | iPhone / iPad | Mac ユニバーサル版 | IPA 配信ソース | リリースノート |
| --- | --- | --- | --- | --- |
| Stable（安定版） | [未署名 IPA](https://github.com/Silverhza/sill/releases/latest/download/Sill-Tailscale-unsigned.ipa) | [ZIP をダウンロード](https://github.com/Silverhza/sill/releases/latest/download/Sill-Tailscale-macOS.zip) | [stable.json](https://raw.githubusercontent.com/Silverhza/sill/feeds/stable.json) | [安定版](https://github.com/Silverhza/sill/releases/latest) |
| Nightly（ナイトリー版） | [未署名 IPA](https://github.com/Silverhza/sill/releases/download/ios-nightly/Sill-Tailscale-nightly-unsigned.ipa) | [ZIP をダウンロード](https://github.com/Silverhza/sill/releases/download/ios-nightly/Sill-Tailscale-macOS-nightly.zip) | [nightly.json](https://raw.githubusercontent.com/Silverhza/sill/feeds/nightly.json) | [ナイトリー版](https://github.com/Silverhza/sill/releases/tag/ios-nightly) |

iOS 17、iPadOS 17、macOS 14 以降に対応しています。Mac 版は Apple シリコン搭載モデルと Intel 搭載モデルの両方で動作します。各[リリース](https://github.com/Silverhza/sill/releases)には SHA-256 チェックサムファイルが付属します。両方の端末で同じチャンネルを使うことをおすすめします。迷ったら Stable をお選びください。

### LiveContainer や AltStore 形式に対応したアプリでソースを追加する

LiveContainer でソース管理を有効にし、**Sources → ＋** をタップします。下のどちらか一方の URL を貼り付けてソースを追加してください。ソースを更新し、バージョン番号とビルド番号を確認してから「インストール」をタップします。LiveContainer のバージョンによっては、先に Sources アドオンを有効にする必要があります。

**Stable（安定版）**

```text
https://raw.githubusercontent.com/Silverhza/sill/feeds/stable.json
```

**Nightly（ナイトリー版）**

```text
https://raw.githubusercontent.com/Silverhza/sill/feeds/nightly.json
```

Stable と Nightly の IPA は別々のソースから配信されます。Mac で更新チャンネルを変更しても、iOS のソースは切り替わりません。新しいバージョンが表示されない場合は、選択中のソースを手動で更新し、ビルド番号を確認してください。

チャンネルを切り替えるときは、現在のソースを無効にしてから新しいソースを追加してください。どちらも同じバンドル ID を使うため、一方をインストールするともう一方が上書きされることがあります。

配信される IPA は未署名です。端末に直接インストールする場合は、ご自身で署名してください。ウィジェットなどの拡張機能にも個別の署名が必要です。App Groups を利用できるかどうかは、証明書とインストール方法によって異なります。コンテナ内で実行すると、拡張機能やバックグラウンド動作、一部のシステム権限が制限されることがあります。

### Mac へのインストールとアップデート

ZIP を展開し、旧版の Sill を終了してから、`Sill.app` を「アプリケーション」フォルダに移動してください。このビルドにはアドホック署名を使用しており、Apple の公証は受けていません。macOS の「システム設定 → プライバシーとセキュリティ」で起動の許可を求められる場合があります。バージョンを変更すると、画面収録とアクセシビリティの許可が再度必要になることもあります。

**Sill の設定 → 一般 → Update channel** で、安定版とナイトリー版を切り替えられます。初回はインストールしたパッケージのチャンネルが選ばれ、以降は選択したチャンネルが保存されます。自動確認をオンにすると、1 日 1 回 `Silverhza/sill` の更新を確認します。「Check Now」をクリックすれば、いつでも確認できます。通常はこれまでどおり ZIP をダウンロードし、手動でアプリを入れ替えられます。新しい Nightly から安定版に戻す場合は Stable を選びます。

<a name="mac-signing"></a>

### この Mac で Sill に署名する（任意）

アップデートがなくても、インストール済みの公開版に署名できます。更新時に同じ証明書を使うと、macOS で許可した権限を引き継ぎやすくなります。

1. Sill が `/Applications/Sill.app` にあることを確認します。**Sill の設定 → 一般 → ローカル署名** で署名の状態、証明書、有効期限を確認できます。「証明書の取得方法」をクリックすると、この手順が開きます。この Mac に有効な Apple Development 証明書と対応する秘密鍵があれば、手順 3 に進んでください。
2. この Mac に [Xcode](https://apps.apple.com/app/xcode/id497799835) をインストールして開き、**Xcode → Settings → Apple Accounts**（バージョンによっては Accounts）で Apple Account にサインインします。自分の **Personal Team** を選び、**Manage Certificates → + → Apple Development** で証明書を作成して「Done」をクリックします。秘密鍵はこの Mac に保存されます。書き出しやアップロードは不要です。詳しくは [Apple の Xcode 署名ガイド](https://developer.apple.com/documentation/xcode/sharing-your-teams-signing-certificates)をご覧ください。
3. 「ローカル署名」に戻り、「再読み込み」をクリックし、証明書が複数あれば使用するものを選びます。**今すぐ署名して再起動** をクリックし、確認画面で承認します。初めて署名を切り替えたときやその後に、macOS が画面収録、アクセシビリティ、キーチェーンへのアクセス許可を再度求めることがあります。

チャンネルを切り替えた場合も含め、更新が表示されたら **Sill の設定 → 一般** で **Update & Restart** をクリックします。初回の更新時に証明書を確認することもできます。元の証明書と秘密鍵が引き続き有効であれば、以降は自動で使われ、選び直す必要はありません。公開 ZIP 内のアプリで上書きすると署名が変わります。

Sill はダウンロードした更新ファイルの SHA-256 を GitHub の公開値と照合します。署名や更新で入れ替わるのはアプリ本体だけで、設定、ペアリング情報、Tailscale のデータは保持されます。失敗時の復旧用に旧版を一時的に保持しますが、バックアップ ZIP は残りません。

このフォークの **Nightly** には Sill Camera システム機能拡張が含まれず、個人の証明書で再署名しても復元できません。仮想ゲームコントローラには Apple の [Virtual HID](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.developer.hid.virtual.device) の使用許可も必要です。Stable 0.7.0 にはどちらの機能もまだありません。

## 初めて接続するとき

1. Mac で **Sill の設定 → リモートアクセス** を開き、リモートアクセスを有効にします。「Use Tailscale in Sill」をオンにし、「Sign in with Tailscale」をクリックしてブラウザで認証します。Mac のアドレスと待ち受けポートが表示されるまでお待ちください。インターネット経由のアクセスを有効にしたり、ルーターでポート転送を設定したりする必要はありません。
2. iPhone または iPad の接続画面で **Tailscale** をタップし、スイッチをオンにして同じ Tailscale ネットワークにログインします。管理者の承認が必要な場合は、`sill-mac` と `sill-ios` の両方を承認してもらってください。iOS 側のノードから Mac のリモートアクセスポート（初期設定では TCP 7455）への接続も許可してください。
3. Sill の通常の手順でペアリングコードをスキャンします。手動で接続する場合は、Mac に表示された Tailscale の IP アドレスまたは `*.ts.net` の完全なドメイン名と、実際のポート番号、ペアリングコードを入力します。ペアリング済みの端末に LAN 内のアドレスしか保存されていない場合は、同じ LAN 内で一度接続し直すと新しいアドレスを取得できます。
4. iPhone または iPad で Sill に「ローカルネットワーク」へのアクセスを許可し、ペアリング済みの Mac をタップします。同じ LAN 内でリモート接続を試すには、Mac を長押しして「リモートで接続」（Connect Remotely）を選びます。

### Wi-Fi と Tailscale の切り替え

iOS で内蔵の Tailscale を有効にして保存済みの Mac をタップすると、前回は Tailscale 経由で接続していても、まず LAN 経由での接続を試みます。Sill は Bonjour で Mac を探すか、現在の Wi-Fi と同じサブネットにある LAN アドレスを使います。LAN で接続できなければ、利用可能な Tailscale アドレスを試します。

- **接続前**に Mac の一覧に表示される「Wi-Fi first」や「Tailscale first」は、最初に試す経路を示します。「Node online」は Tailscale を利用できる状態を示します。
- **ストリーミング中**は、ウインドウ選択バーの歯車ボタンに、Wi-Fi や Tailscale など、実際に使用中の経路が表示されます。セッション設定の接続情報でも確認できます。
- **Wi-Fi から離れて** LAN 接続が切れると、Tailscale が利用できる場合は自動的に Tailscale 経由で再接続を試みます。映像や音声が一時的に途切れることがあります。
- **Wi-Fi に再接続すると**、Sill は信頼できる Bonjour の登録情報か、Mac が署名したアドレス一覧にある同一サブネットの IPv4 アドレスを使って接続を試みます。同じ Mac だと確認できればストリーミングは自動的に Wi-Fi に戻り、確認できなければ Tailscale を使い続けます。ファイルの転送中は、転送が終わるまで切り替えを待つことがあります。

**リモートで接続**（Connect Remotely）を選ぶと、その Mac の保存済みの Tailscale アドレスを最初に試します。リモート接続をテストできるように、その時点の Wi-Fi につながっている間はリモート接続を維持します。いったん Wi-Fi を離れてから再接続すると、再び自動で LAN に切り替えられます。

各端末の Sill がそれぞれ 1 台の Tailscale ノードとして動作します。Sill を終了すると、その端末のノードも停止します。Tailscale をオフにしてもログイン状態は維持されます。ノードの登録を取り消すには、端末に保存された認証情報を消去したうえで、[Tailscale 管理コンソール](https://login.tailscale.com/admin/machines)から該当のノードを削除してください。

### Mac の DERP 中継用プロキシ

Mac で内蔵の Tailscale を有効にすると、初期設定ではローカルの Clash（`127.0.0.1:7897`）経由で DERP 中継サーバーに接続します。**Sill の設定 → リモートアクセス → Tailscale** でプロキシをオフにしたり、ホストとポートを変更したりできます。平文の HTTP CONNECT に対応する HTTP ポートまたは混合ポートを選び、ホスト欄には URL スキームを付けずにホスト名か IP アドレスだけを入力してください。プロキシ認証には対応していません。「Apply」をクリックすると Mac のノードが再接続するため、配信が中断する場合があります。

このプロキシを使うのは DERP 接続だけです。端末間の UDP 直接接続、システムのプロキシ設定、iOS 版には影響しません。プロキシ経由の接続に失敗すると、中継サーバーに直接接続し、次に DERP 接続を確立するときに再びプロキシを試します。ステータスには直近の DERP 接続の状況が表示されます。現在の配信では別の経路を使っている場合があります。

## 公式リリースへの追従

[GitHub Actions](https://github.com/Silverhza/sill/actions/workflows/sill-tailscale.yml) が 15 分ごとに、公式の安定版と随時更新される Nightly を確認します。各チャンネルで公式リリースに使われたコミットを特定し、同期、テスト、ビルド、公開を個別に行います。実行時刻は GitHub のスケジュールや Mac ビルド環境の空き状況によって前後します。手動で実行するときは、ブランチに `main` を指定し、`stable`、`nightly`、`both` のいずれかを選びます。

[ビルド手順とコードの分離方法](BUILD.ja.md) · [公式プロジェクトの説明](https://github.com/Silverhza/sill/blob/main/README.md) · [Apache 2.0 ライセンス](https://github.com/Silverhza/sill/blob/main/LICENSE)
