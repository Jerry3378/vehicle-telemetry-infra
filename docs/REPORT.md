# FleetPulse 차량 텔레메트리 수집 인프라 설계 및 구축 최종 보고서

- 과목: 인프라 설계 및 구축 (2026학년도 2학기)
- 학번 / 이름: (제출 시 기입)
- 제출일:
- 저장소: (공개 GitHub 주소, 선택)

> 작성 메모 (제출 전 삭제): 본문 10~30쪽 권장(캡처·부록 제외). PDF와 내용이 같아야 하며 다르면 PDF 기준 평가.
> 각 절 끝의 [평가 ○○] 표시는 안내서 6장 세부 기준과의 대응입니다. 근거(수치·캡처·코드) 없는 설명은 미충족 처리됩니다.
> `( )`는 실제 측정 후 채울 칸입니다. 설계 설명은 코드와 일치하도록 미리 작성해 두었습니다.

## 목차
1. 서비스 소개와 요구사항
2. 아키텍처 설계
3. 워크플로우
4. Terraform 구성과 재현
5. 보안과 DevSecOps
6. 검증과 측정 결과
7. 시나리오 대응
8. AI 활용
9. 비용과 상용화 검토
10. 회고
- 부록 A. 가정 목록 / B. 캡처 목록 / C. 참고 자료

---

## 1. 서비스 소개와 요구사항  [평가 ① 8점]
### 1.1 문제와 고객·타깃 (2)
- **고객**: 차량 수백~수천 대를 운영하는 중소 운영사(렌터카, 배송, 셔틀). 대형 완성차 커넥티드카 플랫폼을 쓰기엔 비싸고, 차량에 붙인 텔레매틱스 단말(TCU)의 데이터를 직접 모으고 싶은 곳.
- **문제**: 차량의 속도·위치·배터리 전압·냉각수 온도·고장 코드(DTC)를 실시간으로 모아야 과열·방전 같은 이상을 빨리 알 수 있다. 단말은 통신이 자주 끊기고, 서버 한 대가 죽으면 그동안의 데이터가 사라지는 것이 가장 큰 불만이다.
- **서비스 기능**: (1) MQTT로 차량 상태 수집·저장, (2) 차량별 최신 상태 조회 API, (3) 처리량·지연 대시보드.
- 임베디드 관점: ECU/MCU가 CAN 신호를 모아 TCU가 MQTT로 올리는 흐름의 **서버 쪽**을 만든다. 실제 차량 대신 시뮬레이터(`app/simulator`)가 같은 형식의 메시지를 만든다.

### 1.2 우선순위 1·2와 수치 목표 (3)
| 우선순위 | 항목 | SLI | 목표(SLO) |
|---|---|---|---|
| 1 | 성능·확장 | 수집 지연 = DB 커밋 시각 − 차량 측정 시각 (p95) | 1,000 msg/s에서 ≤ 2초 |
| 1 | 성능·확장 | 조회 API 응답 시간 (p95), 에러율 | 50 RPS에서 ≤ 300ms, < 1% |
| 1 | 성능·확장 | 유실 = 보낸 seq 중 DB에 없는 비율 | 정상 0건, 장애 중 < 0.1% |
| 2 | 가용성 | 수집 가용성 (5분 단위 수집기 1대 이상 정상 비율) | 월 99.9% (30일 43분) |
| 2 | 가용성 | 브로커 장애 시 장치 재접속 시간 | ≤ 10초 |
| 2 | 가용성 | RPO / RTO | 5분 / 30분 |

### 1.3 우선순위 트레이드오프 (얻은 것 / 양보한 것)
- **얻은 것**: 브로커를 서로 독립된 2대로 두고 장치가 아무 쪽에나 붙게 해, 수평 확장(브로커 추가)과 장애 격리가 쉽다.
- **양보한 것**: 브로커 간 세션 공유가 없어, 장애 시 장치가 다시 접속해야 하고 그 사이 지연이 늘어난다(유실은 QoS1 재전송으로 막음). 메시지 순서는 차량 단위 seq로만 보장.
- **보안·비용은 3·4순위**: TLS(mTLS)는 VPN 안에서만 접속한다는 가정으로 뒤로 미뤘고(9.3 위험), 비용은 학교 할당량 안에서 VM 4~6대로 제한.

