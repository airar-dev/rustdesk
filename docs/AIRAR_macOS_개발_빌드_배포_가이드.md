# AIRAR macOS 개발 · 빌드 · 배포 가이드

이 문서는 AIRAR Remote의 macOS 버전을 수정한 뒤, 빠르게 테스트하고 정식 공증 PKG로 배포하는 반복 작업을 정리합니다. 대상은 Apple Silicon(arm64) Mac입니다.

## 한눈에 보는 작업 흐름

```text
코드 수정
→ Xcode Runner에서 Cmd-R로 빠른 기능 테스트
→ AIRAR Package에서 Cmd-B로 서비스 포함 설치 테스트
→ 버전/빌드 번호 올리기
→ 공증 배포 스크립트 실행
→ 다른 Mac에서 설치 및 원격 접속 테스트
→ Git 커밋·푸시
```

`AIRAR Package`로 만드는 로컬 테스트 PKG와 외부 고객용 공증 PKG는 다른 파일입니다. 외부 배포에는 반드시 이름에 `-distribution.pkg`가 붙은 파일만 사용합니다.

## 처음 한 번: 개발 환경 준비

프로젝트 최상위 폴더에서 작업합니다.

```bash
cd /Users/zvz/workspace/airar/airar_rustdesktop
```

Xcode는 반드시 다음 **워크스페이스**를 열어야 합니다. `Runner.xcodeproj`를 직접 열면 CocoaPods 의존성이 빠져 빌드 오류가 날 수 있습니다.

```bash
open flutter/macos/Runner.xcworkspace
```

새 Mac에서 처음 준비하거나 Flutter/Pods 의존성이 바뀌었으면, 팀 ID를 넣어 아래 명령을 먼저 실행합니다.

```bash
AIRAR_XCODE_NO_OPEN=1 ./scripts/setup_xcode_macos_dev.sh 3F89Q9UTBB
```

이 과정은 의존성을 준비하고, Git에 포함되지 않는 `flutter/macos/Runner/Configs/LocalSigning.xcconfig`를 만듭니다. 인증서와 개인 키는 파일이 아니라 해당 Mac의 로그인 키체인에 있어야 합니다.

자세한 Xcode 설정은 [AIRAR macOS development in Xcode](airar-xcode-macos-development.md)를 참고합니다.

## 매일 하는 개발·빠른 테스트

1. Xcode에서 `Runner.xcworkspace`를 연다.
2. 상단 Scheme을 **Runner**, 실행 대상을 **My Mac**으로 선택한다.
3. 코드를 수정한 뒤 다음 중 하나를 실행한다.

| 목적 | Xcode 단축키 | 결과 |
| --- | --- | --- |
| 컴파일만 확인 | `Cmd-B` | Debug 앱 빌드 |
| 실제 실행 및 디버깅 | `Cmd-R` | Debug 앱 빌드·서명·실행 |

평소 기능 확인에는 `Cmd-R`가 가장 편합니다. `/Applications`에 설치된 앱이 아니라 Xcode가 빌드한 Debug 앱이 실행됩니다.

### Cmd-B로 만든 앱 위치

빌드 산출물은 Xcode DerivedData 아래에 있습니다. 폴더의 해시 값은 Mac마다 다르므로 아래처럼 찾습니다.

```bash
find "$HOME/Library/Developer/Xcode/DerivedData" \
  -type d -path '*/Build/Products/Debug/AIRAR Remote.app' -prune -print
```

일반적인 경로 형식은 다음과 같습니다.

```text
~/Library/Developer/Xcode/DerivedData/Runner-<임의값>/Build/Products/Debug/AIRAR Remote.app
```

Xcode의 Project Navigator에서 **Products** 아래 `AIRAR Remote.app`을 우클릭한 후 **Show in Finder**를 선택하는 방법이 가장 확실합니다. Release 설정으로 빌드했다면 `Debug` 대신 `Release` 폴더에 생성됩니다.

