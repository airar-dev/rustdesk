# AIRAR Remote — RustDesk Custom Client 개발 로드맵 / Codex 작업지시서 v3

> Base Repository: https://github.com/rustdesk/rustdesk  
> Product: AIRAR Remote  
> Architecture: Shared RustDesk Core + Role/Platform Based UI Policy  
> Development Order:
>
> 1. **macOS Admin**
> 2. **Windows Admin**
> 3. **Windows Agent**

---

# 0. 최종 목표

공식 RustDesk 클라이언트를 기반으로 AIRAR 전용 원격지원 클라이언트를 제작한다.

전체 제품은 하나의 fork와 하나의 공통 Core를 사용하되,
플랫폼과 역할에 따라 UI와 기능을 분리한다.

```text
rustdesk upstream
       │
       ▼
AIRAR Remote Fork
       │
       ├── Shared Rust Core
       │     ├── AIRAR ID Server 고정
       │     ├── AIRAR Relay Server 고정
       │     ├── AIRAR Public Key 고정
       │     ├── 공식 RustDesk 서버 fallback 금지
       │     └── Managed Config Policy
       │
       ├── Admin Role
       │     ├── Remote Device ID 입력
       │     ├── Connect
       │     └── 관리자 원격 제어 기능
       │
       └── Agent Role
             ├── 자기 Device ID 표시
             ├── 원격 연결 수신
             └── 현장 사용자 설정 최소화
```

# 1. 개발 순서

## Phase 1 — macOS Admin

첫 번째 개발 목표.

관리자가 MacBook에서 현장 Windows PC에 접속할 수 있는 AIRAR 전용 관리자 클라이언트를 만든다.

```text
AIRAR Remote Admin for macOS
```

핵심 기능:

```text
상대 Device ID 입력
Connect 버튼
원격 화면 보기
키보드/마우스 제어
P2P 연결
P2P 실패 시 AIRAR Relay
AIRAR 서버 상태 표시
```

## Phase 2 — Windows Admin

Phase 1에서 검증된 동일 Core/Policy를 Windows 데스크톱 관리자 클라이언트로 빌드한다.

```text
AIRAR Remote Admin for Windows
```

macOS Admin과 기능적으로 동일하게 유지한다.

## Phase 3 — Windows Agent

현장 PC에 설치할 수신 전용 AIRAR Agent 클라이언트를 제작한다.

```text
AIRAR Remote Agent for Windows
```

현장 사용자는 원격 대상 ID를 입력할 필요가 없다.

```text
자신의 Device ID
AIRAR Server 상태
Remote Support Ready
```

만 표시한다.

# 2. 제품 역할 구분

빌드 역할은 하나의 flag로 관리한다.

```text
AIRAR_ROLE=admin
AIRAR_ROLE=agent
```

Flutter:

```dart
enum AirarRole {
  admin,
  agent,
}
```

Rust:

```rust
pub enum AirarRole {
    Admin,
    Agent,
}
```

가능하면 compile-time environment variable 또는 build flag를 사용한다.

# 3. Platform 구분

```text
AIRAR_PLATFORM=macos
AIRAR_PLATFORM=windows
```

또는 Rust/Flutter의 기본 platform detection을 사용한다.

역할과 플랫폼은 별개이다.

예:

```text
macOS + Admin
Windows + Admin
Windows + Agent
```

# 4. 공통 AIRAR Managed Core

Phase 1부터 모든 제품에 동일하게 적용한다.

## 고정 값

```text
AIRAR_ID_SERVER
AIRAR_RELAY_SERVER
AIRAR_PUBLIC_KEY
```

예:

```text
AIRAR_ID_SERVER=remote.airar.co.kr
AIRAR_RELAY_SERVER=remote.airar.co.kr
AIRAR_PUBLIC_KEY=<id_ed25519.pub>
```

중요:

```text
id_ed25519.pub
```

만 클라이언트에 포함한다.

절대로:

```text
id_ed25519
```

Private Key를 클라이언트에 포함하지 않는다.

# 5. Server Lock

AIRAR Managed Client에서는 사용자가 서버를 변경할 수 없어야 한다.