### 1.4 규모 가정과 산정 근거 (3)
| 항목 | 값 | 근거 |
|---|---|---|
| 차량 수 | 1,000대 (목표), 확장 시 5,000대 | 중소 운영사 1곳 |
| 전송 주기 | 1초 1건 | 일반 텔레매틱스 단말 주기 |
| 피크 수집량 | 1,000 msg/s (확장 시 5,000) | 1,000 × 1Hz |
| 메시지 크기 | 약 155바이트(JSON 본문, MQTT 헤더 제외) | 시뮬레이터 실측 154B |
| 네트워크 | 약 0.2MB/s ≈ 1.6Mbps (헤더 포함 여유) | 1,000 × 약 200B |
| DB 증가량 | 약 300바이트/행 × 8,640만 행/일 ≈ 26GB/일 | 행 + 인덱스 추정 → 운영 시 보존 기간·파티셔닝 필요(9.3) |
| 조회 | 50 RPS | 관제 화면 50개가 1초마다 갱신 |
| 필요 브로커 수 | 2대(+1 여유) | 로컬 리허설에서 1대가 2,000 msg/s 처리 → 1대 장애에도 1,000 msg/s를 버티는 N+1 |

### 1.5 기능·인프라·보안 요구사항 도출
| 요구 | 설계 반영 |
|---|---|
| 장치 통신이 끊겨도 데이터 유실 없음 | QoS1, 장치 측 재전송, DB 기본 키로 중복 제거 |
| 서버 1대 장애에도 수집 계속 | 브로커 2대 + LB + host anti-affinity |
| 장치·관리 경로 분리 | 공인 IP 2개(LB용·관리용), 티어별 ACL |
| 장치 인증과 최소 권한 | 익명 금지, 계정별 토픽 ACL (장치=쓰기, 수집기=읽기) |
| 데이터 보존과 복구 | 별도 데이터 디스크, 5분 주기 백업, 스트리밍 복제(선택) |

## 2. 아키텍처 설계  [평가 ② 20점]
### 2.1 전체 구성도 (구현과 일치) (4)
(docs/images/architecture.png 삽입. README의 텍스트 구성도 참고)

| 구성 요소 | 위치 | 구현 파일 |
|---|---|---|
| VPC + 티어 3개(app/data/mgmt) + Network ACL | CloudStack VPC | terraform/network.tf |
| broker-1, broker-2 (Mosquitto + collector) | app 티어 | terraform/compute.tf, config/broker |
| db (PostgreSQL + 백업), db-replica(선택) | data 티어 | compute.tf, config/db, config/db-replica |
| monitoring (Prometheus, Grafana, 배스천), loadgen(선택) | mgmt 티어 | compute.tf, config/monitoring, config/loadgen |
| LB 규칙(1883, 8080), 관리 포트포워딩(22, 3000) | VPC 가상 라우터 | terraform/lb.tf |

### 2.2 이중화와 SPOF 제거 (5)
| 구성 요소 | SPOF 여부 | 제거 방법 | 남은 위험 |
|---|---|---|---|
| MQTT 브로커 + 수집기 | 제거 | 2대 + LB, host anti-affinity, 독립 구조(공유 상태 없음) | 장애 시 해당 연결은 재접속 필요(S1에서 측정) |
| 로드 밸런서 | 부분 | CloudStack VPC 가상 라우터(플랫폼 관리, 재시작 시 자동 복구) | 라우터 장애는 플랫폼 의존. Redundant VPC offering이 있으면 사용 |
| DB | 부분 | 별도 데이터 디스크 + 5분 백업 + 스트리밍 복제, 수집기 DSN에 두 호스트(`target_session_attrs=read-write`) | 승격은 수동(`pg_promote()`), 그동안 수집기는 메모리 버퍼로 버팀 |
| 모니터링·배스천 | 남음 | 서비스 경로가 아님(수집에 영향 없음) | 장애 시 관측·관리 불가 → 콘솔 접속으로 대체 |
| 호스트 | 완화 | 브로커·DB를 다른 물리 호스트에 배치 | 호스트가 1대뿐이면 non-strict로 완화(부록 A3) |

