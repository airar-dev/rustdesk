# AIRAR Remote — Windows Admin 빌드 가이드 (Phase 2)

이 문서는 `airar/phase2-windows-admin` 브랜치에서 **AIRAR Remote Admin for Windows x64**
설치 파일을 스스로 빌드하는 방법을 정리합니다. 대상은 Windows 10/11 x64 개발 PC입니다.

macOS 빌드는 [`AIRAR_macOS_개발_빌드_배포_가이드.md`](AIRAR_macOS_개발_빌드_배포_가이드.md)를 참고하세요.

---

## 한눈에 보는 흐름

```text
소스 준비 (git clone + submodule)
  → 처음 한 번: scripts\setup_airar_windows_dev.ps1   (툴체인 설치, 오래 걸림)
  → 빌드:      scripts\build_airar_windows_admin.ps1   (managed 설치 파일 생성)
  → 산출물:    <repo>\AIRAR-Remote-Admin-Setup-x64.exe
  → 배포/설치: 현장 PC에서 --silent-install
```

빌드는 **PowerShell**에서 실행합니다. 관리자 권한은 필요 없습니다(설치 시점에만 필요).

---

## 0. 소스 준비

```powershell
git clone --branch airar/phase2-windows-admin https://github.com/airar-dev/rustdesk.git Airar-remote
cd Airar-remote
git submodule update --init --recursive
```

`libs/hbb_common` 서브모듈이 `airar/phase2-windows-admin` 브랜치로 체크아웃되는지 확인하세요.
(부모 리포의 포인터가 가리키는 커밋으로 detached HEAD 상태가 정상입니다.)

---

## 1. 처음 한 번: 개발 환경 준비

### 1-1. 직접 설치해야 하는 것 (스크립트가 안 해줌)

| 항목 | 버전/워크로드 | 비고 |
| --- | --- | --- |
| **Visual Studio** | **2022** + "C++를 사용한 데스크톱 개발" 워크로드 (MSVC v143, Windows 10/11 SDK) | VS 2026(v18)만 있으면 Flutter 3.24의 CMake 생성기와 안 맞을 수 있음. **2022를 권장.** 2022가 없으면 `-AIRAR_VS_PATH` 환경변수로 경로 지정 가능 |
| **Python 3** | 3.10 ~ 3.12, `python` 명령이 PATH에 | Microsoft Store 버전(`python3.exe` 셰임)이 아닌 실제 설치본 권장 |
| **Git** | 최신 | |

> ⚠️ Windows에 여러 Python이 깔려 있으면 `python`과 `python3`가 서로 다른 인터프리터를 가리킬 수 있습니다.
> `build.py`는 자신을 실행한 인터프리터(`sys.executable`)를 재사용하므로, 빌드 스크립트를 `python .\build.py`로
> 호출하는 한 문제 없습니다. 직접 `python3 ...`를 치지 마세요.

### 1-2. 자동 설치 (프로비저너)

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\setup_airar_windows_dev.ps1
```

`<repo>\.build-deps\` 아래에 (git에 포함 안 됨) 다음을 설치합니다 — 전부 상위 CI
(`.github/workflows/flutter-build.yml`, `build-for-windows-flutter` x64 잡)와 동일 버전 고정:

| 컴포넌트 | 버전 | 위치 |
| --- | --- | --- |
| Rust (MSVC) | **1.75.0** `x86_64-pc-windows-msvc` | `%USERPROFILE%\.cargo` (rustup) |
| flutter_rust_bridge_codegen | **1.80.1** (`--features uuid`) | `%USERPROFILE%\.cargo\bin` |
| cargo-expand | **1.0.95** | `%USERPROFILE%\.cargo\bin` |
| Flutter | **3.24.5** stable (정확히) | `.build-deps\flutter` |
| LLVM/Clang | **15.0.6** | `.build-deps\llvm` |
| NASM | **2.16.03** | `.build-deps\nasm-2.16.03` |
| vcpkg | commit `9e593bb18…` / triplet `x64-windows-static` | `.build-deps\vcpkg` |
| Python `brotli` 모듈 | — | libs\portable 패커용 |

> **vcpkg 의존성 빌드(aom, libvpx, opus, libyuv, ffmpeg w/ nvcodec+amf+qsv)가 제일 오래 걸립니다
> — 첫 실행 시 20~40분.** 중간에 끊겨도 스크립트를 다시 실행하면 완료된 단계는 건너뜁니다.

시스템에 이미 다른 버전의 Flutter가 있어도 됩니다. 빌드 스크립트가 `.build-deps\flutter`만 PATH 앞에
붙여 씁니다.

---

## 2. 빌드

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\build_airar_windows_admin.ps1
```

