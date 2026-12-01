# Portal 2 Alone

Portal 2 협동 캠페인을 혼자 플레이하는 모드입니다. 당신은 항상 1P이고, 2P는 핑 메뉴로 지시하는 봇이 맡습니다.
두 사람이 동시에 움직여야 하는 구간에서는 **스왑(H)** 으로 두 캐릭터의 정체(위치, 시점, 팀, 모델, 포탈 소유)를 맞바꿔 반대편을 직접 조종할 수 있습니다.

모드가 의도한 플레이는 **스왑을 최소화하는 것**입니다. 맵마다 스왑 횟수로 금·은·동 메달이 매겨집니다.

- 지원 범위: 캘리브레이션, 허브, 협동 코스 1~6 (커뮤니티 협동 맵은 추후 지원 예정)
- 진행도는 게임의 협동 세이브와 별도로 `portal2/SAVE/solo_coop_progress.txt`에 저장됩니다. 원래 협동 진행도는 건드리지 않습니다.

## 설치

### 릴리스로 설치
[Releases](https://github.com/0xKodan/portal-2-alone/releases)에서 최신 버전을 받아 안내에 따라 설치합니다.

### 소스에서 설치
필요한 것: Windows, Portal 2(Steam), PowerShell, Python 3. 플러그인을 직접 빌드하려면 Visual Studio 2022(C++ 데스크톱 개발)가 필요합니다.

```powershell
.\tools\build_plugin.ps1     # plugin/solo_radial.cpp -> mod/addons/solo_radial.dll
.\tools\deploy.ps1           # mod/ -> <Portal 2>\update (모드 파일만 추가)
```
- 지우려면 `.\tools\deploy.ps1 -Uninstall`을 실행합니다. 모드가 넣은 파일만 정확히 지웁니다.
- 게임 경로는 `C:\Program Files (x86)\Steam\steamapps\common\Portal 2`로 가정합니다(`tools/common.ps1`).

## 시작하기
1. Steam에서 Portal 2 실행 옵션에 `+sv_lan 1`을 넣습니다. 없으면 "Steam validation rejected" 오류가 날 수 있습니다.
2. 메인 메뉴 → **협동 플레이** → **혼자 플레이**를 누르면 시작합니다. 처음이면 캘리브레이션(`mp_coop_start`)부터, 그 뒤로는 허브에서 시작합니다.
   - 콘솔에서 `sv_lan 1; exec solo; ss_map mp_coop_lobby_3`처럼 맵을 직접 열어도 됩니다.
   - 개발용으로는 `.\tools\launch.ps1 -Map mp_coop_doors`가 위 설정으로 바로 실행합니다.

## 봇 조종

### 핑 메뉴 (Z)
게임의 기본 핑 메뉴를 그대로 씁니다. 가리킨 대상에 따라 봇이 할 수 있는 행동이 뜹니다.

| 핑 | 봇 행동 |
|---|---|
| 이동 | 경로를 찾아 그 지점까지 감. 닫힌 문 앞이면 열릴 때까지 기다렸다가 통과, 엔딩 리프트면 들어감 |
| 보기 | 그 지점을 바라봄. 근처 레이저를 그쪽으로 돌림 |
| 포탈 1 / 포탈 2 | 그 표면에 봇의 포탈을 쏨 |
| 포탈 들어가기 | 그 포탈로 걸어 들어가거나 뛰어듦 |
| 버튼 누르기 | 받침대 버튼은 눌러 주고, 바닥 버튼은 위에 올라섬 |
| 레버 당기기 | 레버를 당김 |
| 큐브 집기 / 내려놓기 | 큐브를 집거나, 든 큐브를 그 자리(버튼 위면 정중앙)에 내려놓음 |
| 발사대 타기 | 신뢰성 도약 발판을 타고 날아감 |
| 터널 타기 | 유도 터널을 타고 이동 |
| 카운트다운 | 카운트다운 신호. 행동 쌓기 중에는 대기(마우스 휠로 1~9초) |

### 키
기존 설정에서 비어 있던 키에만 바인드합니다. 되돌리려면 콘솔에 `exec solo_unbind`를 입력합니다.

| 키 | 동작 |
|---|---|
| H | 스왑(Atlas ↔ P-body) |
| N | 행동 쌓기: 한 번 누르면 이후 핑들을 쌓아 두고, 다시 누르면 순서대로 실행 |
| B | 봇 정지(쌓아 둔 행동도 비움) |
| TAB | 누르는 동안 봇 시점 보기(분할 화면) |
| V | 조준한 곳으로 봇 이동 |
| X / G | 조준한 곳에 봇 포탈 1 / 2 발사 |
| F6 | 보조 모드: 봇이 당신의 시점에서 포탈을 쏨 |
| F8 | 상태 덤프(`portal2/solo_console.log`에 `[SOLO-REPORT]`로 기록). 버그 리포트에 첨부해 주세요 |

## 메달
맵을 끝내면 그 판의 스왑 횟수가 결과 화면에 나오고, 맵별 기준에 따라 메달을 받습니다. 기본 기준은 금 = 최소 스왑 수, 은 = 금 + 1, 동 = 금 + 3입니다.
가장 좋은 메달이 레벨마다 저장되고, 허브의 코스 보드와 레벨 선택 화면에 표시됩니다.

## 알려진 제약
- `portal2_dlcN` 폴더를 만들지 마세요. 빈 폴더만 있어도 게임 사운드가 깨집니다. 모드는 `update/` 폴더에 설치됩니다.
- `in_forceuser`를 켜면 키보드 입력이 봇으로 넘어가 조작이 꼬입니다. 모드가 0으로 고정합니다.
- 모드는 `sv_cheats 1`을 켭니다(봇 시점과 포탈 처리에 필요).

## 개발
| 경로 | 내용 |
|---|---|
| `mod/scripts/vscripts/solo/` | 모드 본체(VScript/Squirrel): 봇, 경로 찾기, 스왑, 핑, 메달, 진행도 |
| `mod/scripts/vscripts/solo/mapfix/` | 맵별 보정 |
| `mod/scripts/vscripts/solo/maps/` | 브러시 엔티티 바닥 데이터(`tools/brushfloors.py`가 생성, 직접 수정 금지) |
| `plugin/solo_radial.cpp` | 서버 플러그인: 핑 메뉴 연결, 봇 usercmd 입력, 엔진 트레이스, 진행도, HUD |
| `mod/vpk/` | `pak02_dir.vpk`로 묶이는 메뉴·HUD 리소스(`tools/makevpk.py`, `deploy.ps1`이 자동으로 묶음) |
| `tools/` | 배포, 실행, 빌드, 리소스 생성 스크립트 |
| `tests/` | 게임 안에서 도는 자동 테스트(`tests/README.md`) |
| `docs/` | 기술 조사 기록, 쳄버 매트릭스 |

```powershell
.\tools\test.ps1 -Name maze_stairs -Map mp_coop_tbeam_maze -TimeoutSec 200   # 결과: tests/out/<name>/
```
- 게임을 켠 채로 스크립트만 고쳤다면 콘솔에 `script_execute solo/reload`로 모드 스크립트를 다시 불러올 수 있습니다.

## 라이선스
이 모드의 코드와 자체 리소스는 [MIT 라이선스](LICENSE)입니다.
Pretendard 글꼴은 SIL Open Font License를 따릅니다(`mod/resource/solo/Pretendard-LICENSE.txt`).
Portal 2와 그 리소스는 Valve Corporation의 소유이며 이 라이선스에 포함되지 않습니다. 이 모드를 쓰려면 Portal 2 정품이 필요합니다.