고정 대상:

```text
ID Server
Relay Server
Public Key
API Server (사용 시)
```

Core Layer에서 강제한다.

단순 UI 숨김으로 끝내지 않는다.

# 6. Fail Closed

AIRAR 서버 연결에 실패하면:

```text
Disconnected
```

상태로 남는다.

절대:

```text
AIRAR Server 실패
→ RustDesk Public Server
```

로 fallback 하지 않는다.

# 7. Config Tampering 방어

다음과 같은 기존 설정이 있어도 AIRAR 값이 최종 적용되어야 한다.

```toml
rendezvous_server = "evil.example.com"

[options]
custom-rendezvous-server = "evil.example.com"
relay-server = "evil.example.com"
key = "WRONG_KEY"
```

실행 결과:

```text
AIRAR_ID_SERVER
AIRAR_RELAY_SERVER
AIRAR_PUBLIC_KEY
```

사용.

# 8. Server ConfigureUpdate 방어

RustDesk server protocol에서 rendezvous endpoint 변경 기능이 존재하는지 현재 upstream에서 검색한다.

예상 검색어:

```text
ConfigureUpdate
rendezvous-server
rendezvous_servers
```

AIRAR Managed Client에서는 AIRAR endpoint를 다른 서버로 바꾸는 update를 무시한다.

# 9. RustDesk Device ID 정책

RustDesk의 기본 Device ID 생성 로직은 변경하지 않는다.

```text
Device ID
→ upstream 자동 생성
→ ID collision 처리 upstream 유지
→ protocol 변경 없음
```

사용자가 직접 ID를 지정하도록 만들지 않는다.

Admin도 자신의 ID를 자동 생성한다.

Agent 역시 자신의 ID를 자동 생성한다.

# 10. 사용자 Device ID 수정 방지

Device ID 변경/재생성/직접 입력 UI가 존재한다면 AIRAR Agent에서는 제거한다.

Admin에서는 상대 Device ID를 입력하는 UI와
자기 Device ID를 변경하는 기능을 혼동하지 않는다.

```text
Admin

My Device ID
938274615     ← 읽기 전용

Remote Device ID
[ 381928472 ] ← 접속 대상 입력
```

# 11. 공식 RustDesk 서비스 제거

모든 AIRAR Role에서 사용자에게 다음 기능을 노출하지 않는다.

```text
RustDesk Login
Sign In
Sign Up
RustDesk Account
RustDesk Cloud
Web Console
RustDesk official server selector
```

# 12. 공식 사이트 / 링크 제거

사용자 UI에서 제거:

```text
rustdesk.com
RustDesk Website
RustDesk Docs
GitHub link
Discord
Blog
Pricing
Purchase
Upgrade
Subscription
Official Download
```

단 오픈소스 license/attribution 영역은 유지한다.

# 13. 공식 Update 제거

사용자 UI에서:

```text
Check for Updates
Update Available
Download Update
GitHub Releases
RustDesk Download
```

제거.

향후 AIRAR 자체 updater를 별도 구현한다.

# 14. Network Settings 제거

Admin / Agent 모두 다음 설정을 사용자가 바꾸지 못한다.

```text
ID Server
Relay Server
Key
API Server
Proxy
Server Config Import
Server Config Export
```

Admin도 서버 설정 메뉴는 필요 없다.

관리자는 AIRAR 인프라만 사용한다.

# 15. 공통 Branding

사용자 노출 Product Name:

```text
AIRAR Remote
```

Admin:

```text
AIRAR Remote Admin
```

Agent:

```text
AIRAR Remote Agent
```

브랜딩 Asset:

```text
flutter/assets/airar/
    logo.png
    logo_white.png
    icon.png
```

macOS:

```text
AppIcon.appiconset
.icns / asset catalog
```

Windows:

```text
.ico
resource.rc
```

# 16. 라이선스 정책

AIRAR 브랜딩으로 변경해도 upstream 라이선스 의무는 제거하지 않는다.

남겨야 하는 항목:

```text
Open Source Licenses
Third Party Notices
AGPL notice
required source notice
```

