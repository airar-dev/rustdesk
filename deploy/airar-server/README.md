# AIRAR Remote 복구 | Windows + Docker Desktop

## 미니 PC에서 준비

1. 회사가 관리하는 새 도메인에 DNS A 레코드를 만들고 공유기의 공인 IPv4를 지정한다. DNS 전용으로 설정한다. 유동 IP라면 갱신 방법을 마련한다. 공유기 WAN 주소가 공인 IP와 다르면 이중 NAT 또는 통신사 CGNAT 여부를 먼저 확인한다.
2. Docker Desktop을 Linux 컨테이너 모드로 실행한다. 절전 모드를 끄고 Docker Desktop의 로그인 시 자동 시작을 설정한다. 전원 복구 후 Windows 로그인 전에도 서비스가 필요한 경우 별도 검증이 필요하다.
3. ZIP을 사용자 전용 로컬 폴더에 풀고 config와 deploy 폴더의 상대 위치를 유지한다. 동기화 폴더를 피한다. 원본 개인키는 별도 보관하고 사본만 deploy\airar-server\data\id_ed25519에 넣는다. 확장자는 없다. SSH 키가 아닌 새로 발급한 AIRAR RustDesk 서버 키를 사용한다.
4. DB 백업이 있다면 처음 실행하기 전에 data 폴더에 복원한다. db_v2.sqlite3과 관련 WAL 파일 등은 일관된 시점의 백업을 사용한다. DB가 없으면 새로 생성되므로 장치 재등록과 기존 ID 유지 여부를 확인한다.

## 실행과 확인

압축을 푼 최상위 폴더에서 PowerShell을 열고 실행한다.

```powershell
cd .\deploy\airar-server
.\start.ps1
```

기본 주소는 remote.airar.co이며 AIRAR_HOST 환경 변수로 변경할 수 있다. 첫 실행에는 이미지 다운로드를 위한 인터넷 연결이 필요하다. 스크립트는 네트워크를 끈 임시 Node 컨테이너에서 개인키와 앱 공개키를 비교한다. 실패하면 기동을 중단한다. 성공하면 도메인을 .env에 저장하고 두 서버를 실행한다. 재실행하면 설정한 도메인으로 .env를 갱신한다.

```powershell
docker compose ps
docker compose logs --tail 80 hbbs hbbr
```

두 서비스가 Up 상태이고 키나 DB 오류, 재시작 반복이 없는지 확인한다. 오류가 있으면 docker compose down으로 중지한 뒤 원본 백업과 폴더 접근 권한을 점검한다.

## 외부 접속

- 미니 PC의 LAN IP를 고정한다. 기존 NAS 포트 전달 대상을 미니 PC로 바꾼다. TCP 21115, 21116, 21117 및 UDP 21116만 공유기와 Windows 방화벽에 허용한다. 웹 클라이언트는 포함하지 않았다.
- 일반 RustDesk 단말은 ID 서버와 릴레이 서버를 새 도메인으로 바꾸고 Key에 config\airar_ed25519_public_key의 내용을 설정한다. 개인키는 단말에 복사하지 않는다. 기존 서버가 끊긴 원격지에는 현장 작업이나 별도 관리 경로가 필요하다.
- AIRAR 관리형 앱은 새 주소로 다시 빌드해 배포한다. 아래 명령은 소스 저장소 루트에서 실행한다. 기본 주소는 remote.airar.co이다.

```powershell
$env:AIRAR_HOST = 'remote.airar.co'
.\scripts\build_airar_windows_admin.ps1
```

```bash
AIRAR_HOST=remote.airar.co bash scripts/build_airar_macos_admin.sh
```

- 먼저 한 대만 등록하고 다른 네트워크에서 화면, 입력, 릴레이 연결, 재부팅 후 재접속을 확인한다. 사내에서만 실패하면 내부 DNS와 NAT 루프백을 점검한다.
- 점검 시간에 docker compose stop으로 정지하고 data 전체와 .env를 다른 매체에 암호화 백업한 뒤 docker compose start로 재개한다. 개인키가 포함된 data를 공유하거나 Git에 올리지 않는다.

[공식 Compose 예제](https://github.com/rustdesk/rustdesk-server/blob/master/docker-compose.yml) · [서버 1.1.16](https://github.com/rustdesk/rustdesk-server/releases/tag/1.1.16)