기본 실행 = **managed 빌드 + 설치 파일 생성**. 순서:

1. VS 2022 개발 환경(`vcvars64.bat`) import → `VCPKG_ROOT` 등 재지정
2. 툴체인 버전 검증 (틀리면 중단)
3. `AIRAR_ROLE=admin`, `AIRAR_ID_SERVER=remote.airar.co`, `AIRAR_RELAY_SERVER=remote.airar.co`,
   `AIRAR_PUBLIC_KEY=<config\airar_ed25519_public_key 내용>` 을 컴파일타임 환경변수로 설정
4. Flutter SDK 준비 (precache, 커스텀 엔진 스왑, dropdown_menu 패치) — 멱등, 재실행 안전
5. `flutter pub get`
6. `flutter_rust_bridge_codegen` (브릿지 + freezed 생성, `--llvm-path` 로 libclang 지정)
7. `python .\build.py --flutter --hwcodec --vram`
   - `cargo build --lib --release` → `librustdesk.dll`
   - `flutter build windows --release` → `rustdesk.exe`
   - managed 빌드면 `rustdesk.exe` → **`AIRAR-Remote.exe`** 로 리네임
   - `libs\portable` 패커 컴파일 + 압축 → **`AIRAR-Remote-Admin-Setup-x64.exe`**

**첫 빌드는 `librustdesk` 크레이트 컴파일에 30~60분** 걸립니다. 이후는 증분 빌드라 몇 분.

### 옵션

| 명령 | 결과 |
| --- | --- |
| `build_airar_windows_admin.ps1` | managed 포터블 설치 파일 (`AIRAR-Remote-Admin-Setup-x64.exe`) |
| `build_airar_windows_admin.ps1 -SkipPortablePack` | 설치 파일 없이 실행 폴더만 (빠름) |
| `build_airar_windows_admin.ps1 -Unmanaged` | 업스트림 "RustDesk" 정체성으로 빌드 (툴체인 검증용). **이 빌드는 `--install` 하지 마세요** |
| `-PublicKeyFile <경로>` | 공개 키 파일 위치 override (기본: `config\airar_ed25519_public_key`) |
| `-AIRAR_VS_PATH <경로>` (환경변수) | vcvars용 VS 설치 경로 강제 지정 |

### MSI 인스톨러 (fleet 배포용)

포터블 exe 대신 **표준 MSI**를 원하면 (`msiexec /qn`, GPO/Intune 배포, Add/Remove Programs):

```powershell
# 앱을 먼저 빌드 (-SkipPortablePack 로 폴더만 만들어도 됨)
powershell -ExecutionPolicy Bypass -File .\scripts\build_airar_windows_msi.ps1
```

RustDesk의 `res\msi` (WiX v4) 프로젝트를 래핑합니다. `preprocess.py` 가 WiX/CustomActions
소스를 AIRAR 이름으로 **제자리 수정**하므로 (git 추적 파일), 스크립트가 빌드 전후로 스냅샷·복원합니다.