사용자 UI에서 공식 RustDesk 서비스를 제거하는 것과
법적 attribution 제거는 전혀 다른 문제이다.

# PHASE 1 — macOS ADMIN

## 17. Phase 1 목표

macOS에서 실행 가능한 AIRAR Remote Admin을 우선 완성한다.

최우선 테스트 환경:

```text
Apple Silicon Mac
arm64
```

1차 목표 artifact:

```text
AIRAR Remote Admin.app
```

2차 packaging:

```text
AIRAR-Remote-Admin-macOS.dmg
```

## 18. macOS Admin 화면

```text
AIRAR Remote Admin
────────────────────────────

My Device ID
938 274 615

Remote Device ID
[ 381 928 472              ]

[ Connect ]

● AIRAR Server Connected

Version 1.0.0
```

## 19. macOS Admin에서 유지할 기능

```text
Remote Device ID 입력
Connect
Recent Connections (선택)
Remote Screen
Keyboard / Mouse
Clipboard
Full Screen
Display 선택
Quality 설정
Remote Restart (필요 시)
File Transfer (정책 결정 후)
```

## 20. macOS Admin에서 제거할 기능

```text
RustDesk Login
Account
Cloud
Web Console

ID Server 설정
Relay Server 설정
Key
API Server
Proxy

Official Update
rustdesk.com
GitHub
Discord
Docs
Pricing
Purchase
```

## 21. macOS 권한

현재 RustDesk upstream의 permission handling을 최대한 재사용한다.

검토:

```text
Screen Recording
Accessibility
Input Monitoring
Microphone
Camera
```

관리자용 클라이언트가 단순히 다른 PC에 접속하는 것만 수행하면 일부 수신 권한은 필수 아닐 수 있다.
하지만 Admin도 원격 접속을 받을 수 있게 유지할 경우 upstream 권한 처리를 그대로 유지한다.

## 22. macOS UI Permission 안내

예:

```text
AIRAR Remote requires Screen Recording permission.
```

RustDesk 공식사이트로 연결되는 도움말 링크는 제거한다.

macOS System Settings의 관련 permission page를 여는 기능은 유지 가능하다.

## 23. macOS Menu Bar

Help에서 RustDesk Website/Docs 링크 제거.

About:

```text
About AIRAR Remote
Open Source Licenses
```

만 유지.

## 24. macOS Dock / Bundle

권장:

```text
CFBundleDisplayName = AIRAR Remote Admin
CFBundleName = AIRAR Remote Admin
Bundle ID = com.airar.remote.admin
```

## 25. macOS App Icon

AIRAR icon 적용.

현재 Flutter macOS Runner asset catalog의 실제 경로를 확인하여 적용한다.

## 26. macOS Build

현재 upstream GitHub Actions macOS build와 `build.py`를 우선 분석한다.

단순히 `flutter build macos`만 실행하고 끝내지 않는다.

Rust native core / dependencies가 함께 빌드되도록 upstream build flow를 따른다.

## 27. macOS Build Output

```text
AIRAR Remote Admin.app
```

로컬 실행 성공.

이후:

```text
codesign
notarization
DMG
```

는 단계적으로 적용.

## 28. macOS Phase 1 테스트

현장 Windows PC에는 1차에서는 기존 공식 RustDesk Client를 사용해도 된다.

조건:

```text
Windows RustDesk
ID Server = AIRAR hbbs
Relay Server = AIRAR hbbr
Key = AIRAR pub key
```

Mac AIRAR Remote Admin:

```text
Remote Device ID 입력
→ Windows 접속 성공
```

## 29. P2P 테스트

```text
Mac Admin
    │
    ├── P2P 성공
    │      ↓
    │   직접 연결
    │
    └── P2P 실패
           ↓
       AIRAR hbbr
```

두 경우 모두 테스트.

## 30. Phase 1 Definition of Done

