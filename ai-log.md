# AI 활용 기록

> 평가 항목 ⑥ AI 활용 8점: 활용 범위와 방법, 사전 설계와 지침 (2점) / AI 결과를 확인한 방법 (3점) / AI가 틀린 사례 분석 2건 이상 (3점)
> API 키, 비밀번호, 실제 tfvars 값은 AI에 입력하지 않았다. 대시보드 캡처를 넘길 때도 키와 IP가 없는지 먼저 확인했다.

## 1. 사용한 도구와 방식
| 도구 | 용도 | 설정 (자동 실행, 자동 승인 여부) |
|---|---|---|
| Claude (Claude Code, 프로젝트 스레드) | 요구사항 정리, 주제와 시나리오 후보, Terraform/앱/설정 초안, 로컬 테스트, 가이드 작성, 오류 해석, 리포트 초안 | AI는 apply와 destroy를 하지 않도록 정함(CLAUDE.md). 실제 클라우드 적용은 내가 plan을 확인한 뒤 직접 실행 |

## 2. 사전 설계와 지침
- 작업 지침은 [CLAUDE.md](CLAUDE.md)에 정리했다. 금지 사항, 통과 조건 6개, 설계 원칙이 들어 있다.
- 요구사항과 설계를 먼저 정하고 AI에 넘겼다. 넘긴 자료는 주제와 목표 수치 문서, 시나리오 계획서(S1, S4), 과제 안내서 PDF다.
- 통과 조건은 코드로 확인할 수 있게 했다. `terraform test`(mock provider), `conftest verify`(정책 자체 시험), GitHub Actions CI.
- 클라우드에서 명령은 내가 직접 쳤고, AI에는 결과 화면이나 오류 메시지만 키와 IP를 지운 뒤 붙여 넣었다.

## 3. 작업 기록
| 날짜 | 맡긴 일 | 결과 | 확인 방법 | 반영 여부 |
|---|---|---|---|---|
| 2026-11-24 | 과제 안내서 기준 저장소 뼈대 생성 (폴더 구조, variables/outputs 분리, .gitignore, 정적 분석과 정책 설정) | 뼈대 생성 | fmt, validate, tflint 실행, .gitignore 대상 확인 | 반영 |
| 2026-11-24 | 주제 후보와 목표 수치, S1/S4 시나리오 계획 | 차량 텔레메트리 수집으로 확정 | 안내서 배점표와 대조 | 반영 |
| 2026-12-04 | 대시보드 캡처로 자원 한도 판단, 증설 요청 문안 | vCPU 16, 메모리 32GiB, 볼륨 12, 스토리지 240GiB 요청 | VM 수와 사양을 곱해 직접 검산 | 반영 |
| 2026-12-04 | Terraform을 CloudStack용으로 재작성 (VPC, 티어, ACL, LB, 포트포워딩) | 7개 파일 | provider 스키마 덤프와 대조, validate, `terraform test` 4건, tflint, checkov, conftest verify | 반영 |
| 2026-12-04 | 수집기, 시뮬레이터, Mosquitto, PostgreSQL, 모니터링 설정 | app/, config/ | 로컬 Docker로 실제 실행. 2,000 msg/s 유실 0, 브로커 정지 시 재접속 2.03초, DB 8초 정지 유실 0, 복제와 백업 동작, Grafana 패널 표시 | 반영 |
| 2026-12-04 | 배포 스크립트, S1/S4 절차, 실행 가이드 | scripts/, scenarios/, 실행 가이드 | bash -n, 함수 단위 실행, promtool check config | 반영 |
| 2026-12-07 | 첫 apply 오류 4건 해석 (affinity API, 옛 tfvars, provider crash, SSH timeout) | provider 0.5.x 고정, 변수 추가, 허용 대역 추가 | 오류 원문과 provider 소스 대조, 재apply 성공, ssh hostname | 반영 (사례 5, 6) |
| 2026-12-07 | 배포 중 컨테이너 이미지 받기가 멈추는 원인 | VM MTU 1400 설정을 deploy.sh에 추가 | VM 안에서 MTU 값 확인, 재배포 성공 | 반영 |
| 2026-12-07 | 부하 단계 설계와 병목 분석 | 1,000~8,000 msg/s 결과 해석, 병목은 브로커 단일 코어 | DB INSERT 시간, 대기열, 브로커 VM CPU 그래프를 내가 직접 비교 | 리포트 6.1 |
| 2026-12-07 | 복구 시험 스크립트 (restore-test.sh) | RTO 71.9초, 행 수 일치 | 실제 실행 결과 | 반영 |
| 2026-12-07 | S1 결과 해석, 첫 시도 실패 원인 | loadgen MTU 1500이 원인 (사례 7) | MTU 맞춘 뒤 재실험으로 확인 | 반영 |
| 2026-12-07 | S4 중 egress 차단 실패, 경보, DB 디스크, 교체 스크립트 문제 해석 | egress_deny 규칙, offset 5m, BACKUP_KEEP 6, `|| true` | apply 후 C2 전송 FAILED, promtool test rules, df, 스크립트 재실행 | 반영 (사례 8~10) |
| 2026-12-08 | 리포트와 ai-log 초안 | docs/REPORT.md | 수치를 evidence 파일과 하나씩 대조, 문장은 내가 다듬음 | 반영 |