### 2.3 부하 분산·확장·캐시 (5)
- **부하 분산**: LB 알고리즘 `leastconn`. MQTT는 연결이 오래 유지되므로 요청 수가 아닌 연결 수 기준이 고르게 분산된다.
- **수평 확장**: `broker_count` 변수(2~4)만 바꾸면 VM, LB 멤버, Prometheus 대상이 함께 늘어난다. 브로커끼리 상태를 공유하지 않아 선형 확장이 가능하다.
- **쓰기 최적화(버퍼·배치)**: 수집기가 메시지를 메모리 대기열에 모아 최대 500건/200ms 단위로 배치 INSERT. DB 왕복 횟수를 줄이는 쓰기 측 캐시 역할이며 DB 장애 시 버퍼가 된다.
- **읽기**: 조회 API는 `(vehicle_id, ts DESC)` 인덱스로 최신 1건만 읽는다. ( 측정 후 필요하면 수집기에 차량별 최신값 메모리 캐시 추가 → 6.1 개선 전후 비교 )
- **브로커 측 버퍼**: 수집기는 고정 client id + clean_session=false라, 수집기가 재시작되는 동안 브로커가 메시지를 보관(persistence)한다.

### 2.4 네트워크와 접근 경로 분리 (3)
| 출발 → 도착 | 포트 | 허용 근거 (ACL) |
|---|---|---|
| 장치(VPN 대역) → LB 공인 IP → app | 1883, 8080 | app ingress 10·20 (client_cidr_blocks) |
| app → data | 5432 | data ingress 10 (app 대역만) |
| 관리자(VPN) → 관리 공인 IP → monitoring | 22, 3000 | mgmt ingress 10·20 (admin_cidr_blocks) |
| monitoring → app·data | 22, 9100, 9187, 8080 | app·data ingress 30·40 (mgmt 대역만) |
| 장치 → data, app → mgmt | 없음 | 규칙 없음(기본 거부) |
| app·data → 인터넷 | S4 이후 차단 | restrict_egress=true: DB·DNS·NTP만 |
Prometheus(9090)는 외부에 열지 않고 SSH 터널로만 본다.

### 2.5 대안 비교와 트레이드오프 (3)
| 결정 | 대안 A | 대안 B | 선택과 이유 |
|---|---|---|---|
| 워크로드 | Kubernetes (CloudStack CKS) | VM + Docker Compose | **B**. 2주 일정·할당량(vCPU 8)에서 컨트롤 플레인 비용이 큼. 대신 Compose로 재현성 확보 |
| LB | HAProxy VM 직접 운영 | VPC 가상 라우터 LB 규칙 | **B**. VM 1대(vCPU·스토리지) 절약, Terraform 자원으로 관리. 대가: 헬스 체크 세부 조정 불가 → S1에서 실측 |
| 브로커 이중화 | 브로커 브리지/클러스터(공유 세션) | 독립 브로커 + 브로커별 수집기 | **B**. 중복 저장·순환 위험이 없고 단순. 대가: 장애 시 재접속 필요 |
| 시계열 저장 | TimescaleDB, InfluxDB | PostgreSQL 일반 테이블 | **B**. 익숙하고 복제·백업 도구가 성숙. 운영 규모에선 파티셔닝 필요(9.3) |
| 장치 인증 | 장치별 인증서(mTLS) | 비밀번호 + 토픽 ACL | **B**(현재). S4에서 공유 계정의 한계를 확인 → 개선안으로 장치별 계정·mTLS |
| 네트워크 | 격리 네트워크 1개 | VPC + 티어 3개 + ACL | **B**. 계층 분리와 egress 제어(S4)를 코드로 표현 |