- [ ] macOS arm64 build 성공
- [ ] AIRAR Branding
- [ ] Remote Device ID 입력
- [ ] Windows 현장 PC 접속 성공
- [ ] P2P 성공
- [ ] Relay 성공
- [ ] AIRAR ID Server 고정
- [ ] AIRAR Relay Server 고정
- [ ] AIRAR Public Key 고정
- [ ] 서버 설정 UI 없음
- [ ] RustDesk Login 없음
- [ ] RustDesk Cloud 없음
- [ ] rustdesk.com 링크 없음
- [ ] 공식 update UI 없음
- [ ] Device ID 자동 생성 유지
- [ ] Open Source Licenses 유지

# PHASE 2 — WINDOWS ADMIN

## 31. Phase 2 목표

Phase 1에서 완성된 Admin Role을 Windows로 포팅한다.

새로운 기능을 만드는 단계가 아니라 같은 Admin Policy가 Windows에서도 동일하게 동작하는지 검증하는 단계이다.

결과:

```text
AIRAR Remote Admin for Windows
```

## 32. Windows Admin 화면

macOS와 동일:

```text
AIRAR Remote Admin

My Device ID
938 274 615

Remote Device ID
[ 381 928 472 ]

[ Connect ]

● AIRAR Server Connected
```

## 33. Windows Admin 유지 기능

```text
Remote ID input
Connect
Remote control
Clipboard
Display control
Quality
Recent Connections (선택)
```

## 34. Windows Admin 제거 기능

```text
RustDesk Login
Cloud
Web Console
Official Site
Official Update

Server settings
Relay settings
Key settings
Proxy
Config import/export
```

## 35. Windows Branding

적용:

```text
AIRAR Remote Admin
AIRAR icon
AIRAR tray icon
AIRAR window title
```

Windows metadata:

```text
Product Name
File Description
Company
Icon
Shortcut Name
Start Menu
Uninstall Display Name
```

## 36. Windows Admin Packaging

목표:

```text
AIRAR-Remote-Admin-Setup-x64.exe
```

선택:

```text
AIRAR-Remote-Admin-Portable-x64.exe
```

## 37. Windows Admin Code Signing

현장/관리자 배포 전에 권장.

초기 기능 검증은 unsigned build도 가능.

## 38. Phase 2 테스트

```text
Windows Admin
→ Windows Agent / existing RustDesk

Windows Admin
→ Mac Admin
```

가능한 조합을 확인.

## 39. Phase 2 Definition of Done

- [ ] Windows x64 Admin build
- [ ] macOS와 동일한 AIRAR Core
- [ ] Remote Device ID input
- [ ] Connect
- [ ] P2P
- [ ] Relay
- [ ] Server Lock
- [ ] Public Key Lock
- [ ] 공식 서비스 제거
- [ ] Installer
- [ ] Portable (선택)

# PHASE 3 — WINDOWS AGENT

## 40. Phase 3 목표

현장 PC에 설치되는 수신 중심 client.

결과:

```text
AIRAR Remote Agent
```

## 41. Agent UX

```text
AIRAR Remote Agent
────────────────────────

Device ID
938 274 615

● AIRAR Server Connected
● Remote Support Ready

Version 1.0.0
```

## 42. Agent에서 제거할 핵심 기능

```text
Remote Device ID input
Connect button
Recent remote targets
Address Book
Favorites
Outgoing remote connection UI
```

Agent는 수신 중심.

## 43. Agent에서 유지

```text
My Device ID
Server status
Remote Support status
Version
Diagnostics
```

필요 시:

```text
Copy Device ID
```

정도만 허용.

## 44. Agent Device ID

자동 생성 유지.

```text
RustDesk Device ID
→ 자동
→ 읽기 전용
```

현장 사용자가 수정 불가.

## 45. Agent Server Config

완전 잠금.

```text
AIRAR ID Server
AIRAR Relay
AIRAR Public Key
```

Core Layer 강제.

## 46. Agent 자동 시작

기존 RustDesk Windows Service mechanism을 최대한 재사용한다.

목표:

```text
Windows Boot
    ↓
AIRAR Remote Agent Service
    ↓
AIRAR hbbs 등록
    ↓
Remote Support Ready
```

## 47. Agent Window Close

추천:

```text
X 클릭
→ Tray minimize
```

Service는 유지.

## 48. Agent Tray

최소화.

추천:

```text
AIRAR Remote 열기
상태 확인
```

정책상 필요하지 않으면 Exit 제거.

## 49. Agent Unattended Access

모든 장비에 동일 password hardcode 금지.

추천 향후 구조:

```text
AIRAR SaaS
       ↓
device-specific credential
       ↓
AIRAR Agent
```

Phase 3 초기에는 upstream permanent password 또는 approval policy를 안전하게 사용하고 별도 정책으로 분리한다.

## 50. Agent Permission 정책

권장 초기값:

```text
Screen             ON
Keyboard / Mouse   ON
Clipboard          ON
Remote Restart     ON
File Transfer      정책에 따라
TCP Tunneling      OFF
Audio              OFF
```

## 51. Agent Diagnostics

```text
AIRAR Remote Agent Diagnostics

Device ID
938274615

ID Server
Configured

Relay Server
Configured

Public Key
Configured

Server
Connected

Version
1.0.0
```

Public key 전체는 표시하지 않는다.

## 52. Agent Windows Installer

목표:

```text
AIRAR-Remote-Agent-Setup-x64.exe
```

설치 중:

```text
Windows Service install
Start at boot
```

가능하면 기본.

## 53. Agent 최초 설치 UX

```text
Installer
→ 설치
→ Service 시작
→ Device ID 생성
→ Connected
```

사용자가 서버 주소나 Key를 입력하는 단계가 없어야 한다.

## 54. Phase 3 Definition of Done

- [ ] Windows Agent build
- [ ] Device ID 자동 생성
- [ ] Device ID 읽기 전용
- [ ] Remote Device ID input 없음
- [ ] Connect button 없음
- [ ] AIRAR server 자동 연결
- [ ] Windows Service
- [ ] Reboot 후 자동 실행
- [ ] P2P incoming
- [ ] Relay incoming
- [ ] 설정 변경 불가
- [ ] Login/Cloud/공식사이트 없음
- [ ] 공식 Update 없음
- [ ] Installer

# 55. Role Policy 설계

권장 Flutter 구조:

```text
flutter/lib/airar/
    airar_policy.dart
    airar_role.dart
    airar_branding.dart
```

예:

```dart
enum AirarRole {
  admin,
  agent,
}

class AirarPolicy {
  final AirarRole role;

  const AirarPolicy(this.role);

  bool get showRemoteIdInput => role == AirarRole.admin;
  bool get showConnectButton => role == AirarRole.admin;
  bool get showRecentConnections => role == AirarRole.admin;

  bool get showServerSettings => false;
  bool get showNetworkSettings => false;
  bool get showAccount => false;
  bool get showCloud => false;
  bool get showOfficialUpdate => false;
  bool get showRustDeskLinks => false;

  bool get showMyDeviceId => true;
}
```

# 56. Rust Managed Policy

권장:

```text
libs/hbb_common/src/airar/
    mod.rs
    config.rs
    policy.rs
```

예:

```rust
pub enum AirarRole {
    Admin,
    Agent,
}

pub struct AirarPolicy;

impl AirarPolicy {
    pub fn managed() -> bool {
        true
    }

    pub fn id_server() -> &'static str {
        AIRAR_ID_SERVER
    }

    pub fn relay_server() -> &'static str {
        AIRAR_RELAY_SERVER
    }

    pub fn public_key() -> &'static str {
        AIRAR_PUBLIC_KEY
    }

    pub fn is_locked_network_option(name: &str) -> bool {
        matches!(
            name,
            "custom-rendezvous-server"
                | "rendezvous-servers"
                | "relay-server"
                | "key"
                | "api-server"
        )
    }
}
```

# 57. Build Profiles

권장 scripts:

```text
scripts/
    build_airar_macos_admin.sh
    build_airar_windows_admin.ps1
    build_airar_windows_agent.ps1
```

# 58. macOS Admin Build Environment

```bash
export AIRAR_ROLE=admin
export AIRAR_ID_SERVER=remote.airar.co.kr
export AIRAR_RELAY_SERVER=remote.airar.co.kr
export AIRAR_PUBLIC_KEY="..."
```