## 서비스 포함 로컬 설치 테스트

앱 창을 닫은 뒤에도 접속받는 launchd 서비스까지 확인하려면 `AIRAR Package`를 사용합니다.

1. Xcode에서 Scheme을 **AIRAR Package**, 실행 대상을 **My Mac**으로 선택한다.
2. `Cmd-B`를 누른다.

이 Scheme은 Release 앱을 빌드하고, 앱 안의 `service` 실행 파일과 launchd 설정을 포함한 로컬 테스트 PKG를 생성합니다.

```text
artifacts/macos/AIRAR-Remote-<version>-arm64.pkg
```

현재 버전은 `1.4.9`이므로 예시는 다음과 같습니다.

```text
artifacts/macos/AIRAR-Remote-1.4.9-arm64.pkg
```

같은 작업을 터미널에서 하려면 다음 명령을 사용합니다.

```bash
./scripts/package_airar_macos.sh --build
```

### 로컬 PKG 설치 및 서비스 확인

관리자 권한으로 설치합니다.

```bash
sudo installer \
  -pkg "artifacts/macos/AIRAR-Remote-<version>-arm64.pkg" \
  -target /
```

설치 후 앱은 `/Applications/AIRAR Remote.app`에 있으며, 아래 명령으로 앱 창을 닫은 상태에서도 서비스가 등록되었는지 확인합니다.

```bash
sudo launchctl print system/com.airar.remote.admin_service

uid="$(id -u)"
launchctl print "gui/${uid}/com.airar.remote.admin_server"

pgrep -alf '/Applications/AIRAR Remote.app/Contents/MacOS/(service|AIRAR Remote)'
```

로컬 PKG 구조만 다시 검사하려면 다음을 실행합니다.

```bash
./scripts/test_airar_macos_package.sh \
  "artifacts/macos/AIRAR-Remote-<version>-arm64.pkg"
```

위 검사는 launchd 등록과 PKG 구성을 확인합니다. 실제 무인 원격 접속까지는 다른 기기에서 ID로 접속해 확인해야 합니다.

## 로컬 테스트 PKG와 배포 PKG의 차이

| 구분 | 로컬 테스트 PKG | 외부 배포 PKG |
| --- | --- | --- |
| 파일명 | `AIRAR-Remote-<version>-arm64.pkg` | `AIRAR-Remote-<version>-arm64-distribution.pkg` |
| 만드는 방법 | Xcode `AIRAR Package` + `Cmd-B` | `./scripts/distribute_airar_macos.sh` |
| 서명 | 일반적으로 Apple Development 앱 서명, PKG는 미서명 가능 | Developer ID Application + Developer ID Installer |
| Apple 공증 | 없음 | 공증 및 스테이플링 완료 |
| 사용처 | 개발 Mac에서 설치·서비스 테스트 | 다른 Mac 및 고객에게 전달 |

다른 Mac에서 설치가 안 되거나 Gatekeeper 경고가 나는 것을 피하려면 첫 번째 파일이 아닌 **`-distribution.pkg` 파일만** 전달합니다.

## 정식 공증 배포판 만들기

### 배포 전 준비 상태 확인

이 Mac의 로그인 키체인에, 같은 Apple Developer 팀의 아래 인증서와 개인 키가 있어야 합니다.

- `Developer ID Application: Air AR Co., Ltd. (3F89Q9UTBB)`
- `Developer ID Installer: Air AR Co., Ltd. (3F89Q9UTBB)`

공증 프로필도 한 번 저장되어 있어야 합니다. 앱 전용 암호는 명령 줄이나 Git에 넣지 않고 입력 프롬프트에서만 사용합니다.

```bash
xcrun notarytool store-credentials "AIRAR_NOTARY_PROFILE" \
  --apple-id "AIRAR_개발자_계정_이메일" \
  --team-id "3F89Q9UTBB"
```

