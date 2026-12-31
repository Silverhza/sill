# Sill · Tailscale 내장 버전

[简体中文](https://github.com/Silverhza/sill#readme) · [English](https://github.com/Silverhza/sill/blob/main/Tailscale/docs/README.en.md) · [繁體中文](https://github.com/Silverhza/sill/blob/main/Tailscale/docs/README.zh-Hant.md) · [日本語](https://github.com/Silverhza/sill/blob/main/Tailscale/docs/README.ja.md) · **한국어**

iPhone이나 iPad에서 내 Mac에 원격으로 연결하세요. 이 [Sill](https://github.com/Saffsanity/sill) 비공식 포크는 모바일 앱과 Mac 앱에 모두 Tailscale을 내장했습니다. **Tailscale을 따로 설치할 필요가 없고 시스템 VPN도 그대로 사용할 수 있습니다.** 내장 Tailscale은 기본적으로 꺼져 있으며, 켜면 Sill의 원격 연결에만 사용됩니다.

## 다운로드

| 채널 | iPhone / iPad | Mac 유니버설 버전 | IPA 구독 소스 | 릴리스 노트 |
| --- | --- | --- | --- | --- |
| Stable 정식 버전 | [서명되지 않은 IPA](https://github.com/Silverhza/sill/releases/latest/download/Sill-Tailscale-unsigned.ipa) | [ZIP 다운로드](https://github.com/Silverhza/sill/releases/latest/download/Sill-Tailscale-macOS.zip) | [stable.json](https://raw.githubusercontent.com/Silverhza/sill/feeds/stable.json) | [정식 버전](https://github.com/Silverhza/sill/releases/latest) |
| Nightly 나이틀리 빌드 | [서명되지 않은 IPA](https://github.com/Silverhza/sill/releases/download/ios-nightly/Sill-Tailscale-nightly-unsigned.ipa) | [ZIP 다운로드](https://github.com/Silverhza/sill/releases/download/ios-nightly/Sill-Tailscale-macOS-nightly.zip) | [nightly.json](https://raw.githubusercontent.com/Silverhza/sill/feeds/nightly.json) | [나이틀리 빌드](https://github.com/Silverhza/sill/releases/tag/ios-nightly) |

iOS 및 iPadOS 17 이상, macOS 14 이상에서 사용할 수 있습니다. Mac용 패키지는 Apple Silicon과 Intel 프로세서를 모두 지원합니다. 각 [릴리스](https://github.com/Silverhza/sill/releases)에는 SHA-256 체크섬 파일이 포함되어 있습니다. 두 기기에서 같은 채널을 사용하는 것이 좋습니다. 처음에는 Stable을 권장합니다.

### LiveContainer와 AltStore 형식을 지원하는 구독 도구

LiveContainer에서 소스 관리 기능을 켜고 **Sources → ＋**를 선택한 다음 아래 주소 중 하나를 붙여 넣어 추가하세요. 새로 고침 후 버전과 빌드 번호를 확인하고 설치를 누르세요. LiveContainer 버전에 따라 Sources 확장 기능을 먼저 켜야 할 수 있습니다.

**Stable 정식 버전**

```text
https://raw.githubusercontent.com/Silverhza/sill/feeds/stable.json
```

**Nightly 나이틀리 빌드**

```text
https://raw.githubusercontent.com/Silverhza/sill/feeds/nightly.json
```

Stable과 Nightly의 IPA는 별도 소스로 배포됩니다. Mac에서 업데이트 채널을 바꿔도 iOS 구독은 그대로 유지됩니다. 새 버전이 보이지 않으면 선택한 소스를 직접 새로 고침하고 빌드 번호를 확인하세요.

채널을 바꾸려면 기존 소스를 먼저 비활성화한 다음 새 소스를 추가하세요. 두 채널은 앱 식별자가 같아 한쪽을 설치하면 다른 쪽을 덮어쓸 수 있습니다. 구독 소스에서 제공하는 IPA는 서명되지 않았으므로 기기에 직접 설치하려면 먼저 IPA에 서명해야 합니다. 위젯 등의 확장 기능은 별도로 서명해야 하며, 앱 그룹(App Group) 기능은 인증서와 설치 방식에 따라 사용 가능 여부가 달라집니다. 컨테이너에서 실행하면 확장 기능, 백그라운드 동작, 일부 시스템 권한이 제한될 수 있습니다.

### Mac에서 설치 및 업데이트

ZIP 파일의 압축을 풀고 기존 버전을 종료한 다음 `Sill.app`을 ‘응용 프로그램’ 폴더로 옮기세요. 이 빌드는 임시 서명(ad hoc)을 사용하며 Apple의 공증을 받지 않았습니다. macOS에서 ‘시스템 설정 → 개인정보 보호 및 보안’을 열어 앱 실행을 허용해야 할 수 있습니다. 버전을 바꾸면 화면 기록 및 손쉬운 사용 권한을 다시 부여해야 할 수도 있습니다.

**Sill 설정 → 일반 → 업데이트 채널(Update channel)**에서 Stable과 Nightly를 전환할 수 있습니다. 처음에는 설치한 패키지의 채널을 따르며 이후에는 선택한 채널을 기억합니다. 자동 확인을 켜면 하루에 한 번 `Silverhza/sill`에서 업데이트를 확인합니다. ‘지금 확인(Check Now)’을 눌러 직접 확인할 수도 있습니다. 대부분의 사용자는 이전처럼 ZIP 파일을 다운로드해 앱을 직접 교체하면 됩니다. 사용 중인 Nightly가 정식 버전보다 최신이어도 Stable을 선택해 정식 버전으로 돌아갈 수 있습니다.

<a name="mac-signing"></a>

### 이 Mac에서 Sill에 직접 서명하기(선택 사항)

새 버전이 없어도 이미 설치한 공개 버전에 서명할 수 있습니다. 이후 업데이트에 같은 인증서를 사용하면 기존 macOS 권한을 유지하는 데 도움이 됩니다.

1. Sill이 `/Applications/Sill.app`에 설치되어 있는지 확인하세요. **Sill 설정 → 일반 → 로컬 서명**에서 서명 상태, 인증서, 만료일을 확인할 수 있습니다. ‘인증서 발급 방법’를 클릭하면 이 안내가 열립니다. 이 Mac에 유효한 Apple Development 인증서와 해당 개인 키가 이미 있다면 3단계로 건너뛰세요.
2. 이 Mac에 [Xcode](https://apps.apple.com/app/xcode/id497799835)를 설치해 열고 **Xcode → Settings → Apple Accounts**(일부 버전은 Accounts)에서 Apple 계정으로 로그인하세요. 개인 팀(Personal Team)을 선택한 후 **Manage Certificates → + → Apple Development**에서 인증서를 만들고 **Done**을 클릭하세요. 개인 키는 이 Mac에만 보관되므로 내보내거나 업로드할 필요가 없습니다. 자세한 내용은 [Apple의 Xcode 서명 안내](https://developer.apple.com/documentation/xcode/sharing-your-teams-signing-certificates)를 참고하세요.
3. ‘로컬 서명’으로 돌아가 ‘새로 고침’을 클릭한 후 인증서가 여러 개라면 사용할 인증서를 선택하세요. **지금 서명하고 재시동**을 클릭한 다음 확인하세요. 처음 서명을 바꿀 때나 이후에 macOS에서 화면 기록, 손쉬운 사용 또는 키체인 접근 권한을 다시 요청할 수 있습니다.

채널을 바꾼 경우에도 업데이트가 표시되면 **Sill 설정 → 일반**에서 **Update & Restart**를 클릭하세요. 첫 업데이트 때 인증서를 확인해도 됩니다. 이후에는 기존 인증서와 개인 키를 계속 사용할 수 있으면 다시 선택할 필요가 없습니다. 공개 ZIP에 든 앱으로 덮어쓰면 서명이 바뀝니다.

Sill은 다운로드한 업데이트 파일의 SHA-256을 GitHub에서 제공하는 값과 대조합니다. 서명하거나 업데이트할 때 앱만 교체하므로 설정, 페어링 기록, Tailscale 데이터는 유지됩니다. 설치 실패 시 복구할 수 있도록 이전 버전을 잠시 보관하며 백업 ZIP은 남기지 않습니다.

이 포크의 **Nightly**에는 Sill Camera 시스템 확장이 포함되지 않으며 개인 인증서로 다시 서명해도 복원할 수 없습니다. 가상 게임 컨트롤러에는 Apple의 [Virtual HID](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.developer.hid.virtual.device) 권한도 필요합니다. Stable 0.7.0에는 두 기능이 아직 없습니다.

## 처음 연결하기

1. Mac에서 **Sill 설정 → 원격 접근**으로 이동해 원격 접근을 켜세요. ‘Sill에서 Tailscale 사용(Use Tailscale in Sill)’을 켜고 ‘Sign in with Tailscale’을 누른 뒤 브라우저에서 인증을 마치세요. Mac의 주소와 수신 대기 포트가 표시될 때까지 기다리세요. 인터넷 접근을 켜거나 공유기에서 포트 포워딩을 설정할 필요는 없습니다.
2. iPhone이나 iPad의 연결 화면에서 **Tailscale**을 누르고 스위치를 켠 다음 Mac과 같은 Tailscale 네트워크에 로그인하세요. 관리자 승인이 필요하면 `sill-mac`과 `sill-ios`를 승인하고 iOS 노드에서 Mac의 원격 접근 포트로 연결할 수 있도록 허용하세요. 기본 포트는 TCP 7455입니다.
3. 평소처럼 Sill에서 페어링 코드를 스캔하세요. 직접 입력하려면 Mac에 표시된 Tailscale IP 주소나 전체 `*.ts.net` 도메인 이름을 입력하고 실제 포트 번호와 페어링 코드를 입력하세요. 기존에 페어링한 기기에 로컬 네트워크 주소만 저장되어 있다면 같은 로컬 네트워크에서 다시 연결해 새 주소를 받을 수 있습니다.
4. iPhone이나 iPad에서 Sill에 ‘로컬 네트워크’ 접근 권한을 허용한 다음 페어링한 Mac을 누르세요. 같은 로컬 네트워크에서 원격 연결을 테스트하려면 Mac을 길게 누르고 ‘원격으로 연결’(Connect Remotely)을 선택하세요.

### Wi-Fi와 Tailscale 간 전환

iOS에서 내장 Tailscale을 켜고 저장된 Mac을 누르면 지난번에 Tailscale을 사용했더라도 로컬 네트워크로 먼저 연결을 시도합니다. Sill은 Bonjour로 Mac을 찾거나 현재 Wi-Fi와 같은 서브넷에 있는 LAN 주소를 사용합니다. 로컬 네트워크로 연결할 수 없으면 사용 가능한 Tailscale 주소를 시도합니다.

- **연결 전**에 Mac 목록에 표시되는 ‘Wi-Fi first’와 ‘Tailscale first’는 먼저 시도할 경로를 알려 줍니다. ‘Node online’은 Tailscale을 사용할 수 있다는 뜻입니다.
- **스트리밍 중**에는 창 선택 막대의 톱니바퀴 버튼에 Wi-Fi나 Tailscale 등 현재 사용 중인 경로가 표시됩니다. 세션 설정의 연결 정보에서도 확인할 수 있습니다.
- **Wi-Fi에서 벗어나** 로컬 네트워크 연결이 끊기면 Tailscale을 사용할 수 있는 경우 자동으로 Tailscale을 통해 재연결을 시도합니다. 영상과 소리가 잠시 끊길 수 있습니다.
- **Wi-Fi에 다시 연결하면** Sill은 신뢰할 수 있는 Bonjour 정보나 Mac이 서명한 주소 목록에 있는 동일 서브넷의 IPv4 주소로 연결을 시도합니다. 같은 Mac인지 확인되면 스트리밍이 자동으로 Wi-Fi로 전환됩니다. 확인에 실패하면 Tailscale을 계속 사용합니다. 파일 전송 중에는 전송이 끝날 때까지 전환이 미뤄질 수 있습니다.

**원격으로 연결**(Connect Remotely)을 선택하면 해당 Mac의 저장된 Tailscale 주소로 먼저 연결을 시도합니다. 원격 연결을 테스트할 수 있도록 현재 Wi-Fi에 연결되어 있는 동안에는 원격 연결을 유지합니다. Wi-Fi에서 벗어났다가 다시 연결하면 자동으로 로컬 네트워크로 전환할 수 있습니다.

두 기기의 Sill 앱은 각각 하나의 Tailscale 노드로 동작합니다. Sill을 종료한 기기의 노드는 더 이상 연결에 사용할 수 없습니다. Tailscale을 꺼도 로그인 상태는 유지됩니다. 기기에서 로컬 인증 정보를 삭제한 뒤 [Tailscale 관리 콘솔](https://login.tailscale.com/admin/machines)에서 해당 노드를 삭제해 접근 권한을 철회할 수 있습니다.

### Mac의 DERP 릴레이 프록시

Mac에서 내장 Tailscale을 켜면 기본적으로 로컬 Clash(`127.0.0.1:7897`)를 통해 DERP 릴레이 서버에 연결합니다. **Sill 설정 → 원격 접근 → Tailscale**에서 프록시를 끄거나 호스트와 포트를 변경할 수 있습니다. 평문 HTTP CONNECT를 지원하는 HTTP 포트나 혼합 포트를 사용하세요. 호스트에는 URL 스킴 없이 호스트 이름이나 IP 주소만 입력하세요. 프록시 인증은 지원하지 않습니다. ‘Apply’를 누르면 Mac 노드가 다시 연결되므로 스트리밍이 중단될 수 있습니다.

이 프록시는 DERP 연결에만 사용됩니다. 기기 간 UDP 직접 연결, 시스템 프록시 설정, iOS 앱에는 영향을 주지 않습니다. 프록시 연결에 실패하면 Sill은 릴레이 서버에 직접 연결하고 다음 DERP 연결에서 프록시를 다시 시도합니다. 상태 표시에는 가장 최근의 DERP 연결 정보가 나타납니다. 현재 스트리밍은 다른 경로를 사용할 수 있습니다.

## 공식 릴리스 동기화

[GitHub Actions](https://github.com/Silverhza/sill/actions/workflows/sill-tailscale.yml)가 15분마다 원본 프로젝트의 정식 릴리스와 수시로 갱신되는 Nightly를 확인합니다. 각 채널은 해당 릴리스에 사용된 정확한 커밋을 기준으로 독립적으로 동기화하고 테스트, 빌드, 배포를 진행합니다. GitHub의 작업 일정과 Mac 빌드 대기열에 따라 실제 실행 시각은 달라질 수 있습니다. 수동으로 실행하려면 `main` 브랜치에서 `stable`, `nightly`, `both` 중 하나를 선택하세요.

[빌드 및 코드 분리 방식](BUILD.ko.md) · [공식 프로젝트 소개](https://github.com/Silverhza/sill/blob/main/README.md) · [Apache 2.0 라이선스](https://github.com/Silverhza/sill/blob/main/LICENSE)
