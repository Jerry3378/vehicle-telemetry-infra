# AI 활용 기록

> 평가: ⑥ AI 활용 8점 = 활용 범위와 방법·사전 설계/지침 (2) · AI 결과를 확인한 방법 (3) · AI가 틀린 사례 분석 2건 이상 (3)
> 키·비밀번호·실제 tfvars 값은 AI에 입력하지 않았음을 확인합니다. (대시보드 캡처를 줄 때 키·IP가 없는지 확인)

## 1. 사용한 도구와 방식
| 도구 | 용도 | 설정 (자동 실행·자동 승인 여부) |
|---|---|---|
| Claude (Claude Code, 프로젝트 스레드) | 요구사항 정리, 주제·시나리오 후보, Terraform·앱·설정 초안, 로컬 테스트, 가이드 작성 | AI는 apply/destroy 금지(CLAUDE.md). 실제 클라우드 적용은 본인이 plan 확인 후 실행 |

## 2. 사전 설계와 지침
- 작업 지침: [CLAUDE.md](CLAUDE.md) (금지 사항, 통과 조건 6개, 설계 원칙)
- 요구사항·설계를 먼저 정한 뒤 AI에 전달: 주제·목표 수치 문서, 시나리오 계획서(S1+S4), 과제 안내서 PDF
- 통과 조건을 코드로: `terraform test`(mock provider), `conftest verify`(정책 자체 시험), CI(.github/workflows)

## 3. 작업 기록
| 날짜 | 맡긴 일 | 결과 | 확인 방법 | 반영 여부 |
|---|---|---|---|---|
| 2026-11-24 | 과제 안내서 기준 저장소 뼈대 생성 (폴더 구조, variables/outputs 분리, .gitignore, 정적 분석·정책 설정) | 뼈대 생성 | fmt·validate·tflint 실행, .gitignore 대상 확인 | 반영 |
| 2026-11-24 | 주제 후보·목표 수치, S1+S4 시나리오 계획 | 차량 텔레메트리 수집으로 확정 | 안내서 배점표와 대조 | 반영 |
| 2026-12-04 | 대시보드 캡처로 자원 한도 판단, 증설 요청 문안 | vCPU 16·메모리 32GiB·볼륨 12·스토리지 240GiB 요청 | VM 수 × 사양 계산 직접 검산 | 반영 |
| 2026-12-04 | Terraform을 CloudStack용으로 재작성 (VPC·티어·ACL·LB·포트포워딩) | 7개 파일 | provider 0.7.0 스키마 덤프와 대조, validate, `terraform test` 4건, tflint, checkov, conftest verify 9건 | 반영 |
| 2026-12-04 | 수집기·시뮬레이터·Mosquitto·PostgreSQL·모니터링 설정 | app/, config/ | 로컬 Docker로 실제 실행: 2,000 msg/s 유실 0, 브로커 정지 시 재접속 2.03초, DB 정지 8초 유실 0, 복제·백업 동작, Grafana 패널 표시 | 반영 |
| 2026-12-04 | 배포 스크립트, S1/S4 절차, 실행 가이드 | scripts/, scenarios/, docs/GUIDE.md | bash -n, 타깃 생성 함수 단위 실행, promtool check config | 반영 |
| ( ) | (본인 실행 중 AI에 물어본 것 추가) | | | |

## 4. AI가 틀린 사례 (2건 이상)
### 사례 1: Solid Cloud를 OpenStack으로 잘못 가정
- **AI가 제안한 것**: Solid Cloud를 OpenStack 기반으로 추정하고 `openstack` provider로 네트워크·보안 그룹·Floating IP·Octavia LB 코드를 작성.
- **무엇이 틀렸나**: 실제 콘솔은 **Apache CloudStack**이었다(대시보드에 "CloudStack documentation", "Primary storage", "Service offerings" 메뉴). CloudStack에는 보안 그룹 대신 VPC Network ACL, Floating IP 대신 공인 IP + 포트포워딩/LB 규칙이 있어 코드 전체가 쓸 수 없었다.
- **어떻게 발견했나**: 콘솔 대시보드 캡처를 확인 (문서 확인). validate는 통과했기 때문에 문법 검사만으로는 발견할 수 없었다.
- **수정 내용**: `cloudstack/cloudstack ~> 0.7.0`으로 전면 교체. provider 스키마를 직접 덤프해 속성 이름을 대조하고, mock provider 테스트를 추가.
- **배운 점**: 가정(A1)을 "확인 필요"로 표시만 하고 넘어가면 안 된다. 클라우드 종류처럼 설계 전체를 좌우하는 가정은 코드 작성 전에 확인해야 한다.

### 사례 2: Mosquitto 설정 줄 끝 주석
- **AI가 제안한 것**: `password_file /mosquitto/data/passwd  # 설명` 처럼 설정 줄 끝에 주석을 단 mosquitto.conf.
- **무엇이 틀렸나**: Mosquitto는 줄 끝 주석을 지원하지 않아 주석까지 파일 이름으로 읽었다 → `Unable to open pwfile ".../passwd  # 컨테이너 ..."` 오류로 브로커가 재시작을 반복.
- **어떻게 발견했나**: 로컬 Docker로 실제 실행 → `docker compose ps`에서 Restarting, `docker compose logs`로 원인 확인.
- **수정 내용**: 주석을 모두 별도 줄로 옮기고 파일 맨 위에 주의 문구 추가. 비밀번호 파일 권한 경고도 함께 수정(0700).
- **배운 점**: 설정 파일은 문법 검사기가 없는 경우가 많아 "실제로 띄워 보기"가 유일한 검증이다.

### 사례 3 (추가): 복제본 생성이 멈춤
- **AI가 제안한 것**: `pg_basebackup -R -X stream`으로 복제본 생성.
- **무엇이 틀렸나**: 주 DB가 다음 체크포인트를 기다리느라 "waiting for checkpoint"에서 오래 멈췄다.
- **어떻게 발견했나**: 로컬에서 복제 컨테이너를 띄워 로그 확인.
- **수정 내용**: `-c fast` 옵션 추가 → 수 초 안에 streaming 상태 확인(`pg_stat_replication`).

### 사례 4 (추가): 폐기 예정 자원 사용
- `cloudstack_network_acl_rule`을 썼다가 validate 경고("deprecated, use cloudstack_network_acl_ruleset")로 발견해 교체.

## 5. 회고
(AI로 줄인 시간, 오히려 시간이 든 부분, 다음에 바꿀 방식 — 본인 경험으로 작성)