준비 상태를 확인합니다.

```bash
export AIRAR_NOTARY_PROFILE="AIRAR_NOTARY_PROFILE"
./scripts/check_airar_macos_distribution.sh
```

`Application identity`, `Installer identity`, `Notary Keychain profile` 세 줄이 모두 `[ready]`여야 합니다.

### 배포 명령

테스트가 끝난 코드에서 실행합니다.

```bash
export AIRAR_NOTARY_PROFILE="AIRAR_NOTARY_PROFILE"
./scripts/distribute_airar_macos.sh
```

스크립트는 Developer ID 서명, Hardened Runtime 및 타임스탬프 확인, PKG 서명, Apple 공증 제출, 스테이플링, Gatekeeper 검사를 순서대로 실행합니다. 성공했을 때만 아래 파일을 생성합니다.

```text
artifacts/macos/AIRAR-Remote-<version>-arm64-distribution.pkg
```

최종 파일을 독립적으로 다시 확인할 수 있습니다.

```bash
./scripts/test_airar_macos_package.sh --distribution \
  "artifacts/macos/AIRAR-Remote-<version>-arm64-distribution.pkg"

pkgutil --check-signature \
  "artifacts/macos/AIRAR-Remote-<version>-arm64-distribution.pkg"

spctl --assess --verbose=4 --type install \
  "artifacts/macos/AIRAR-Remote-<version>-arm64-distribution.pkg"
```

## 버전과 빌드 번호 올리기

macOS PKG의 버전은 `flutter/pubspec.yaml`의 한 줄에서 가져옵니다.

```yaml
version: 1.4.9+67
```

- `1.4.9`: 사용자에게 보이는 버전 및 PKG 파일명에 쓰이는 버전
- `67`: 내부 빌드 번호 (`CFBundleVersion`)

새 배포 전에는 이 줄만 예를 들어 다음처럼 변경합니다.

```yaml
version: 1.4.10+68
```

그 뒤 Xcode에서 다시 빌드하거나 배포 스크립트를 실행합니다. `Info.plist`나 `AppInfo.xcconfig`에 버전을 별도로 적지 않습니다. 해당 값들은 Flutter의 `FLUTTER_BUILD_NAME`, `FLUTTER_BUILD_NUMBER`를 사용합니다.

## 다른 Mac에서 첫 설치 후 해야 할 일

공증 PKG를 설치한 뒤 `/Applications/AIRAR Remote.app`을 한 번 실행합니다. 원격 제어를 받으려면 macOS **시스템 설정 → 개인정보 보호 및 보안**에서 다음 권한을 허용합니다.

- 화면 및 시스템 오디오 기록
- 손쉬운 사용
- 입력 모니터링

AIRAR가 권한 안내를 표시하면 `Configure`를 눌러 해당 설정 화면으로 이동할 수 있습니다. 권한을 부여한 뒤 AIRAR를 완전히 종료했다가 다시 실행하고, 다른 기기에서 실제 원격 접속과 키보드 입력을 점검합니다.

## 권장 릴리스 체크리스트

- [ ] `Runner` Scheme에서 `Cmd-R`로 핵심 기능 확인
- [ ] `AIRAR Package` Scheme에서 `Cmd-B` 후 로컬 설치 및 서비스 확인
- [ ] 다른 기기에서 접속, 화면, 마우스, 키보드, 파일 전송을 실제 확인
- [ ] `flutter/pubspec.yaml`의 버전과 빌드 번호를 올림
- [ ] `./scripts/check_airar_macos_distribution.sh`가 모두 `[ready]`
- [ ] `./scripts/distribute_airar_macos.sh` 완료 및 `Accepted` 확인
- [ ] `*-distribution.pkg`에 대해 `test_airar_macos_package.sh --distribution` 통과
- [ ] 깨끗한 다른 Mac에 최종 PKG 설치 및 원격 접속 재확인
- [ ] 소스 변경과 버전 변경을 Git 커밋·푸시