## 3. 워크플로우
### 3.1 요청 처리 흐름
1. 차량(시뮬레이터)이 `vehicles/<id>/telemetry`로 JSON을 QoS1 publish → LB 공인 IP:1883.
2. 가상 라우터 LB가 연결 수가 적은 브로커로 TCP 연결을 넘김.
3. Mosquitto가 계정·토픽 ACL 확인 후 PUBACK. 같은 VM의 수집기가 구독으로 받음.
4. 수집기가 200ms/500건 단위 배치 INSERT(중복은 무시) → 커밋 시각과 차량 측정 시각 차이를 지연 지표로 기록.
5. 조회: 클라이언트 → LB:8080 → 수집기 HTTP API → DB 최신 1건.

### 3.2 배포 흐름 (plan 확인 → apply, CI 자동 점검)
`git push` → GitHub Actions(fmt, validate, terraform test, tflint, checkov, conftest verify, gitleaks) → VPN에 연결한 본인 PC에서 `terraform plan` 확인 → `conftest test plan.json` → `terraform apply` → `scripts/deploy.sh`(VM별 Compose 기동) → `deploy.sh check`로 헬스 확인.

### 3.3 시나리오 대응 흐름 (탐지 → 판단 → 조치 → 복구 확인)
Prometheus 경보(CollectorDown, IngestLatencyP95High, BrokerClientsSpike) 또는 CI(gitleaks) → Grafana로 영향 범위 확인 → 조치(장애 VM 재기동 / 비밀번호 교체 / egress 차단을 Terraform으로) → 시뮬레이터 요약·`check_loss.sql`로 복구와 유실 확인 → 포스트모템.

## 4. Terraform 구성과 재현  [평가 ③ 12점]
### 4.1 서비스 동작 증거 (4)
(evidence/4.1_service_working.png: 대시보드 + API 응답)

### 4.2 코드 구성 (파일별 역할, 변수·출력 분리)
| 파일 | 역할 |
|---|---|
| versions.tf / providers.tf | provider `cloudstack/cloudstack ~> 0.7.0`, 자격 증명은 환경 변수 |
| variables.tf | 모든 값(zone, template, offering, CIDR, 개수, egress 정책) 변수화 + validation |
| main.tf | 공통 태그(Project, Environment, Owner, ManagedBy) |
| network.tf | VPC, 티어 3개, ACL 리스트·규칙셋 |
| compute.tf | SSH 키, anti-affinity 그룹, VM(for_each, 고정 사설 IP), DB 데이터 디스크 |
| lb.tf | 공인 IP 2개, LB 규칙 2개, 관리 포트포워딩 |
| outputs.tf | 공인 IP, 사설 IP, Grafana 주소, deploy_env(배포 스크립트 입력) |
| tests/config.tftest.hcl | mock provider로 프로필별 VM 수, 고정 IP, 태그, LB 멤버, egress 차단, 잘못된 입력 거부 검사 |
| terraform.tfvars.example | 증설 전(프로필 A)·후(프로필 B) 예시 |

### 4.3 fmt·validate 통과 (3)
(evidence/4.3_fmt_validate_test.png)

### 4.4 destroy 후 재생성 (5)
| 항목 | 값 |
|---|---|
| destroy 소요 | ( )분 |
| apply 소요 | ( )분 |
| 재배포(deploy.sh all) 소요 | ( )분 |
| 재생성 후 헬스 체크 | ( ) |
VM은 `expunge = true`라 destroy 직후 볼륨·스토리지 한도가 반환되어 바로 다시 만들 수 있다.

### 4.5 Terraform 외 자원 (provider 미지원 시에만, 자원 이름과 사유)
- 없음. VM 안의 소프트웨어(Docker, 컨테이너)는 인프라 자원이 아니므로 `scripts/deploy.sh`로 배포한다.
- 콘솔에서 한 일: API 키 발급, S1 장애 주입(VM Stop) — 모두 자원 생성이 아님.