- 추가 툴: **.NET SDK, NuGet CLI, MSBuild + VS 2022 C++ v143** (WiX v4.0.5는 `nuget restore`로 자동)
- 산출물: `<repo>\AIRAR-Remote-Admin-x64.msi` (ProductName `AIRAR-Remote`, Manufacturer `AIRAR`)
- 옵션: `-Version 1.4.9` (기본: exe에서 읽음), `-SupportUrl https://airar.co`, `-KeepPreprocessed` (디버그)
- **주의**: 실행 전 `res\msi` 에 커밋 안 된 변경이 없어야 합니다 (스크립트가 확인 후 중단).

> 🔒 개인 키(`id_ed25519`)는 **절대** 빌드에 넘기지 마세요. `AIRAR_PRIVATE_KEY` 환경변수가 있으면 빌드가 중단됩니다.

---

## 3. 산출물

| 파일 | 위치 | 설명 |
| --- | --- | --- |
| **`AIRAR-Remote-Admin-Setup-x64.exe`** | `<repo>\` (리포 루트) | 단일 파일 배포용. gitignore됨 |
| `AIRAR-Remote.exe` + `librustdesk.dll` + 플러그인 DLL + `data\` | `<repo>\flutter\build\windows\x64\runner\Release\` | 포터블 앱 폴더 |

설치 파일 exe 메타데이터: ProductName "AIRAR Remote Admin", CompanyName "AIRAR",
아이콘은 AIRAR 로고. `librustdesk.dll` 에는 `remote.airar.co` 만 내장되고 업스트림
RustDesk 서버/키는 들어가지 않습니다.

### 검증 (선택)

```powershell
# 설치 파일 안에 업스트림 흔적이 없는지
$d = [IO.File]::ReadAllBytes("AIRAR-Remote-Admin-Setup-x64.exe")
$s = [Text.Encoding]::Unicode.GetBytes("Purslane")
# (Purslane 이 안 나와야 정상 — 상세 검증은 claudedocs/airar-windows-build-status.md 참고)
```

---

## 4. 배포 · 설치

### 방법 A — 포터블 셋업 exe

`AIRAR-Remote-Admin-Setup-x64.exe`는 전통적 설치 마법사가 아니라 **자가 압축 포터블 런처**입니다.

| 실행 방법 | 동작 |
| --- | --- |
| **더블클릭** | `%LOCALAPPDATA%\rustdesk\` 에 압축 해제 → GUI 설치 화면 표시 → "수락하고 설치" 클릭 (UAC 승인) → `C:\Program Files\AIRAR-Remote\` 설치 + `AIRAR-Remote` 서비스 등록 |
| **`AIRAR-Remote-Admin-Setup-x64.exe --silent-install`** | GUI 없이 설치. 헤드리스/RDP/GPU 없는 PC에서 필수 (5-1 참고). 대시 **두 개** |

### 방법 B — MSI (권장, 여러 대 배포)

```powershell
msiexec /i "AIRAR-Remote-Admin-x64.msi" /qn          # 무인 설치
msiexec /x "AIRAR-Remote-Admin-x64.msi" /qn          # 제거
msiexec /i "AIRAR-Remote-Admin-x64.msi" /l*v inst.log  # 로그
```

Add/Remove Programs에 "AIRAR-Remote" (게시자 "AIRAR") 로 등록. GPO/Intune 소프트웨어 배포 가능.
셋업 exe 파일 잠김 문제 없음.

#### 바로가기 (바탕화면 · 시작 메뉴)

기본값은 **바탕화면 아이콘 + 시작 메뉴 바로가기 모두 생성** (`/qn` 무인 설치 포함). 마법사에서는
"Destination Folder" 페이지의 체크박스로 고르고, 이미 설치된 PC에서 MSI를 다시 실행하면
**Repair** 뒤에 같은 체크박스 페이지가 나와서 바로가기를 추가/제거할 수 있습니다.

```powershell
# 무인 설치에서 끄기 (0 이외의 값은 켜짐)
msiexec /i "AIRAR-Remote-Admin-x64.msi" /qn CREATEDESKTOPSHORTCUTS=0 CREATESTARTMENUSHORTCUTS=0
# 이미 설치된 PC: UI 없이 바로가기 다시 만들기 (Repair 와 동일)
msiexec /i "AIRAR-Remote-Admin-x64.msi" /qn REINSTALL=ALL REINSTALLMODE=ecmus UI_DESKTOPSHORTCUTS=1 UI_STARTMENUSHORTCUTS=1
```

선택은 `HKCR\.airar-remote` 의 `DESKTOPSHORTCUTS` / `STARTMENUSHORTCUTS` 에 저장되어 **업그레이드·Repair 때만**
이어집니다. 제품이 없는 PC의 새 설치는 이 값을 무시하고 기본값(생성)을 씁니다 — 이전에는 제거 실패 등으로
남은 `0` 이 모든 재설치에서 바로가기를 조용히 막았습니다.

### 설치 확인

```powershell
Get-Service AIRAR-Remote
Test-Path "C:\Program Files\AIRAR-Remote\AIRAR-Remote.exe"
```

### Device ID / 비밀번호

```powershell
# ID (GUI exe라 콘솔 출력이 안 붙음 → 파일로 리다이렉트)
Start-Process "C:\Program Files\AIRAR-Remote\AIRAR-Remote.exe" -ArgumentList "--get-id" `
  -RedirectStandardOutput "$env:USERPROFILE\Desktop\airar-id.txt" -NoNewWindow -Wait
Get-Content "$env:USERPROFILE\Desktop\airar-id.txt"

# 무인 접속용 영구 비밀번호
& "C:\Program Files\AIRAR-Remote\AIRAR-Remote.exe" --password "원하는비밀번호"
```