## Git 및 보안 규칙

작업 후에는 변경 사항을 확인하고, 의도한 파일만 커밋합니다.

```bash
git status
git diff
git add <변경한_파일>
git commit -m "feat(macOS): 설명"
git push airar airar/phase1-macos-admin
```

이 프로젝트에서 `airar`는 AIRAR의 GitHub 포크이고, `origin`은 공식 RustDesk upstream입니다. 우리는 `origin`을 읽기 전용 기준 저장소로만 사용하며 **절대로 푸시하지 않습니다**. 추적 브랜치가 이미 설정되어 있다면 `git push`만 실행해도 되지만, 처음이거나 확신이 없을 때는 위의 `git push airar airar/phase1-macos-admin` 명령을 사용합니다.

다음은 절대 Git에 올리지 않습니다.

- 서버 개인 키 `id_ed25519`
- Apple 인증서, 개인 키, `.p12`, provisioning profile
- Apple ID 앱 전용 암호 및 공증 Keychain 프로필 정보
- `flutter/macos/Runner/Configs/LocalSigning.xcconfig`
- 빌드 결과물과 `artifacts/` 폴더

반대로 `config/airar_ed25519_public_key`는 서버 신원을 검증하기 위한 **공개키**이며 저장소에 추적되는 정상 파일입니다.

## 자주 발생하는 문제

### `No such module` 또는 Pods 관련 Xcode 오류

`Runner.xcodeproj`가 아니라 `flutter/macos/Runner.xcworkspace`를 열었는지 확인합니다. 새 환경에서는 `./scripts/setup_xcode_macos_dev.sh 3F89Q9UTBB`를 실행해 Flutter 의존성과 Pods를 준비합니다.

### `codesign` 키체인 비밀번호 창이 계속 나타남

이 창의 비밀번호는 Apple ID 비밀번호나 공증용 앱 암호가 아니라 **현재 Mac 로그인 비밀번호**입니다. 같은 빌드 중 여러 중첩 실행 파일을 서명하므로 창이 여러 번 뜰 수 있습니다. 비밀번호를 입력하고 **항상 허용**을 선택합니다. 이후에도 반복되면 Keychain Access에서 해당 Developer ID 인증서 아래에 개인 키가 있는지, 인증서가 `login` 키체인에 있는지 확인합니다.

### 배포 준비 검사에서 공증 프로필이 없다고 나옴

현재 셸에 다음을 설정했는지 확인합니다.

```bash
export AIRAR_NOTARY_PROFILE="AIRAR_NOTARY_PROFILE"
./scripts/check_airar_macos_distribution.sh
```

여전히 실패하면 같은 AIRAR 개발팀 Apple ID로 `xcrun notarytool store-credentials`를 다시 실행합니다.

### 다른 Mac에서 PKG가 열리지 않음

로컬 테스트 PKG가 아닌 `AIRAR-Remote-<version>-arm64-distribution.pkg`인지 확인합니다. 배포 Mac에서 `spctl --assess --verbose=4 --type install <파일>` 검사를 통과한 결과물만 전달합니다.

### 서비스는 설치됐지만 원격 제어가 안 됨

`launchctl print`로 서비스 상태를 먼저 확인합니다. 서비스가 정상이어도 화면 기록·손쉬운 사용·입력 모니터링 권한이 없으면 화면 공유나 키보드/마우스 제어가 제한됩니다. 권한을 부여한 뒤 앱과 서비스가 다시 시작되었는지 확인하고, 다른 기기에서 실제 접속 시험을 합니다.

## 관련 문서

- [Xcode 개발 및 패키지·공증의 세부 기술 문서](airar-xcode-macos-development.md)
- [AIRAR 3단계 개발 계획](../AIRAR_RustDesk_3Phase_Codex_Development_Plan.md)