## 4. AI가 틀린 사례
### 사례 1: Solid Cloud를 OpenStack으로 잘못 가정
- AI가 제안한 것: Solid Cloud를 OpenStack 기반으로 추정하고 `openstack` provider로 네트워크, 보안 그룹, Floating IP, Octavia LB 코드를 작성했다.
- 무엇이 틀렸나: 실제 콘솔은 Apache CloudStack이었다. 대시보드에 "CloudStack documentation", "Primary storage", "Service offerings" 메뉴가 있었다. CloudStack에는 보안 그룹 대신 VPC Network ACL이 있고, Floating IP 대신 공인 IP에 포트포워딩과 LB 규칙을 건다. 그래서 코드 전체를 쓸 수 없었다.
- 어떻게 발견했나: 콘솔 대시보드 캡처로 확인했다. validate는 통과했기 때문에 문법 검사만으로는 알 수 없었다.
- 수정 내용: `cloudstack/cloudstack` provider로 전부 바꿨다. provider 스키마를 직접 덤프해 속성 이름을 대조했고, mock provider 테스트를 추가했다.
- 배운 점: 가정을 "확인 필요"로 적어 두기만 하고 넘어가면 안 된다. 클라우드 종류처럼 설계 전체를 좌우하는 가정은 코드를 쓰기 전에 확인해야 한다.

### 사례 2: Mosquitto 설정 줄 끝 주석
- AI가 제안한 것: `password_file /mosquitto/data/passwd  # 설명` 처럼 설정 줄 끝에 주석을 단 mosquitto.conf.
- 무엇이 틀렸나: Mosquitto는 줄 끝 주석을 지원하지 않아서 주석까지 파일 이름으로 읽었다. `Unable to open pwfile ".../passwd  # 컨테이너 ..."` 오류가 나고 브로커가 재시작을 반복했다.
- 어떻게 발견했나: 로컬 Docker로 실제로 띄웠더니 `docker compose ps`에 Restarting이 보였고, `docker compose logs`로 원인을 찾았다.
- 수정 내용: 주석을 모두 별도 줄로 옮기고 파일 맨 위에 주의 문구를 넣었다. 비밀번호 파일 권한 경고도 함께 고쳤다(0700).
- 배운 점: 설정 파일은 문법 검사기가 없는 경우가 많아서 실제로 띄워 보는 것이 사실상 유일한 검증이다.

### 사례 3: 복제본 생성이 멈춤
- AI가 제안한 것: `pg_basebackup -R -X stream`으로 복제본 생성.
- 무엇이 틀렸나: 주 DB가 다음 체크포인트를 기다리느라 "waiting for checkpoint"에서 오래 멈췄다.
- 어떻게 발견했나: 로컬에서 복제 컨테이너를 띄워 로그를 확인했다.
- 수정 내용: `-c fast` 옵션을 추가했다. 수 초 안에 streaming 상태가 되는 것을 `pg_stat_replication`으로 확인했다.

### 사례 4: 폐기 예정 자원 사용
- `cloudstack_network_acl_rule`을 썼다가 validate 경고("deprecated, use cloudstack_network_acl_ruleset")를 보고 교체했다. 이후 provider 버전을 0.5.x로 고정하면서(사례 5) 0.5가 지원하는 `cloudstack_network_acl_rule`로 다시 돌아갔다. 버전에 따라 "권장"이 반대로 바뀔 수 있다는 것을 알게 됐다.