Release build에서 Key가 비어 있으면 실패.

# 59. Windows Admin Build Environment

```powershell
$env:AIRAR_ROLE="admin"
$env:AIRAR_ID_SERVER="remote.airar.co.kr"
$env:AIRAR_RELAY_SERVER="remote.airar.co.kr"
$env:AIRAR_PUBLIC_KEY="..."
```

# 60. Windows Agent Build Environment

```powershell
$env:AIRAR_ROLE="agent"
$env:AIRAR_ID_SERVER="remote.airar.co.kr"
$env:AIRAR_RELAY_SERVER="remote.airar.co.kr"
$env:AIRAR_PUBLIC_KEY="..."
```

# 61. Build Validation

모든 release build:

```text
AIRAR_ID_SERVER empty → FAIL
AIRAR_RELAY_SERVER empty → FAIL
AIRAR_PUBLIC_KEY empty → FAIL
Placeholder key → FAIL
```

# 62. Admin / Agent 공통 Network 테스트

각 build에서:

## Correct

```text
AIRAR Server
Connected
```

## Wrong config file

```text
evil.example.com
```

삽입 후 실행.

결과:

```text
AIRAR Server
```

사용.

## Offline

AIRAR hbbs stop.

결과:

```text
Disconnected
```

공식 RustDesk server fallback 없음.

# 63. Role Regression Test

Admin:

```text
Remote ID input = visible
Connect = visible
```

Agent:

```text
Remote ID input = hidden/not built
Connect = hidden/not built
```

공통:

```text
Server Settings = unavailable
Account = unavailable
Cloud = unavailable
Official Update = unavailable
```

# 64. 사용자 노출 문자열 검수

전역 검색:

```text
RustDesk
rustdesk.com
Sign In
Sign Up
Login
Account
Cloud
Web Console
GitHub
Discord
Documentation
Check for Updates
Pricing
Purchase
Upgrade
Subscription
```

분류:

```text
A. 사용자 노출 → 제거
B. 내부 identifier → 유지 가능
C. License/Attribution → 유지
```

# 65. 최종 Product Matrix

| Product | Platform | Role | Remote ID 입력 | 원격 연결 발신 | 원격 연결 수신 |
|---|---|---|---:|---:|---:|
| AIRAR Remote Admin | macOS | Admin | O | O | O/선택 |
| AIRAR Remote Admin | Windows | Admin | O | O | O/선택 |
| AIRAR Remote Agent | Windows | Agent | X | X | O |

# 66. 추천 실제 개발 순서

Codex는 반드시 아래 순서를 따른다.

```text
STEP 1
RustDesk repository 분석

STEP 2
Shared AIRAR Managed Core 구현

STEP 3
Core server lock test

STEP 4
Admin Role UI 구현

STEP 5
macOS Admin build

STEP 6
Mac → 기존 Windows RustDesk 실제 연결 테스트

STEP 7
macOS Admin 안정화

STEP 8
Windows Admin build

STEP 9
Windows Admin 안정화

STEP 10
Agent Role UI 구현

STEP 11
Windows Service / Startup 검증

STEP 12
Windows Agent build

STEP 13
Admin → Agent 실제 연결

STEP 14
P2P / Relay / reboot / offline QA
```

# 67. Codex가 먼저 검색할 항목

현재 checkout된 repository를 기준으로 검색.

```text
RENDEZVOUS_SERVERS
RS_PUB_KEY
RENDEZVOUS_PORT
RELAY_PORT

get_rendezvous_server
get_rendezvous_servers

custom-rendezvous-server
relay-server
api-server
key

set_option
set_options

ConfigureUpdate
rendezvous_mediator

DesktopHome
DesktopSetting
SettingsTab
ServerModel

remote id
connect
recent sessions

account
login
cloud

rustdesk.com
update
tray
about

macos
windows
service
installer
```

# 68. Codex 수정 전 보고 형식

```text
Repository Commit:
RustDesk Version:

FILE
PURPOSE
ROLE
PLATFORM
RISK
```

# 69. Upstream Merge 원칙

대규모 rewrite 금지.

최대한:

```text
AIRAR Policy module
AIRAR Role module
small hook
```