### 4.6 실행 환경 (Solid Cloud VPN, 자격 증명 주입 방식)
- Solid Cloud = Apache CloudStack. VPN 연결 후 본인 PC에서 plan/apply.
- `CLOUDSTACK_API_URL/API_KEY/SECRET_KEY`를 `cloudstack.env`(.gitignore)에서 `source`. tfvars에는 키를 넣지 않는다.

## 5. 보안과 DevSecOps  [평가 ⑤ 10점]
### 5.1 접근 제어·최소 권한·네트워크 분리 (3)
- 네트워크: 2.4의 티어별 ACL. 관리 포트는 VPN 대역만, 0.0.0.0/0 금지(변수 validation + 정책).
- 인스턴스 접속: SSH 키만, 내부 VM은 배스천 경유(`ssh -J`).
- 애플리케이션: Mosquitto 익명 금지, 계정별 토픽 ACL(장치는 `vehicles/+/telemetry` 쓰기만, 수집기는 읽기만), 수집기·시뮬레이터 컨테이너는 비root 사용자.
- 비밀번호: `scripts/gen-secrets.sh`가 무작위 생성해 `config/.env`(커밋 금지)에만 저장.

### 5.2 Terraform 정적 분석과 조치 (3)
| 도구 | 검사 ID | 심각도 | 내용 | 조치 / 미조치 사유 |
|---|---|---|---|---|
| terraform validate | – | 경고 | `cloudstack_network_acl_rule` 폐기 예정 | `cloudstack_network_acl_ruleset`으로 교체 |
| tflint | recommended + 문서화 규칙 | – | 0건 | – |
| Checkov | 기본 검사 | – | CloudStack 기본 검사 없음 | 사용자 정의 정책 3개로 대체 (5.3) |
| Checkov | CKV2_CUSTOM_1~3 | – | 4 passed, 0 failed | – |
| Trivy | – | – | CloudStack 미지원 | 미사용(사유) |

### 5.3 Policy as Code / 파이프라인 (2)
- Conftest 규칙 4개: 관리 포트 0.0.0.0/0 금지(포트 범위·전체 프로토콜 포함), 필수 태그, offering 허용 목록, LB 멤버 2대 이상.
- 규칙 자체 시험: `conftest verify` 9건(일부러 어긴 입력 6건이 거부되고 정상 입력 3건이 통과) 모두 통과.
- CI: push마다 fmt, validate, terraform test, tflint, checkov, conftest verify, gitleaks 자동 실행. apply는 사람이 plan 확인 후.
(evidence/5.2_ci.png, 5.3_policy_deny.png)

### 5.4 시크릿 관리와 라이선스 정리 (2)
- .gitignore: tfvars, tfstate, `cloudstack.env`, `config/.env`, `config/inventory.env`, 키 파일. 제출 전 `scripts/presubmit-check.sh` + gitleaks.
- `.gitleaks.toml`: S4 연습용 가짜 값 파일만 예외 처리.
- THIRD_PARTY.md에 사용 오픈소스 이름·버전·라이선스·출처 정리(Grafana·k6 AGPL: 수정·재배포 없이 도구로만 사용).

## 6. 검증과 측정 결과  [평가 ④ 15점]
### 6.1 부하 테스트와 병목 분석 (5)
도구: `app/simulator`(MQTT, QoS1), k6(API). 절차: tests/load/README.md.
| 단계 | 목표 부하 | 실제 처리량 | 수집 p95 | 유실 | 브로커 CPU | DB CPU | 병목 |
|---|---|---|---|---|---|---|---|
| 기준 | 200 msg/s | ( ) | ( ) | ( ) | ( ) | ( ) | |
| 목표 | 1,000 msg/s | ( ) | ( ) | ( ) | ( ) | ( ) | |
| 피크 | ( ) msg/s | ( ) | ( ) | ( ) | ( ) | ( ) | ( ) |
| 개선 후 | ( ) | ( ) | ( ) | ( ) | ( ) | ( ) | |
| API | 50 RPS | ( ) | p95 ( )ms | 에러 ( )% | | | |
참고: 로컬 리허설(같은 코드, 한 PC)에서 2,000 msg/s 30초 유실 0.