### 제거

```powershell
& "C:\Program Files\AIRAR-Remote\AIRAR-Remote.exe" --uninstall
# 또는 설정 > 앱 > "AIRAR-Remote"
```

---

## 5. 꼭 알아둘 제약 / 함정

### 5-1. 대상 PC에서 하얀 화면 (로컬 GUI)

`flutter_windows.dll`(RustDesk 커스텀 엔진)은 OpenGL/D3D9를 씁니다. **RDP 세션 안에서 실행**하거나
**GPU 드라이버가 없는 VM/헤드리스 PC**에서는 렌더링이 안 되어 하얀 화면만 나옵니다.

- 설치는 **`--silent-install`** 로 (GUI 안 뜸)
- 원격 제어 자체(Mac/Win Admin → 대상)는 데스크톱 캡처 방식이라 대상의 로컬 하얀 화면과 무관하게 정상 동작
- 대상에서 로컬 GUI가 꼭 필요하면 GPU 드라이버 설치 / 물리 콘솔에서 실행

### 5-2. Windows 대상: 로그인 화면 통과 시 입력 끊김

Windows **Session 0 격리** 때문에, 로그인(비밀번호) 화면에서 접속한 뒤 대상이 로그인하면
기존 연결이 로그인 화면 서버(session 0)에 묶인 채 남아 **입력이 사용자 세션에 안 들어갑니다**
(화면은 계속 보임). RustDesk 업스트림 제약이며 macOS 대상은 이 문제가 없습니다.

- **회피 1**: 로그인 후 한 번 **재접속**
- **회피 2 (무인 PC 권장)**: 대상 PC **자동 로그인** 설정 (`netplwiz` / `AutoAdminLogon`) +
  절전·잠금 화면 비활성 → 로그인 화면을 거칠 일이 없어짐

### 5-3. 설치 파일 이름

`click_setup` 자동 감지는 파일명이 `install.exe` / `setup.exe` / `setup-x64.exe` / `setup-arm64.exe`
로 끝날 때만 동작합니다 (`common::has_setup_exe_suffix`). 이름을 바꾸려면 이 접미사를 유지하세요.