방식으로 구현.

# 70. 테스트용 초기 환경

Phase 1에서 현장 Windows 쪽은 아직 AIRAR Agent가 없어도 된다.

기존 공식 RustDesk Client를 사용한다.

단:

```text
ID Server = AIRAR self-hosted hbbs
Relay = AIRAR hbbr
Public Key = AIRAR public key
```

로 설정.

그 상태에서 macOS AIRAR Admin으로 접속 성공시키는 것이 1차 목표다.

# 71. Phase 1이 가장 중요한 이유

Phase 1 성공 시 다음이 한 번에 검증된다.

```text
AIRAR Custom Branding
AIRAR Server Lock
Public Key
hbbs
hbbr
P2P
Relay
Flutter UI
Rust Core
macOS Build
Admin Remote Connection
```

따라서 Windows Admin과 Agent는 이후 확장하기 쉬워진다.

# 72. Codex 최종 프롬프트

현재 checkout된 공식 `rustdesk/rustdesk` 저장소를 기반으로 AIRAR 전용 원격지원 클라이언트 **AIRAR Remote**를 구현한다.

개발 순서는 반드시 다음과 같다.

```text
1차 macOS Admin
2차 Windows Admin
3차 Windows Agent
```

공통 RustDesk Core를 최대한 공유하고 역할/플랫폼별 차이는 Policy와 Build Flag로 분리하라.

공통 서버 정책:

```text
AIRAR_ID_SERVER=remote.airar.co.kr
AIRAR_RELAY_SERVER=remote.airar.co.kr
AIRAR_PUBLIC_KEY=build environment variable
```

Public Key는 hbbs의 `id_ed25519.pub`이며 Private Key `id_ed25519`는 절대로 client source 또는 build artifact에 포함하지 않는다.

모든 Role에서:

- AIRAR ID Server를 고정한다.
- AIRAR Relay Server를 고정한다.
- AIRAR Public Key를 고정한다.
- 공식 RustDesk rendezvous server fallback을 차단한다.
- config file tampering으로 server/key를 바꾸지 못하게 한다.
- CLI import로 AIRAR network policy를 override하지 못하게 한다.
- server ConfigureUpdate가 AIRAR endpoint를 변경하지 못하게 한다.
- Network / Server / ID Server / Relay / Key / Proxy / Config Import / Export UI를 제거한다.
- RustDesk Login / Account / Cloud / Web Console을 제거한다.
- rustdesk.com / Docs / GitHub / Discord / Pricing / Purchase / Upgrade / Official Update UI를 제거한다.
- Open Source License / AGPL / required attribution은 유지한다.
- Device ID는 upstream RustDesk 자동 생성 방식을 그대로 유지한다.
- Device ID 생성 protocol과 collision 처리 로직을 수정하지 않는다.

Admin Role:

```text
Remote Device ID input = ENABLED
Connect Button = ENABLED
Outgoing Remote Connection = ENABLED
```

Agent Role:

```text
Remote Device ID input = DISABLED
Connect Button = DISABLED
Outgoing Remote UI = REMOVED
Incoming Remote Connection = ENABLED
My Device ID = READ ONLY
```

### Phase 1

`AIRAR_ROLE=admin`, macOS Apple Silicon arm64 빌드부터 완성한다.

목표 UI:

```text
AIRAR Remote Admin

My Device ID
938 274 615

Remote Device ID
[ 381 928 472 ]

[ Connect ]

● AIRAR Server Connected
```

macOS app icon, bundle name, menu, About, permissions UI를 AIRAR Branding으로 변경한다.

Phase 1에서 기존 Windows RustDesk Client를 AIRAR hbbs/hbbr에 연결해 둔 상태로 실제 접속 테스트를 수행한다.

반드시:

```text
Mac Admin → Windows
P2P
Relay
```

를 검증한다.

Phase 1 성공 후 Phase 2로 진행한다.

### Phase 2

동일 Admin Role을 Windows x64로 빌드한다.

목표:

```text
AIRAR-Remote-Admin-Setup-x64.exe
```

기능은 macOS Admin과 동일해야 한다.

