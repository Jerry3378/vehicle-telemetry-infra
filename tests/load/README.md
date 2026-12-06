# 부하 테스트

| 파일 | 내용 |
|---|---|
| `../../app/simulator/simulator.py` | MQTT 수집 부하 (차량 N대 × 초당 rate건, QoS1). 5초마다 처리량·PUBACK p95 출력, 결과 CSV 저장 |
| `api_load.js` | 조회 API 부하 (k6, 50 RPS, p95 ≤ 300ms 임계값) |
| `check_loss.sql` | DB에서 유실·지연 분포·노드별 분산 확인 |
| `../local/docker-compose.yml` | 클라우드 없이 PC에서 같은 흐름을 재현하는 로컬 구성 |

## 측정 계획 (리포트 6.1)
목표: **1,000 msg/s에서 수집 p95 ≤ 2초, 유실 0**, API p95 ≤ 300ms @ 50 RPS.

| 단계 | 명령 (loadgen VM 또는 본인 PC, `cd config/loadgen`) | 기록할 것 |
|---|---|---|
| ① 기준 | `... run --rm simulator --hosts <LB_IP> --vehicles 200 --connections 10 --duration 300` | 처리량, p95, CPU |
| ② 목표 부하 | `--vehicles 1000 --connections 50 --duration 600` | 위 + 유실(check_loss.sql) |
| ③ 피크 찾기 | `--vehicles 2000`, `3000`, `5000` … p95가 2초를 넘거나 유실이 생길 때까지 | 한계 처리량, 병목 자원 |
| ④ 개선 후 재측정 | 병목을 고친 뒤(예: BATCH_SIZE, 브로커 3대, offering 상향) ③ 반복 | 개선 전후 표 |
| ⑤ API | `k6 ... api_load.js` 를 ②와 동시에 | API p95, 에러율 |

공통 앞부분: `docker compose --env-file ../.env run --rm simulator --metrics-port 9102`

병목 찾는 법: Grafana 대시보드에서 부하를 올릴 때 **가장 먼저 한계에 닿는 패널**을 봅니다.
- 브로커 VM CPU가 먼저 85%↑ → 브로커/수집기 병목 → `broker_count` 3 또는 offering 상향
- "DB 배치 INSERT p95"가 먼저 급증, DB VM CPU·디스크 대기 ↑ → DB 병목 → `BATCH_SIZE` 키우기, DB offering 상향
- "저장 대기열"이 계속 쌓임 → 수집기가 DB 속도를 못 따라감
- 시뮬레이터 PUBACK p95만 늘고 서버 지표는 여유 → 부하 발생기(본인 PC/VPN) 자체가 병목 → loadgen VM 사용

## 로컬 리허설 결과 (2026-12-04, 클라우드 아님, 참고용)
같은 코드를 Docker로 한 PC에 띄워 확인한 값입니다(evidence/local-test/). 클라우드 수치는 위 표대로 다시 잽니다.
- 2,000 msg/s × 30초: 60,011건 전송, PUBACK 100%, DB 유실 0
- 500 msg/s 중 브로커 1대 15초 정지: 재접속 최대 2.03초, 유실 0, 정지 동안 모두 broker-2로 이동
- 200 msg/s 중 DB 8초 정지: 수집기가 배치를 들고 재시도, 유실 0