### 사례 5: 최신 provider 0.7.0이 학생 계정에서 crash
- AI가 제안한 것: 최신 버전 `cloudstack/cloudstack ~> 0.7.0`.
- 무엇이 틀렸나: 실제 apply에서 LB 규칙을 만들다가 `Plugin did not respond`, `panic: invalid memory address or nil pointer dereference` (`resource_cloudstack_loadbalancer_rule.go:274`)로 provider가 죽었다. 같은 코드를 mock 테스트와 validate는 모두 통과했다.
- 어떻게 발견했나: 오류 원문을 붙여 넣고 provider 소스의 해당 줄을 같이 봤다. 0.7.0의 LB 규칙 Read가 오토스케일 API(`listAutoScaleVmGroups`)를 부르는데 학생 계정은 이 API가 막혀 있어 결과가 nil이었다.
- 수정 내용: 반쯤 만들어진 자원을 먼저 destroy 하고, 강의 자료 기준인 `~> 0.5.0`으로 고정했다. ACL은 0.5 문법(`ports` 목록)으로, LB 규칙의 `cidrlist`는 빼서 맞췄다. 재apply에서 24개가 1분 18초에 만들어졌다.
- 배운 점: "최신 버전"이 내 환경에서 가장 안전한 버전은 아니다. 수업에서 검증된 버전이 있으면 그걸 먼저 쓰는 게 낫다.

### 사례 6: affinity group과 VPN 대역 가정
- AI가 제안한 것: 브로커와 DB를 다른 호스트에 두려고 anti-affinity 그룹을 만들고, 관리 포트 허용 대역은 내 VPN 주소 대역(10.8.0.0/16)만 넣었다.
- 무엇이 틀렸나: 학생 계정은 affinity group API 자체가 막혀 있었다(`The API [listAffinityGroups] does not exist or is not available for the account`). 또 학교 VPN이 클라우드로 나갈 때 출발지를 10.0.x.x로 바꿔서(NAT) SSH가 `Connection timed out`으로 막혔다.
- 어떻게 발견했나: apply 오류 원문과, 내 VPN 주소가 허용 대역 안인데도 접속이 안 되는 상황을 보고 NAT를 의심했다.
- 수정 내용: `enable_anti_affinity` 변수(기본 false)를 만들고 이미 생긴 그룹은 `terraform state rm`으로 뺐다. 허용 대역에 `10.0.0.0/16`을 추가했다.

### 사례 7: loadgen VM MTU 1500을 놓침
- AI가 제안한 것: 배포 스크립트에서 브로커, DB, 모니터링 VM만 MTU 1400으로 맞추고, 나중에 추가한 loadgen VM은 빠뜨렸다.
- 무엇이 틀렸나: S1 첫 시도에서 브로커를 끄자 재접속 후 전송이 아예 멈추고(acked 0, unacked 27만) DB 유실이 31.5%가 됐다. 밀린 메시지를 한꺼번에 보낼 때 1500바이트 패킷이 학교 클라우드 경로에서 말없이 버려진 것이다.
- 어떻게 발견했나: AI는 처음에 시뮬레이터 재전송 로직을 의심했다. 같은 상황을 MTU 문제가 없는 로컬 환경에서 재현했을 때 정상 회복해서, 그다음 loadgen의 MTU를 확인했고 1500이었다.
- 수정 내용: `deploy.sh loadgen`에도 MTU 1400 설정을 넣고 S1을 다시 했다. 첫 시도는 무효로 기록했다(evidence/S1_A1_*).
- 배운 점: 새 VM을 추가하면 기존 VM에 했던 설정이 다 들어갔는지 점검 목록으로 확인해야 한다.

### 사례 8: CloudStack egress에도 기본 거부가 있다고 가정
- AI가 제안한 것: `restrict_egress = true`면 app, data 티어의 egress 허용 규칙을 DB, DNS, NTP만 남기도록 했다. 나머지는 ingress처럼 목록 끝의 기본 거부로 막힌다고 가정했다.
- 무엇이 틀렸나: S4에서 apply 후에도 broker-1에서 모의 C2 전송과 인터넷 접속(1.1.1.1:443, google 200 응답)이 그대로 됐다. CloudStack ACL의 기본 거부는 egress에는 적용되지 않았다.
- 어떻게 발견했나: 차단 후 `fake_exfil.sh`가 계속 SENT를 찍는 것을 보고, broker-1에서 바깥 주소로 직접 접속해 확인했다.
- 수정 내용: app, data 티어에 "전부 거부" 규칙(`egress_deny`)을 허용 규칙 뒤에 만들어지게(`depends_on`) 추가했다. 2차 apply 후 23:57:34부터 FAILED가 됐고 DB 저장은 정상이었다. `terraform test`에 거부 규칙 검사도 넣었다.
- 배운 점: mock 테스트는 내가 기대한 규칙이 코드에 있는지만 본다. 규칙이 실제로 트래픽을 막는지는 실제로 보내 봐야 안다.

