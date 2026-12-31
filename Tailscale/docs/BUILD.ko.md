# Sill의 Tailscale 통합 및 릴리스 절차

[简体中文](https://github.com/Silverhza/sill/blob/main/Tailscale/README.md) · [English](https://github.com/Silverhza/sill/blob/main/Tailscale/docs/BUILD.en.md) · [繁體中文](https://github.com/Silverhza/sill/blob/main/Tailscale/docs/BUILD.zh-Hant.md) · [日本語](https://github.com/Silverhza/sill/blob/main/Tailscale/docs/BUILD.ja.md) · **한국어**

[다운로드, LiveContainer 구독 소스, 설치 및 페어링](README.ko.md) · [GitHub Actions 실행](https://github.com/Silverhza/sill/actions/workflows/sill-tailscale.yml)

## 동기화 방식

[main](https://github.com/Silverhza/sill/tree/main)은 공식 Nightly를, [ios-stable](https://github.com/Silverhza/sill/tree/ios-stable)은 정식 버전을 따릅니다. 정식 버전 브랜치는 초기 이름을 유지하고 있으며 지금은 Mac 버전도 포함합니다. 두 브랜치 모두 `Tailscale/upstream`에 원본 프로젝트의 태그와 커밋을 기록합니다. 통합 코드의 기준은 `main:Tailscale/`입니다. 코드를 변경한 후 `both`를 선택해 워크플로를 수동으로 실행하면 두 채널을 모두 다시 빌드할 수 있습니다.

- 매시 7분, 22분, 37분, 52분에 새 릴리스를 확인합니다. 실제 실행 시각은 GitHub의 작업 일정에 따라 달라집니다. 이미 공개된 릴리스만 처리합니다. 정식 버전은 `vX.Y.Z` 형식의 태그로 식별하며, 처리할 버전이 여러 개 쌓이면 실행할 때마다 버전 순서대로 하나씩 처리합니다. Nightly는 [공식 릴리스 노트](https://github.com/Saffsanity/sill/releases/tag/nightly)에서 커밋 ID를 읽고 빌드할 때 실제 태그와 다시 대조합니다. 두 번의 확인 사이에 Nightly 태그가 갱신되어 이전 빌드가 덮어써지면 해당 빌드를 나중에 배포할 수 없습니다.
- `release.py`는 버전을 선택하고 설치 패키지, 체크섬 파일, 구독 소스를 확인합니다. 필요한 파일이 모두 있고 원본 버전이 바뀌지 않았으면 빌드를 건너뜁니다. 수동으로 실행하면 선택한 각 채널의 최신 버전을 가져와 패키지를 다시 만듭니다. 저장소가 오랫동안 비활성 상태여서 GitHub가 예약 실행을 중단한 경우 Actions에서 다시 활성화할 수 있습니다.
- `merge.sh`는 임시 작업 디렉터리에 코드를 체크아웃한 뒤 통합 코드 디렉터리, 저장소 첫 화면에 표시되는 `.github/README.md`, 대상 브랜치의 워크플로 파일을 유지합니다. 나머지 버전 관리 대상 파일은 원본과 하나씩 대조합니다. 원본에서 가져온 부분을 직접 수정했거나 태그가 가리키는 커밋이 바뀌었거나 통합 코드를 삽입할 인터페이스가 달라진 경우 검증 단계에서 빌드를 중단합니다.
- 격리된 읽기 전용 빌드 작업을 통과하면 배포 작업이 동일한 Git 트리를 다시 구성하고 대조합니다. 원본 프로젝트의 커밋을 부모로 포함하는 동기화 커밋을 추가한 뒤 해당 브랜치에 일반적인 방식으로 푸시합니다. 배포 작업에서는 빌드된 바이너리를 실행하지 않습니다. GitHub Actions 기본 토큰만 있으면 되며 Tailscale 키나 Apple 인증서는 필요하지 않습니다.
- `publish.py`는 두 앱의 번들 식별자, 버전, 빌드 번호, 채널, 커밋, 체크섬을 확인하고 배포 후 GitHub에 올라간 파일의 해시를 검증합니다. 정식 버전은 릴리스별로 `ios-vX.Y.Z` 태그를 유지합니다. Nightly는 `ios-nightly` 사전 릴리스만 갱신합니다. 두 설치 패키지와 SHA-256 체크섬 파일은 Actions 아티팩트로도 90일간 보관합니다.
- iOS 빌드 번호는 지정한 업스트림 커밋까지의 전체 커밋 수에 `Tailscale/ios-build-offset`의 값(현재 2)을 더해 계산합니다. 같은 업스트림 커밋을 기반으로 iOS 수정 버전을 배포할 때는 이 값을 올립니다. 로컬에서 수동으로 배포할 때는 Mac 빌드에 사용되는 모든 파일과 설정이 그대로인 경우에만 이전 Mac 패키지를 재사용할 수 있습니다.
- `feed.py`는 실제 IPA에서 버전과 개인정보 접근 권한에 대한 설명을 읽어 LiveContainer가 사용하는 `buildNumber`와 AltStore가 사용하는 `buildVersion`을 기록합니다. 각 릴리스에는 JSON 파일이 첨부됩니다. 설치 패키지 검증을 통과하면 별도의 [feeds 브랜치](https://github.com/Silverhza/sill/tree/feeds)에서 해당 채널의 구독 파일과 Mac 릴리스 정보를 함께 갱신합니다. Stable과 Nightly는 별도 IPA 구독 소스를 사용합니다. 일부 클라이언트에서는 소스를 직접 새로 고친 후 업데이트를 설치해야 합니다.

## 코드 분리

원본 프로젝트의 `Sources/`, `iOSClient/`, `Package.swift`, 패키징 스크립트와 루트 디렉터리의 README는 그대로 유지합니다. 원본 프로젝트에서 직접 빌드하면 원본 버전이 생성됩니다. 아래 스크립트는 `.build/`에 만든 복사본에만 변경 사항을 적용합니다.

| 디렉터리 또는 스크립트 | 역할 |
| --- | --- |
| `Bridge/` | [tsnet](https://tailscale.com/docs/features/tsnet)을 Go 정적 라이브러리로 두 앱에 링크합니다. 시스템 VPN은 생성하지 않습니다. iOS는 발신 연결만 처리하고 macOS 전용 파일에서 수신 연결을 처리합니다. 양쪽 모두 Sill의 기존 TLS, 인증서 고정 및 페어링 방식을 유지합니다. |
| `prepare.py`, `SillTailscale.swift` | iOS 연결 화면, 로그인 상태, 원격 연결 처리를 담당합니다. 사용자가 기능을 켜면 원격 연결 후보 중 `100.64.0.0/10`, `fd7a:115c:a1e0::/48`, `*.ts.net`에 해당하는 주소는 승인된 노드 목록에서만 조회합니다. 일회용 루프백 포트로 연결을 전달하며 실패하면 다른 후보 주소로 다시 시도할 수 있습니다. |
| `Tailscale/iOS/` | iOS의 주소 선택과 자동 재연결을 처리합니다. Sill의 페어링, 인증서 고정 및 재시도 제한은 그대로 유지합니다. |
| `Mac/`, `mac-project.py` | Mac 설정, 노드 수명 주기 및 SwiftPM 링크를 관리합니다. 원격 접근이 켜져 있고 Sill이 포트 바인딩에 성공한 경우에만 이 노드의 Tailscale IP에서 로컬 주소 `127.0.0.1`의 동일한 포트로 연결을 전달합니다. 원격 접근을 끄거나 포트를 변경하면 기존 허용 설정을 해제합니다. Sill의 페어링 정보와 서명된 주소 업데이트에 노드 주소가 포함됩니다. |
| `Tailscale/Updates/` | Mac의 업데이트 확인, 캐시 및 채널 전환 화면을 별도로 구현합니다. `Silverhza/sill`에서 선택한 채널의 태그, 릴리스 상태, 지정된 ZIP 경로가 일치하는 경우에만 업데이트를 표시합니다. GitHub API 호출 한도에 도달하면 같은 저장소의 `feeds` 브랜치에서 `mac-stable.json` 또는 `mac-nightly.json`을 읽고 동일한 규칙으로 검증합니다. 버전이 같은 새 빌드는 Git 트리 ID로 구분합니다. 공식 설치 프로그램에는 원작자의 서명이 필요합니다. 이 디렉터리에는 Mac에서 직접 서명해 설치할 수 있는 별도 도구도 포함됩니다. |

공개 Mac ZIP은 임시 서명(ad hoc)을 사용하며 Apple의 공증을 받지 않았습니다. 이전처럼 수동으로 설치할 수 있습니다. 직접 서명하려면 Sill을 `/Applications/Sill.app`에 설치하고 이 Mac에서 [Xcode로 Apple Development 인증서를 만드세요](https://developer.apple.com/documentation/xcode/sharing-your-teams-signing-certificates). 유효한 인증서와 해당 개인 키가 이미 있다면 이 단계를 건너뛰세요. 개인 키를 내보내거나 업로드할 필요가 없습니다.

**Sill 설정 → 일반 → 로컬 서명**에서 서명 상태, 인증서, 만료일을 확인할 수 있습니다. ‘인증서 발급 방법’를 클릭하면 안내가 열립니다. 업데이트가 없어도 **지금 서명하고 재시동**을 클릭하면 설치된 공개 버전에 서명할 수 있습니다. 채널 전환을 포함한 업데이트에는 **Update & Restart**를 사용하세요. 처음에 인증서를 확인하면 이후에는 인증서와 개인 키가 유효한 동안 자동으로 재사용됩니다. 공개 ZIP에 든 앱으로 덮어쓰면 서명이 바뀝니다.

Sill은 ZIP 파일의 SHA-256을 GitHub에서 제공하는 값과 대조한 후 이 Mac에서 앱에 서명합니다. 개인 키는 이 Mac에만 보관됩니다. 업데이트 시 앱만 교체하므로 설정, 페어링 기록, Tailscale 데이터는 유지됩니다. 설치 실패 시 복구할 수 있도록 이전 버전을 임시로 보관하며 백업 ZIP은 남기지 않습니다. 처음 서명을 바꿀 때나 이후에 macOS에서 권한을 다시 부여하거나 키체인 접근을 허용하라는 메시지가 표시될 수 있습니다.

이 포크의 **Nightly**에는 Sill Camera 시스템 확장이 포함되지 않으며 개인 인증서로 다시 서명해도 복원할 수 없습니다. 가상 게임 컨트롤러에는 Apple의 [Virtual HID](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.developer.hid.virtual.device) 권한도 필요합니다. Stable 0.7.0에는 두 기능이 아직 없습니다.

iOS에서 Sill에 로컬 네트워크 접근 권한을 허용하세요. 내장 Tailscale을 켜고 저장된 Mac에 일반적인 방식으로 연결하면 지난번에 연결한 Tailscale 주소보다 Bonjour로 찾은 Mac이나 현재 Wi-Fi와 같은 서브넷에 있는 LAN 주소를 우선합니다. Mac 목록의 ‘Wi-Fi first’와 ‘Tailscale first’는 연결 시도 순서를, ‘Node online’은 노드를 사용할 수 있음을 나타냅니다. 스트리밍이 시작되면 창 선택 막대의 톱니바퀴 버튼과 세션 설정의 연결 정보에 실제 경로가 표시됩니다.

LAN으로 연결할 수 없으면 Tailscale을 시도합니다. 스트리밍 중에 Wi-Fi가 끊기면 사용 가능한 Tailscale 주소로 자동 재연결을 시도합니다. 영상과 소리가 잠시 끊길 수 있습니다. Wi-Fi에 다시 연결되면 Sill은 Tailscale 스트리밍을 유지하면서 신뢰할 수 있는 Bonjour 정보나 Mac이 서명한 주소 목록에 있는 동일 서브넷의 IPv4 주소로 새 연결을 시도합니다. 같은 Mac임을 확인한 뒤에만 자동으로 LAN으로 전환합니다. 파일을 전송하는 동안에는 전환이 미뤄질 수 있습니다. ‘원격으로 연결’(Connect Remotely)을 선택하면 저장된 Tailscale 주소를 우선하며 현재 Wi-Fi에서는 원격 연결을 유지합니다. Wi-Fi에서 벗어났다가 다시 연결하면 자동 전환이 다시 활성화됩니다.

Mac 버전을 빌드할 때만 `MacProxy/prepare.py`가 버전을 고정한 Tailscale 모듈을 `.build/ts-mac/`에 풀고 버전 번호와 DERP 클라이언트 소스 파일의 SHA-256을 확인한 뒤 복사본을 수정합니다. Go는 `-modfile`을 통해 이 복사본을 사용합니다. Tailscale을 업그레이드할 때는 코드가 연결되는 지점과 해시를 다시 확인하세요. 프록시는 DERP 릴레이 연결에만 사용됩니다. HTTP CONNECT와 TLS를 포함한 전체 연결 설정 시간은 3초로 제한되며, 실패하면 릴레이 서버에 직접 연결합니다. 프록시 연결이 성립한 뒤 5초 안에 연결이 끊겨 다시 연결할 때도 한 번은 직접 연결을 시도합니다. 이후 새 연결에서는 프록시를 다시 시도합니다. 설정을 적용하면 노드가 다시 연결됩니다. 기기 간 UDP 직접 연결, 시스템 프록시 설정 및 iOS의 네트워크 동작은 그대로 유지됩니다.

로그인 상태는 응용 프로그램 지원 디렉터리에 저장하며 시스템 백업에서 제외합니다. Mac에서는 `~/Library/Application Support/SillTsnet-Mac/`을, iOS에서는 앱 전용 디렉터리를 사용합니다. Go 모듈을 업그레이드할 때는 `NetstackDialTCP`와 리스너 동작을 다시 확인하고 테스트를 다시 실행하세요.

## 로컬에서 빌드 재현하기

Apple Silicon Mac에 Xcode 27.1 또는 이와 호환되는 이후 버전, Python 3, Go 1.27.4 이상을 설치하세요. Git 기록 전체를 포함하도록 저장소를 복제한 뒤 원하는 채널의 브랜치로 전환하고 저장소 루트에서 아래 명령을 실행하세요.

```bash
Tailscale/Tests/run.sh
Tailscale/Mac/test.sh
Tailscale/Updates/test.sh
(cd Tailscale/Bridge && go test -race -tags=ts_omit_logtail ./...)
python3 -m unittest discover -s Tailscale/Tests -p 'test_*.py'
Tailscale/build.sh
Tailscale/mac-build.sh
```

IPA, Mac용 유니버설 ZIP 및 체크섬 파일은 `.build/tailscale/`에 생성됩니다. 테스트는 로컬 제어 서버와 실제 tsnet 노드를 사용하므로 개인 계정이 필요하지 않습니다. `xcrun simctl list devices available`로 iOS 시뮬레이터를 찾은 뒤 `Tailscale/Tests/Simulator/run.sh <UDID>`를 실행하면 로컬 인증, IPv4, IPv6, MagicDNS, TLS 1.3, 인증서 고정 및 재시작 동작을 테스트할 수 있습니다. 전체 스트리밍 과정을 테스트하려면 실제 기기 두 대와 각 기기에 필요한 권한이 있어야 합니다.