### Phase 3

`AIRAR_ROLE=agent` Windows x64 build를 만든다.

Agent UI:

```text
AIRAR Remote Agent

Device ID
938 274 615

● AIRAR Server Connected
● Remote Support Ready
```

상대 Device ID 입력과 Connect 기능은 Agent UI에서 제거한다.

기존 RustDesk Windows Service / auto-start 기능을 최대한 재사용해서 Windows reboot 후 자동으로 AIRAR Server에 연결되고 원격 접속을 받을 수 있게 한다.

목표 artifact:

```text
AIRAR-Remote-Agent-Setup-x64.exe
```

작업 전에 현재 repository commit과 코드 구조를 직접 분석한다.
예전 RustDesk 블로그나 과거 파일 경로를 가정하지 않는다.

먼저 다음을 검색하고 실제 수정파일을 보고한다.

```text
RENDEZVOUS_SERVERS
RS_PUB_KEY
get_rendezvous_server
get_rendezvous_servers
custom-rendezvous-server
relay-server
key
set_option
ConfigureUpdate
DesktopHome
DesktopSetting
ServerModel
account
login
cloud
rustdesk.com
update
tray
macos
windows
service
```

그 후 다음 순서로 구현한다.

```text
A. Repository Analysis
B. Shared AIRAR Managed Core
C. Server Lock Tests
D. Admin Role
E. macOS Admin
F. macOS → Windows real connection test
G. Windows Admin
H. Agent Role
I. Windows Agent
J. Windows Service / Reboot test
K. P2P / Relay / Offline QA
```

코드는 pseudocode나 placeholder로 끝내지 말고 현재 repository에서 실제 compile 가능한 코드로 구현한다.

AIRAR 관련 변경은 가능한 별도 module/policy에 집중하여 upstream merge가 쉽도록 한다.

작업 완료 후 다음을 보고한다.

```text
1. Repository commit/version
2. 변경 파일 전체
3. Shared AIRAR Managed Core 구조
4. Role Policy 구조
5. Server Lock 구현
6. Public Key Lock 구현
7. Config Tampering 방어
8. 제거한 공식 RustDesk 기능
9. macOS Admin build command
10. Windows Admin build command
11. Windows Agent build command
12. artifact 위치
13. 테스트 결과
14. P2P 결과
15. Relay 결과
16. 알려진 문제
17. upstream merge 주의사항
```

# 73. AIRAR에서 준비할 항목

```text
AIRAR_ID_SERVER
AIRAR_RELAY_SERVER
AIRAR_PUBLIC_KEY
AIRAR Logo PNG
AIRAR macOS App Icon 원본
AIRAR Windows App Icon 원본
```

초기에는 Logo/Icon이 없어도 placeholder AIRAR asset으로 기능 개발 후 교체 가능하다.

# 74. 최종 개발 결과

```text
Phase 1
AIRAR Remote Admin.app
        ↓
Mac 관리자
        ↓
Windows 현장 PC 원격 제어

Phase 2
AIRAR Remote Admin.exe
        ↓
Windows 관리자
        ↓
Windows 현장 PC 원격 제어

Phase 3
AIRAR Remote Agent.exe
        ↓
현장 Windows PC
        ↓
자동 등록 / 원격 수신
```

전체 AIRAR 원격관리 구조:

```text
             AIRAR hbbs / hbbr
                    │
          ┌─────────┴─────────┐
          │                   │
 Mac Admin / Win Admin    Windows Agent
      AIRAR Remote         AIRAR Remote
          │                   │
          └─────────┬─────────┘
                    │
             Remote Support
```

```
AIRAR Remote Desktop
│
├─ 내 ID 표시
├─ 상대 ID 입력
├─ Connect
├─ 무인접속 비밀번호
│
├─ AIRAR ID Server 고정
├─ AIRAR Relay Server 고정
├─ Public Key 내장
│
├─ 공식 RustDesk 서버 관련 UI 제거
├─ 서버 주소 변경 불가
├─ Key 변경 불가
├─ 불필요한 설정 메뉴 제거
└─ AIRAR 로고/브랜딩
```