### 5-4. `%LOCALAPPDATA%\rustdesk` 공유

패커는 `APP_PREFIX = "rustdesk"` 라 `%LOCALAPPDATA%\rustdesk\` 에 압축을 풉니다. 같은 PC에서
업스트림 RustDesk 포터블을 함께 돌리면 이 폴더가 충돌합니다.

---

## 6. 버전 올리기 / 재빌드

- 버전 문자열은 상위 `.github/workflows/flutter-build.yml` 의 `VERSION` 및 `Cargo.toml` `version` 참조.
  (Phase 2 시점 `1.4.9`)
- 소스 수정 후 재빌드: `build_airar_windows_admin.ps1` 다시 실행. `cargo`/`flutter` 증분 빌드라
  변경 범위만 다시 컴파일. 브릿지 생성(FRB)은 매번 다시 돌아 ~8분 소요.
- 기존 `AIRAR-Remote-Admin-Setup-x64.exe`는 덮어써집니다. 보존하려면 먼저 이름을 바꿔두세요
  (예: `AIRAR-Remote-Admin-Setup-x64.YYYYMMDD.exe`).

---

## 7. 트러블슈팅

| 증상 | 원인 / 해결 |
| --- | --- |
| `cl.exe` 가 `ring` / `zstd-sys` 에서 무진단 exit 2 | vcpkg 빌드와 cargo 빌드가 동시에 돌면서 `cl.exe` 자원 경합. vcpkg 완료 후 재실행, 또는 `cargo build -j 1` |
| `flutter_rust_bridge_codegen failed` / `libclang.dll` 못 찾음 | 빌드 스크립트가 `--llvm-path .build-deps\llvm` 를 넘김. `.build-deps\llvm\bin\libclang.dll` 존재 확인, 없으면 setup 스크립트 재실행 |
| `magnum-opus` / `hwcodec` 빌드 실패, `opus/opus_multistream.h` 못 찾음 | `vcvars` 가 `VCPKG_ROOT` 를 VS 번들 vcpkg로 덮어씀. 빌드 스크립트가 import 후 재지정하므로, 스크립트 밖에서 직접 `cargo` 를 돌렸다면 `VCPKG_ROOT` 를 `.build-deps\vcpkg` 로 다시 설정 |
| `Building Windows application` 후 `generate.py` 가 `ModuleNotFoundError: brotli` | `python3` 셰임이 다른 인터프리터. setup 스크립트가 실행 인터프리터에 `brotli` 설치. `python .\build.py` 로 호출하는지 확인 |
| `flutter build windows` 가 VS 를 못 찾음 / CMake 생성 실패 | VS 2022 C++ 워크로드 설치. VS 2026만 있으면 `$env:AIRAR_VS_PATH` 로 2022 경로 지정 후 재실행 |
| 설치 후 서비스는 뜨는데 원격 입력이 안 됨 | 5-2 참고 (로그인 화면 세션 핸드오프). 재접속 또는 자동 로그인 |
| MSI 설치했는데 바탕화면/시작 메뉴 바로가기가 없음 | MSI를 다시 실행 → Repair → 바로가기 체크 페이지에서 켜기. 무인: `REINSTALL=ALL REINSTALLMODE=ecmus UI_DESKTOPSHORTCUTS=1 UI_STARTMENUSHORTCUTS=1`. (`HKCR\.airar-remote` 에 남은 `0` 이 원인, 4장 방법 B 참고) |
| managed 빌드인데 exe 속성이 "RustDesk" | `Runner.rc` 브랜딩은 CMake **configure** 시점에 `$env:AIRAR_ROLE` 로 결정. stale CMake 캐시면 `flutter\build` 삭제 후 재빌드 |

빌드 환경 관련 상세 노트: [`../claudedocs/airar-windows-build-status.md`](../claudedocs/airar-windows-build-status.md)