### 6.2 장애 주입과 페일오버 측정 (4)
S1 결과 요약(7.1): 재접속 최대 ( )초, 유실 ( )건, 탐지 ( )초. DB 페일오버(복제본 승격) 시 수집 중단 ( )초.

### 6.3 SLI·SLO 정의와 달성 여부 (3)
| SLI | SLO | 측정값 | 달성 |
|---|---|---|---|
| 수집 지연 p95 | ≤ 2초 | ( ) | |
| API p95 | ≤ 300ms | ( ) | |
| 유실률 | 0 (장애 중 < 0.1%) | ( ) | |
| 재접속 시간 | ≤ 10초 | ( ) | |
| 가용성 (측정 기간 중 `up{job="collector"}` 1대 이상 비율) | 99.9% | ( ) | |

### 6.4 백업·복구와 RPO·RTO 측정 (3)
- 백업: `backup` 컨테이너가 5분마다 `pg_dump -Fc`, 48개 보관 → RPO ≤ 5분(복제 사용 시 수 초).
- 복구 시험: 최신 덤프를 새 DB에 `pg_restore`, 소요 시간 = RTO. | RPO ( )분 | RTO ( )분 | 복구 후 행 수 일치 ( ) |

## 7. 시나리오 대응  [평가 ⑧ 20점]
> 상세 기록: scenarios/S1_장애.md, scenarios/S4_보안사고.md
### 7.1 시나리오 1: S1 장애 — 부하 중 브로커 VM 1대 정지
- 상황 설정과 대응 목표 (4): 1,000 msg/s 중 broker-1 Force stop. 목표: 재접속 ≤ 10초, 유실 0, 탐지 ≤ 30초.
- 분 단위 타임라인과 증거 (6): ( )
- 조치와 설계 변경, 전후 수치 비교 (6): keepalive 60 → 5초, LB leastconn, (증설 후) broker_count 3. 전후 표 ( )
- 포스트모템 (4): ( )

### 7.2 시나리오 2: S4 보안 사고 — 장치 비밀번호 유출과 비정상 외부 통신
- 상황 설정과 대응 목표 (4): 가짜 비밀번호 유출 → 악용 접속, broker-1에서 모의 외부 전송. 목표: 10분 내 차단, 교체 후 유출 계정 접속 0.
- 분 단위 타임라인과 증거 (6): ( )
- 조치와 설계 변경 (Terraform: `restrict_egress = true`로 app·data 티어 egress 차단), 전후 수치 (6): ( )
- 포스트모템 (4): ( )

## 8. AI 활용  [평가 ⑥ 8점]
### 8.1 활용 범위와 사전 설계·지침 (2)
CLAUDE.md(금지 사항·통과 조건·설계 원칙)를 먼저 두고, 요구사항·시나리오 문서를 정한 뒤 코드 초안을 맡겼다. apply/destroy는 사람만 실행.
### 8.2 AI 결과를 확인한 방법 (3)
provider 스키마 대조, validate·terraform test·tflint·checkov·conftest verify, 로컬 Docker 실제 실행(처리량·장애·DB 정지·복제·백업), 실제 클라우드 plan 확인.
### 8.3 AI가 틀린 사례 분석 (2건 이상) (3)
① 클라우드 종류 오판(OpenStack → 실제 CloudStack), ② Mosquitto 줄 끝 주석으로 브로커 기동 실패, ③ pg_basebackup 체크포인트 대기. 상세: ai-log.md