### 사례 9: 경보가 30초만 울림
- AI가 제안한 것: 브로커 접속 수 급증 경보(BrokerClientsSpike)의 처음 식은 S1 때 부하를 시작하는 것만으로도 울렸다(10분 전 접속 수 0에서 50). 그래서 기준선이 일정 수 이상일 때만 울리게 고쳤는데, 이때 기준선을 "1분 전까지 5분 동안의 최댓값"으로 잡았다.
- 무엇이 틀렸나: 접속 수가 22에서 42로 늘자 경보가 23:21:15에 울렸지만, 1분 뒤 늘어난 값이 기준선 안으로 들어가 23:21:45에 꺼졌다. 내가 화면을 열었을 때는 이미 꺼져 있었다.
- 어떻게 발견했나: Prometheus의 ALERTS 기록을 직접 조회해 firing이 30초뿐이었던 것을 확인했다.
- 수정 내용: 기준선을 `offset 5m`으로 옮기고, `promtool test rules`로 부하 시작과 S1에는 안 울리고 S4에는 약 5분 울리는 것을 확인했다.

### 사례 10: 백업을 데이터와 같은 디스크에 48개 보관, 교체 스크립트가 조용히 멈춤
- AI가 제안한 것: 5분 백업을 48개(4시간) 보관하고 저장 위치는 데이터와 같은 `/srv/pgdata` 디스크(10GB)로 했다. 비밀번호 교체 스크립트는 `set -o pipefail` 아래에서 `tr ... | head -c 32`로 무작위 문자열을 만들었다.
- 무엇이 틀렸나: S4 중 23:22에 디스크가 100%가 되어 주 DB가 `PANIC: No space left on device`로 멈췄다. 백업이 5.1GB를 차지하고 있었다. 교체 스크립트는 `head`가 먼저 끝나면서 `tr`이 SIGPIPE로 종료됐고, pipefail 때문에 아무 메시지 없이 스크립트 전체가 멈췄다.
- 어떻게 발견했나: Grafana에서 저장이 멈춘 것을 보고 DB 로그와 `df`를 확인했다. 스크립트는 출력 없이 끝나서 명령을 한 줄씩 따로 실행해 보고 멈춘 곳을 찾았다.
- 수정 내용: 백업 보관을 6개로 줄이고(`BACKUP_KEEP`) 오래된 백업을 지워 23:28:25에 복구했다. 스크립트에는 `|| true`와 길이 검사를 넣었다. 둘 다 로컬 리허설에서는 실행 시간이 짧아서 드러나지 않았다.

## 5. 회고
AI 덕분에 Terraform, 앱, 설정, 스크립트 초안을 하루 이틀 만에 갖출 수 있었고, 오류 메시지를 붙여 넣으면 원인 후보를 빠르게 좁혀 줘서 혼자 했으면 훨씬 오래 걸렸을 것이다.

하지만 시간이 오히려 많이 든 곳도 있었다. AI가 확인하지 않은 가정을 그럴듯한 코드로 만들어 둔 경우(OpenStack, 최신 provider, egress 기본 거부)는 validate와 mock 테스트를 모두 통과해서 실제 클라우드에 올리기 전까지 몰랐다. 장애 원인도 처음 추측이 틀린 경우가 있어서(MTU를 시뮬레이터 문제로 봄), 결국 내가 그래프와 로그를 보고 비교 실험을 해야 했다.

다음에는 클라우드 종류, 계정 권한, 네트워크(MTU, NAT)처럼 환경에 달린 가정을 코드를 쓰기 전에 작은 시험으로 먼저 확인하고, AI에는 그 결과를 조건으로 넘기겠다. 그리고 "막혔다", "울렸다"처럼 동작을 확인하는 시험을 통과 조건에 넣겠다.
