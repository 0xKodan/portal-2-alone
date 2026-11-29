# 테스트 작성 관례
- 단계 머신 패턴을 쓴다: `::X <- { stage = 0, until = 0.0 }`, tick 함수에서 `t < X.until`이면 기다리고, `Solo.tickFns.append(XStep)`으로 등록한다.
- watchdog(`Time() > 150` → FAIL + quit)은 `SoloSettled()` 검사보다 앞에 둔다. settled는 stage 0에서만 요구하므로 사람을 공중에 두면 settled가 영원히 안 돼서 멈출 수 있다.
- `test.ps1`은 기본으로 `host_timescale 2`(2배속)로 돌린다. 틱 길이는 그대로라 게임 안 결과는 같다. 스크립트 시간은 `Time()`(게임 시간)으로 재고 실제 시간(`Plat_FloatTime`, 벽시계)에 기대지 않는다. 실제 시간을 재는 테스트(`solo_perf_*`)나 실제 입력 테스트는 `-TimeScale 1`로 돌린다. `-TimeoutSec`은 게임 초로 쓰며 실제 대기 시간은 배속으로 나눈 값 + 20초다.
- 판정은 `SoloTest(ok, "name", "detail")`로 한다. 결과 줄은 `[SOLO-TEST] PASS/FAIL`이다.
- 사람 조작은 `SoloServerCmd("cmd1 ...")`, 봇은 `cmd2`로 한다.
- 스크린샷은 `SoloServerCmd("jpeg name 85")`로 찍는다. `tests/out/<name>/`로 복사된다.
- 끝은 `SoloServerCmd("quit")`로 한다.
- 테스트 맵에서 사람이 출구 문 쪽을 보고 핑하면 "문 너머"로 핑이 해석되므로 이동 자체를 실험할 때는 `SoloBotCommandGoTo(pos)`를 직접 부른다.
- 테스트 시에는 소리는 0으로 설정하며, 사용자의 커서를 뺏어가지 않도록 한다. 테스트 창이 사용자의 화면을 덮어버리는 것도 지양한다. 단, 게임이 끝난 뒤에는 소리를 되돌린다. (값을 모르겠다면 기본값 0.025로 되돌린다)