# AIRAR Remote 개발 인수인계

2026-12-17 기준 · 다음 작업은 **집에서 Apple Silicon Mac용 Admin을 새 서버 설정으로 빌드하고 사무실 Windows PC에 연결하는 것**입니다.

## 1. Mac에서 소스 준비

처음 받는 경우 다음 두 줄을 실행합니다.

```bash
git clone --branch airar/phase1-macos-admin --recurse-submodules https://github.com/airar-dev/rustdesk.git Airar-remote
cd Airar-remote
```

이미 받은 프로젝트라면 저장소 루트에서 `git status --short --branch`로 로컬 변경을 확인합니다. 변경 사항은 먼저 별도로 저장하고, 아래 명령 중 하나라도 실패하면 원인을 확인한 후 진행합니다.

```bash
git fetch origin refs/heads/airar/phase1-macos-admin:refs/remotes/origin/airar/phase1-macos-admin
git switch airar/phase1-macos-admin
git merge --ff-only origin/airar/phase1-macos-admin
git submodule sync --recursive
git submodule update --init --recursive
git submodule status
```

Mac 브랜치에는 로그인과 재부팅 후 서비스를 유지하는 수정이 있습니다. `libs/hbb_common`은 이 브랜치가 지정한 커밋을 사용합니다. 서브모듈 상태에 `-`, `+` 또는 `U`가 표시되면 빌드 전에 확인하세요.

## 2. macOS Admin 빌드

기준 환경은 Apple Silicon, Flutter 3.24.5, Rust 1.81.0, Xcode, CocoaPods, NASM 2.16.03, vcpkg `arm64-osx`입니다. 새 환경에서는 [빌드 가이드](docs/AIRAR_macOS_개발_빌드_배포_가이드.md)에 따라 로컬 의존성과 서명을 준비합니다. 기존 환경에서는 [Xcode 설정](docs/airar-xcode-macos-development.md)에 이전 서버 주소나 키 경로가 남았는지 확인합니다.

```bash
unset AIRAR_HOST AIRAR_PUBLIC_KEY_FILE AIRAR_PRIVATE_KEY
export RUSTUP_TOOLCHAIN=1.81.0
flutter --version
rustc --version
./scripts/package_airar_macos.sh --build
```

성공하면 출력된 실제 파일명으로 아래 경로의 `<version>`을 바꿔 검증합니다.

```bash
./scripts/test_airar_macos_package.sh "artifacts/macos/AIRAR-Remote-<version>-arm64.pkg"
```

이 패키지는 로컬 테스트용입니다. 직원 배포 전에는 서명과 공증을 마친 배포 패키지를 검증하세요. 앱만 빌드할 때는 `./scripts/build_airar_macos_admin.sh`를 실행합니다. Xcode에서는 `open flutter/macos/Runner.xcworkspace`로 엽니다.

## 3. 사무실 연결 확인

기존 NAS를 Windows 미니 PC의 Docker Desktop 서버(hbbs, hbbr)로 교체했습니다. ID 서버와 릴레이 서버의 기본값은 모두 `remote.airar.co`입니다. 클라이언트는 [저장소의 공개키](config/airar_ed25519_public_key)를 사용합니다. Mac에 서버나 개인키를 복사할 필요가 없습니다.

사무실 내부에서 Windows Admin 간 직접 연결과 서버 TCP 21115~21117 접근을 확인했습니다. 집에서 다음 항목을 확인하세요.

- [ ] Mac에서 새 앱을 열고 ID와 준비 상태를 확인합니다. 이전 설치의 서버 설정이 남았다면 주소와 공개키를 대조합니다.
- [ ] 접속이 허용된 사무실 PC의 ID로 연결하고 화면, 키보드, 마우스, 클립보드를 확인합니다.
- [ ] 연결이 직접 연결인지 릴레이인지 기록합니다. 직접 연결만 성공했다면 릴레이는 별도로 시험합니다.
- [ ] 연결 실패 시 집에서 도메인과 TCP 포트 접근을 확인하고, 사무실에서 UDP 21116 포워딩 및 hbbs와 hbbr 로그를 확인합니다.
- [ ] Mac 재로그인 후 서비스 상태를 확인합니다. 사무실 서버 재부팅과 키 백업 복구 검증은 별도 점검 일정에 진행합니다.

## 4. Windows와 Agent 후속 작업

- `airar/phase2-windows-admin`에 Windows EXE와 MSI 빌드 스크립트, 서버 운영 문서 `deploy/airar-server/README.md`가 있습니다. 업데이트 시 기존 설치 형식을 유지합니다.
- Admin은 연결 요청과 수신이 모두 가능합니다. Windows Agent는 지원을 받는 용도로 계획했으며 아직 출시 전입니다. [개발 계획](docs/AIRAR_RustDesk_3Phase_Codex_Development_Plan.md)에 따라 다른 PC로 연결을 시작하는 기능을 코어에서도 제한하고 검증해야 합니다.
- [직원용 안내문](docs/AIRAR-Remote-Staff-Guide.html)은 내려받아 브라우저에서 열 수 있습니다. Agent 부분은 실제 설치본과 대조한 후 배포하세요.
- 서버 개인키, 비밀번호, 고객 로그, 설치 ZIP은 Git에 올리지 않습니다.