## 9. 비용과 상용화 검토  [평가 ⑦ 7점]
### 9.1 문제 선택과 차별점 (2)
대형 커넥티드카 플랫폼 대비, 중소 운영사가 자기 클라우드에 올릴 수 있는 작은 구성(VM 4~6대). 브로커를 독립으로 두는 단순한 이중화로 운영 부담을 줄이고, 시뮬레이터와 유실 검증 SQL을 함께 제공해 도입 전 성능 검증이 쉽다.
### 9.2 비용 구조: 월 비용, 사용자당 비용 (3)
(Solid Cloud는 무료이므로 같은 사양을 상용 클라우드 단가로 환산. 단가는 작성 시점 공식 가격표로 확인해 기입)
| 자원 | 사양 | 수량 | 월 비용 |
|---|---|---|---|
| 브로커 VM | 1~2 vCPU / 2~4GB | 2 | ( ) |
| DB VM | 2 vCPU / 4GB + 디스크 | 1~2 | ( ) |
| 모니터링 VM | 2 vCPU / 4GB | 1 | ( ) |
| 공인 IP / LB | – | 2 / 1 | ( ) |
| 합계 | | | ( ) |
차량당 월 비용 = 합계 ÷ 1,000대 = ( )원 (목표 ≤ 200원)
### 9.3 규모가 커질 때 바뀌는 점과 위험 요소 (2)
- 데이터: 1,000대면 하루 약 26GB → 시간 파티셔닝(일 단위)과 보존 기간(예: 원본 30일, 집계 1년), 또는 TimescaleDB 전환.
- 브로커: 5,000대 이상이면 `broker_count` 확장 + 장치별 계정 관리 자동화, 공유 세션이 필요하면 브로커 클러스터.
- 보안: 인터넷 경유 장치가 생기면 TLS·mTLS 필수(현재는 VPN 가정), 장치별 자격 증명 폐기 절차.
- 가용성: DB 자동 페일오버(Patroni 등), 다중 존.

## 10. 회고
( )

## 부록 A. 가정 목록
| ID | 가정 | 근거 | 확정 여부 |
|---|---|---|---|
| A1 | 클라우드: Solid Cloud = Apache CloudStack, provider cloudstack 0.7.0 | 2026-12-04 콘솔 대시보드 확인 (처음 OpenStack 가정은 틀림) | 확정 |
| A2 | compute offering 허용 목록 Small/Medium Instance | 할당량 상한. 실제 이름은 콘솔에서 확인 | 미확정 |
| A3 | 호스트가 2대 이상이라 host anti-affinity 가능, 아니면 non-strict | 이중화 최소 조건 | 미확정 |
| A4 | VPC offering·티어 network offering 기본 이름, LB 서비스 포함 | CloudStack 기본값 | 미확정 |
| A5 | 장치·시뮬레이터는 VPN 대역에서 접속 (client_cidr_blocks) | 실제 장치 없이 시뮬레이터로 부하 | 확정(설계) |
| A6 | 가상 라우터 ACL은 상태 추적(응답 트래픽 허용) | CloudStack VPC 라우터 동작 | apply 후 확인 |
| A7 | 배스천은 모니터링 VM과 겸용 | VM 한도 | 확정(설계) |
| A8 | 템플릿 기본 사용자 ubuntu, 루트 디스크 약 20GB | 스토리지 한도 계산 | 미확정 |
| A9 | 자원 한도: 증설 전 vCPU 8 / 16GiB / 120GB → 12/5 증설 인스턴스 24 / vCPU 24 / 48GiB / 볼륨 24 / 스토리지 360GiB | 대시보드 | 확정 |

## 부록 B. 캡처 목록
| 번호 | 파일 (evidence/) | 내용 | 마스킹 확인 |
|---|---|---|---|
| L1 | local-test/grafana_local_S1_rehearsal.png | 로컬 리허설: 브로커 정지 시 트래픽 이동 | IP 없음 |
| L2 | local-test/S1_local_broker_stop_simulator.log | 로컬 리허설: 재접속 2.03초, 유실 0 | IP 없음 |

## 부록 C. 참고 자료
THIRD_PARTY.md의 "참고한 자료" 참고.
