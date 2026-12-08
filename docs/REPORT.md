# FleetPulse 차량 텔레메트리 수집 인프라 설계 및 구축 최종 보고서

- 과목: 인프라 설계 및 구축 (2026학년도 2학기)
- 학번 / 이름: 32221861 / 박재모
- 제출일: 2026-12-08
- 공개 저장소: https://github.com/Jerry3378/vehicle-telemetry-infra
- 클라우드: Solid Cloud (Apache CloudStack), Terraform provider `cloudstack/cloudstack ~> 0.5.0`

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
- 부록 A. 가정 목록
- 부록 B. 캡처 목록
- 부록 C. 참고 자료

본문의 수치는 모두 2026-12-06부터 12-08 사이에 Solid Cloud에서 직접 측정한 값이고, 근거 파일은 `evidence/` 폴더에 있다. 시각은 따로 적지 않으면 한국 시간(KST)이다.

---

## 1. 서비스 소개와 요구사항

### 1.1 문제와 고객

고객은 차량 수백에서 수천 대를 운영하는 중소 운영사(렌터카, 배송, 셔틀)로 정했다. 완성차 회사의 커넥티드카 플랫폼을 쓰기에는 비싸고, 차량에 붙인 텔레매틱스 단말(TCU)의 데이터를 직접 모으고 싶어 하는 곳이다.

이런 운영사는 차량의 속도, 위치, 배터리 전압, 냉각수 온도, 고장 코드(DTC)를 실시간으로 모아야 과열이나 방전 같은 이상을 빨리 알아챌 수 있다. 그런데 단말은 통신이 자주 끊기고, 수집 서버 한 대가 멈추면 그동안의 데이터가 사라진다는 것이 가장 큰 불만이다.

서비스 기능은 세 가지다.
1. MQTT로 차량 상태를 수집해 DB에 저장한다.
2. 차량별 최신 상태를 조회하는 HTTP API를 제공한다.
3. 처리량과 지연을 보여 주는 대시보드와 경보를 제공한다.

임베디드 쪽에서 보면 ECU가 CAN 신호를 모으고 TCU가 MQTT로 올리는 흐름의 서버 쪽을 만든 것이다. 실제 차량 대신 같은 형식의 메시지를 만드는 시뮬레이터(`app/simulator`)로 부하를 만들었다.

### 1.2 우선순위와 수치 목표

1순위는 성능과 확장, 2순위는 가용성으로 정했다. 차량이 늘어나는 만큼 수집량이 그대로 늘고, 수집이 멈추면 그동안의 이상 징후를 놓치기 때문이다.

| 우선순위 | 항목 | SLI | 목표 (SLO) |
|---|---|---|---|
| 1 | 성능, 확장 | 수집 지연 = DB 저장 시각 - 차량 측정 시각 (p95) | 1,000 msg/s에서 2초 이하 |
| 1 | 성능, 확장 | 조회 API 응답 시간 (p95), 에러율 | 50 RPS에서 300ms 이하, 1% 미만 |
| 1 | 성능, 확장 | 유실 = 보낸 seq 중 DB에 없는 비율 | 정상 0건, 장애 중 0.1% 미만 |
| 2 | 가용성 | 수집 가용성 (수집기 1대 이상 정상인 시간 비율) | 월 99.9% (30일 중 43분까지 중단 허용) |
| 2 | 가용성 | 브로커 장애 시 장치 재접속 시간 | 10초 이하 |
| 2 | 가용성 | RPO / RTO | 5분 / 30분 |

### 1.3 우선순위 사이의 트레이드오프

얻은 것은 확장과 장애 격리다. 브로커를 서로 독립된 2대로 두고 장치가 어느 쪽에 붙어도 되게 했다. 브로커를 늘리면 처리량이 그대로 늘고, 한 대가 멈춰도 다른 쪽 수집은 영향을 받지 않는다.

양보한 것은 장애 순간의 연속성이다. 브로커끼리 세션을 공유하지 않으므로 한 대가 멈추면 거기 붙어 있던 장치는 다시 접속해야 하고, 그 사이 지연이 늘어난다. 유실은 QoS1 재전송으로 막는 것을 기본으로 했다(실제로는 일부 유실이 있었고 7.1에서 원인을 분석했다).

보안과 비용은 3, 4순위로 두었다. MQTT 구간 암호화(TLS)는 장치가 학교 VPN 안에서만 접속한다는 가정으로 뒤로 미뤘고, 비용은 학교 할당량 안에서 VM 6대로 제한했다. 대신 S4 시나리오에서 장치 계정 유출과 외부 통신을 재현해 보안 쪽의 약점을 직접 확인했다.

### 1.4 규모 가정과 산정 근거

| 항목 | 값 | 근거 |
|---|---|---|
| 차량 수 | 1,000대 (확장 시 5,000대) | 중소 운영사 1곳 |
| 전송 주기 | 1초에 1건 | 일반 텔레매틱스 단말 주기 |
| 피크 수집량 | 1,000 msg/s (확장 시 5,000 msg/s) | 1,000대 x 1Hz |
| 메시지 크기 | 약 155바이트 (JSON 본문) | 시뮬레이터 실측 154B |
| 네트워크 | 약 0.2MB/s, 약 1.6Mbps | 1,000건 x 헤더 포함 약 200B |
| DB 증가량 | 하루 약 26GB | 행과 인덱스 약 300B x 8,640만 행 |
| 조회 | 50 RPS | 관제 화면 50개가 1초마다 갱신 |
| 브로커 수 | 2대 | 1대가 1,000 msg/s를 혼자 받아도 여유가 있어야 함(N+1). 실측 결과 브로커 1대 한계는 약 3,300 msg/s (6.1) |

### 1.5 요구사항 도출과 설계 반영

| 요구 | 설계 반영 |
|---|---|
| 통신이 끊겨도 데이터 유실 없음 | QoS1, 장치 쪽 재전송 대기열, DB 기본 키 (run_id, vehicle_id, seq)로 중복 제거 |
| 서버 1대 장애에도 수집 계속 | 브로커와 수집기를 묶은 노드 2대 + LB |
| 장치 경로와 관리 경로 분리 | 공인 IP 2개 (장치용 LB, 관리용), 티어별 Network ACL |
| 장치 인증과 최소 권한 | 익명 접속 금지, 계정별 토픽 ACL (장치는 쓰기만, 수집기는 읽기만) |
| 데이터 보존과 복구 | 별도 데이터 디스크, 5분 주기 백업, 스트리밍 복제 |
| 사고 시 외부 유출 차단 | app, data 티어의 인터넷 egress를 Terraform 변수 하나로 막을 수 있게 함 (S4) |

---

## 2. 아키텍처 설계

### 2.1 전체 구성도

```mermaid
flowchart TB
    dev["차량 1,000대<br/>(시뮬레이터)"]
    adm["관리자<br/>(학교 VPN)"]
    subgraph VR["VPC 가상 라우터"]
        lbip["LB 공인 IP<br/>1883 MQTT, 8080 API<br/>leastconn"]
        mgip["관리 공인 IP<br/>22 SSH, 3000 Grafana"]
    end
    subgraph APP["app 티어 10.10.1.0/24"]
        b1["broker-1 10.10.1.11<br/>Mosquitto + 수집기"]
        b2["broker-2 10.10.1.12<br/>Mosquitto + 수집기"]
    end
    subgraph DATA["data 티어 10.10.2.0/24"]
        db[("db 10.10.2.11<br/>PostgreSQL 16<br/>5분 백업, 데이터 디스크 10GB")]
        rep[("db-replica 10.10.2.12<br/>스트리밍 복제")]
    end
    subgraph MGMT["mgmt 티어 10.10.3.0/24"]
        mon["monitoring 10.10.3.11<br/>Prometheus, Grafana, 배스천"]
        lg["loadgen 10.10.3.12<br/>부하 발생기"]
    end
    dev --> lbip
    lg --> lbip
    lbip --> b1
    lbip --> b2
    adm --> mgip --> mon
    b1 -- "5432" --> db
    b2 -- "5432" --> db
    db -. "복제" .-> rep
    mon -. "지표 수집, SSH" .-> APP
    mon -. "지표 수집, SSH" .-> DATA
```

![VM 6대 실행 화면](../evidence/2.1_console_instances.png)
![VPC 티어 3개](../evidence/2.1_console_vpc_tiers.png)

| 구성 요소 | 위치 | 구현 파일 |
|---|---|---|
| VPC, 티어 3개, Network ACL | CloudStack VPC | terraform/network.tf |
| broker-1, broker-2 (Mosquitto + 수집기) | app 티어 | terraform/compute.tf, config/broker |
| db (PostgreSQL + 백업), db-replica | data 티어 | compute.tf, config/db, config/db-replica |
| monitoring (Prometheus, Grafana, 배스천), loadgen | mgmt 티어 | compute.tf, config/monitoring, config/loadgen |
| LB 규칙 2개(1883, 8080), 관리 포트포워딩(22, 3000) | VPC 가상 라우터 | terraform/lb.tf |

콘솔에서 본 VM 6대와 티어 3개의 사설 대역은 위 구성도와 같다. Terraform으로 만든 자원은 24개(VPC 1, 티어 3, ACL 리스트 3과 규칙 3, 공인 IP 2, LB 규칙 2, 포트포워딩 1, SSH 키 1, VM 6, 데이터 디스크 2)다. S4 이후에는 egress 거부 규칙 2개가 더해졌다.

### 2.2 이중화와 SPOF 제거

| 구성 요소 | SPOF 여부 | 제거 방법 | 남은 위험 (실측) |
|---|---|---|---|
| MQTT 브로커 + 수집기 | 제거 | 2대 + LB, 서로 상태를 공유하지 않는 독립 구조 | 장애 시 그쪽 연결은 재접속 필요. S1에서 절반의 차량이 15~65초 멈춤 |
| 로드 밸런서 | 부분 | CloudStack VPC 가상 라우터 (플랫폼이 관리) | 헬스 체크를 조정할 수 없어 꺼진 브로커를 바로 빼지 않음 (S1에서 확인) |
| DB | 부분 | 별도 데이터 디스크, 5분 백업, 스트리밍 복제, 수집기 접속 문자열에 두 호스트 지정 | 승격은 수동. 백업이 같은 디스크에 있어 디스크가 가득 차면 함께 멈춤 (S4 중 실제 발생) |
| 모니터링, 배스천 | 남음 | 수집 경로가 아니므로 멈춰도 수집은 계속됨 | 관측과 관리 접속이 끊기면 콘솔로 대신 접속 |
| 물리 호스트 | 남음 | anti-affinity 그룹으로 분산하려 했음 | 학생 계정은 affinity group API가 막혀 있어 끔 (`enable_anti_affinity = false`, 4.4) |

### 2.3 부하 분산, 확장, 캐시

- 부하 분산: LB 알고리즘은 `leastconn`이다. MQTT는 연결을 오래 유지하므로 요청 수보다 연결 수를 기준으로 나누는 편이 고르다. 실측에서 브로커별 연결 수가 25/25로 정확히 나뉘었다.
- 수평 확장: `broker_count` 변수(2~4)만 바꾸면 VM, LB 멤버, Prometheus 수집 대상이 함께 늘어난다. 브로커끼리 공유하는 상태가 없어서 처리량이 대수만큼 늘어나는 구조다. 6.1에서 브로커 1대 한계가 약 3,300 msg/s로 나왔으므로 5,000대 확장 때는 3대가 필요하다.
- 쓰기 버퍼와 배치: 수집기는 메시지를 메모리 대기열에 모아 최대 500건 또는 200ms 단위로 묶어 INSERT 한다. DB 왕복 횟수를 줄이는 쓰기 쪽 캐시이고, DB가 잠시 멈추면 버퍼 역할을 한다. S4 중 DB 디스크가 가득 찼을 때 이 대기열이 8만 건까지 쌓였다가 복구 후 한 번에 저장됐다.
- 읽기: 조회 API는 `(vehicle_id, ts DESC)` 인덱스로 최신 1건만 읽는다. 응답 시간은 6.1의 API 항목을 참고한다.
- 브로커 쪽 보관: 수집기는 고정 client id와 `clean_session=false`로 구독해서, 수집기 컨테이너가 재시작되는 동안에는 브로커가 메시지를 보관한다.

### 2.4 네트워크와 접근 경로 분리

| 출발 / 도착 | 포트 | 허용 근거 (Network ACL) |
|---|---|---|
| 장치(VPN 대역) / LB 공인 IP / app 티어 | 1883, 8080 | app ingress, `client_cidr_blocks`만 |
| app / data | 5432 | data ingress, app 대역만 |
| 관리자(VPN) / 관리 공인 IP / monitoring | 22, 3000 | mgmt ingress, `admin_cidr_blocks`만 |
| monitoring / app, data | 22, 9100, 9187, 8080 | app, data ingress, mgmt 대역만 |
| 장치 / data, app / mgmt | 없음 | 규칙 없음, ingress 기본 거부 |
| app, data / 인터넷 | S4 이후 차단 | `restrict_egress = true`: DB 5432, DNS 53, NTP 123만 허용하고 나머지 거부 |

Prometheus(9090)는 밖에 열지 않고 SSH 터널로만 봤다. 학교 VPN은 클라우드로 나갈 때 출발지를 10.0.x.x로 바꾸기(NAT) 때문에 허용 대역에 `10.8.0.0/16`과 `10.0.0.0/16`을 함께 넣었다(4.4).

### 2.5 대안 비교와 트레이드오프

| 결정 | 대안 A | 대안 B | 선택과 이유 |
|---|---|---|---|
| 워크로드 | Kubernetes (CloudStack CKS) | VM + Docker Compose | B. 2주 일정과 할당량에서 컨트롤 플레인 비용이 컸다. Compose 파일과 배포 스크립트로 재현성을 확보했다 |
| LB | HAProxy VM 직접 운영 | VPC 가상 라우터 LB 규칙 | B. VM 1대를 아끼고 Terraform 자원으로 관리할 수 있다. 대가는 헬스 체크를 조정할 수 없다는 것이고 S1에서 실제로 문제가 됐다 |
| 브로커 이중화 | 브로커 클러스터나 브리지 (세션 공유) | 독립 브로커 + 브로커별 수집기 | B. 중복 저장이나 순환 위험이 없고 단순하다. 대가는 장애 시 재접속이 필요하다는 것 |
| 시계열 저장 | TimescaleDB, InfluxDB | PostgreSQL 일반 테이블 | B. 복제와 백업 도구가 익숙하고 성숙하다. 운영 규모에서는 파티셔닝이 필요하다 (9.3) |
| 장치 인증 | 장치별 인증서 (mTLS) | 비밀번호 + 토픽 ACL | B (현재). S4에서 공유 계정이라 교체할 때 정상 장치까지 끊기는 한계를 확인했고, 개선안으로 장치별 계정과 mTLS를 적었다 |
| 네트워크 | 격리 네트워크 1개 | VPC + 티어 3개 + ACL | B. 계층을 나누고 egress 제어(S4)를 코드로 표현할 수 있다 |
| provider 버전 | 0.7.0 (최신) | 0.5.x (강의 자료 기준) | B. 0.7.0은 학생 계정에서 LB 규칙을 만들 때 crash 했다 (4.4, ai-log) |

---

## 3. 워크플로우

### 3.1 요청 처리 흐름

```mermaid
sequenceDiagram
    participant V as 차량(시뮬레이터)
    participant L as LB (가상 라우터)
    participant M as Mosquitto
    participant C as 수집기
    participant D as PostgreSQL
    participant U as 관제 화면
    V->>L: publish vehicles/id/telemetry (QoS1)
    L->>M: 연결 수가 적은 브로커로 전달 (leastconn)
    M->>M: 계정, 토픽 ACL 확인
    M-->>V: PUBACK
    M->>C: 구독으로 전달
    C->>C: 대기열에 모음 (200ms 또는 500건)
    C->>D: 배치 INSERT (중복 무시)
    C->>C: 저장 시각 - 측정 시각 = 수집 지연 지표
    U->>L: GET /api/vehicles/id/latest
    L->>C: 수집기 API (8080)
    C->>D: 최신 1건 조회
    D-->>U: 차량 최신 상태 JSON
```

1. 차량(시뮬레이터)이 `vehicles/<id>/telemetry` 토픽으로 JSON을 QoS1로 보낸다.
2. 가상 라우터 LB가 연결 수가 적은 브로커로 TCP 연결을 넘긴다.
3. Mosquitto가 계정과 토픽 ACL을 확인하고 PUBACK을 보낸다. 같은 VM의 수집기가 구독으로 받는다.
4. 수집기가 200ms 또는 500건 단위로 배치 INSERT 하고(중복은 무시), 저장 시각과 측정 시각의 차이를 지연 지표로 남긴다.
5. 조회는 LB:8080을 거쳐 수집기의 HTTP API가 DB에서 최신 1건을 읽는다.

### 3.2 배포 흐름

```mermaid
flowchart TB
    A["git push"] --> B["GitHub Actions<br/>fmt, validate, terraform test<br/>tflint, checkov, conftest, gitleaks"]
    B -->|통과| C["내 PC (VPN)<br/>terraform plan 확인"]
    B -->|실패| X["고친 뒤 다시 push"]
    C --> D["terraform apply<br/>(사람이 직접)"]
    D --> E["terraform output<br/>config/inventory.env"]
    E --> F["deploy.sh all<br/>VM별 Docker Compose, MTU 1400"]
    F --> G["deploy.sh check<br/>헬스 확인"]
```

CI는 학교 VPN 밖에서 돌기 때문에 plan과 apply는 하지 않고 정적 검사만 자동화했다. apply와 destroy는 내가 plan을 확인한 뒤 직접 실행했다.

### 3.3 시나리오 대응 흐름

```mermaid
flowchart LR
    T["탐지<br/>Prometheus 경보<br/>CI gitleaks"] --> J["판단<br/>Grafana 영향 범위<br/>브로커 로그, detect.sh"]
    J --> A["조치<br/>VM 재시작<br/>비밀번호 교체<br/>Terraform ACL 변경"]
    A --> K["확인<br/>시뮬레이터 요약<br/>check_loss.sql"]
    K -->|"목표 미달"| A
    K --> R["기록<br/>타임라인, 포스트모템"]
```

---

## 4. Terraform 구성과 재현

### 4.1 서비스 동작 증거

배포 후 LB 공인 IP로 시뮬레이터를 돌려 100 msg/s로 6,000건을 보냈고 6,000건 모두 PUBACK을 받았다. 조회 API는 차량의 최신 상태 JSON을 돌려줬다.

![서비스 동작 대시보드](../evidence/4.1_service_working.png)
![API 응답](../evidence/4.1_api_response.png)

### 4.2 코드 구성

| 파일 | 역할 |
|---|---|
| versions.tf, providers.tf | provider `cloudstack/cloudstack ~> 0.5.0`. 자격 증명은 환경 변수(`cloudstack.env`, 커밋 제외) |
| variables.tf | zone, template, offering, CIDR, 브로커 수, egress 정책 등 모든 값을 변수로 두고 validation으로 잘못된 값 거부 |
| main.tf | 공통 태그 (Project, Environment, Owner, ManagedBy) |
| network.tf | VPC, 티어 3개, ACL 리스트와 규칙, S4에서 추가한 `egress_deny` |
| compute.tf | SSH 키, VM (for_each, 고정 사설 IP), DB 데이터 디스크 |
| lb.tf | 공인 IP 2개, LB 규칙 2개, 관리 포트포워딩 |
| outputs.tf | 공인 IP, 사설 IP, Grafana 주소, 배포 스크립트 입력값(`deploy_env`) |
| tests/config.tftest.hcl | mock provider로 프로필별 VM 수, 고정 IP, 태그, LB 멤버, egress 차단, 잘못된 입력 거부를 검사 (4건) |
| terraform.tfvars.example | 실제 값 대신 예시만. 실제 `terraform.tfvars`는 커밋과 제출에서 제외 |

### 4.3 fmt, validate 통과

`terraform fmt -check -recursive`, `terraform validate`, `terraform test` (4 passed)를 모두 통과했다. 처음에는 Windows 줄바꿈 때문에 fmt 검사가 실패했고 `terraform fmt -recursive`로 정리했다.

![fmt, validate, test 통과](../evidence/4.3_fmt_validate_test.png)

### 4.4 배포와 destroy 후 재생성

| 항목 | 값 | 증거 |
|---|---|---|
| plan | 24 to add | 4.2_plan.png |
| 첫 apply | 24개, 1분 18초 | 4.4_apply.png |
| destroy | 24개, 52초 | 4.4_destroy.png |
| 재apply | 24개, 2분 0초 | 4.4_reapply.png |
| 재생성 후 확인 | `ssh ... hostname` 결과 monitoring, 이후 deploy.sh all과 check 통과 | 5.1_deploy_check.png |

VM은 `expunge = true`로 만들어 destroy 직후 볼륨과 스토리지 한도가 바로 돌아오게 했다. 그래서 destroy 뒤 기다리지 않고 다시 apply 할 수 있었다.

![destroy](../evidence/4.4_destroy.png)
![재apply](../evidence/4.4_reapply.png)

실제 클라우드에 처음 apply 할 때 오류 4건을 만났고 모두 코드나 변수로 해결했다(원문은 `evidence/4.4_apply_errors.txt`).

| 오류 | 원인 | 조치 |
|---|---|---|
| `The API [listAffinityGroups] does not exist or is not available` | 학생 계정은 affinity group API가 막혀 있음 | `enable_anti_affinity` 변수 추가(기본 false), 이미 만든 그룹은 `terraform state rm` |
| `Error retrieving ID of zone zone1` | 예시값이 남은 옛 tfvars | 콘솔 이름(DKU, Ubuntu_24.04, Medium)으로 수정 |
| provider 0.7.0 `panic ... resource_cloudstack_loadbalancer_rule.go:274` | LB 규칙 Read가 학생 계정에서 막힌 오토스케일 API를 호출하고 nil을 그대로 씀 | destroy 후 provider를 `~> 0.5.0`으로 고정, ACL과 LB 코드를 0.5 문법에 맞춤 |
| SSH `Connection timed out` | 학교 VPN이 출발지를 10.0.x.x로 바꿈(NAT) | 허용 대역에 `10.0.0.0/16` 추가 |

### 4.5 Terraform 외 자원

콘솔에서 만든 인프라 자원은 없다. 콘솔에서 한 일은 API 키 발급, S1의 장애 주입(VM 강제 정지와 시작), 수집기가 멈췄을 때 broker-2 VM 재부팅뿐이고 모두 자원을 만드는 일이 아니다. VM 안의 소프트웨어(Docker, 컨테이너)는 `scripts/deploy.sh`로 배포했다.

### 4.6 실행 환경

Solid Cloud는 Apache CloudStack이다(처음에는 OpenStack으로 잘못 가정했다, 8.3). VPN에 연결한 내 PC의 Git Bash에서 plan과 apply를 실행했다. `CLOUDSTACK_API_URL`, `CLOUDSTACK_API_KEY`, `CLOUDSTACK_SECRET_KEY`는 `cloudstack.env`(커밋 제외)에서 `source`로 넣고, tfvars에는 키를 넣지 않았다.

실제로 쓴 콘솔 값은 zone `DKU`, template `Ubuntu_24.04`, compute offering `Medium`(2 vCPU, 4GB, 0.5GHz), 데이터 디스크 `Custom` 10GB, VPC offering `Default VPC offering`이다. 자원 한도는 12/5 증설 후 인스턴스 24, vCPU 24, 메모리 48GiB였고 이번 구성은 vCPU 12, 메모리 24GiB를 썼다.

---

## 5. 보안과 DevSecOps

### 5.1 접근 제어, 최소 권한, 네트워크 분리

- 네트워크: 2.4의 티어별 ACL로 장치 경로, 관리 경로, DB 경로를 나눴다. 관리 포트는 VPN 대역에만 열고 `0.0.0.0/0`은 변수 validation과 정책 두 곳에서 막았다.
- 서버 접속: SSH 키만 쓰고, 내부 VM은 모니터링 VM을 배스천으로 거쳐서(`ssh -J`) 접속했다.
- 애플리케이션: Mosquitto 익명 접속을 막고 계정별 토픽 ACL을 걸었다. 장치 계정은 `vehicles/+/telemetry` 쓰기만, 수집기 계정은 읽기만 할 수 있다. 수집기와 시뮬레이터 컨테이너는 root가 아닌 사용자로 실행했다.
- 비밀번호: `scripts/gen-secrets.sh`가 무작위로 만들어 `config/.env`(커밋 제외)에만 저장한다. 교체는 `scripts/rotate-mqtt-password.sh` 한 번으로 끝나게 했다(S4에서 4초).
- egress: S4 이후 app, data 티어는 DB, DNS, NTP 외의 바깥 연결을 모두 거부한다.

잘못된 비밀번호로 접속하면 브로커가 접속을 거절하는 것을 확인했다.

![MQTT 인증 거절](../evidence/5.1_mqtt_auth_denied.png)

### 5.2 Terraform 정적 분석과 조치

| 도구 | 검사 | 결과 | 조치 또는 미조치 사유 |
|---|---|---|---|
| terraform validate | 기본 | 0.7.0 사용 당시 `cloudstack_network_acl_rule` 폐기 예정 경고 | ruleset으로 바꿨다가, provider를 0.5.x로 고정하면서 0.5가 지원하는 acl_rule로 되돌림 (0.5에서는 경고 없음) |
| tflint | recommended + 문서화 규칙 | 0건 | – |
| Checkov | 기본 검사 | CloudStack용 기본 검사가 없음 | 사용자 정의 정책 3개로 대신함 |
| Checkov | 사용자 정의 3개 (관리 포트 공개 금지, 필수 태그, VM expunge) | 모두 통과 | – |
| Trivy config | – | 미사용 | CloudStack provider를 검사하지 않음 |
| gitleaks | 커밋 이력 전체 | 통과 (S4 연습 브랜치는 의도적으로 걸리게 함) | S4 연습용 가짜 값 파일만 `.gitleaks.toml`에서 예외 처리 |

### 5.3 Policy as Code와 파이프라인

Conftest(OPA) 규칙 4개를 `terraform/policy/`에 작성했다.
1. 관리 포트(22, 3389)나 전체 프로토콜을 `0.0.0.0/0`에 여는 ingress 규칙을 막는다. 포트 범위로 적은 규칙도 잡는다.
2. 필수 태그(Project, Environment, Owner, ManagedBy)를 단다.
3. compute offering은 허용 목록(Small, Medium, Large)만 쓴다.
4. LB 규칙 멤버는 2대 이상이어야 한다.

규칙 자체는 `conftest verify`로 11건을 시험했다. 일부러 규칙을 어긴 입력은 거부되고 정상 입력은 통과한다. 실제 plan에 일부러 `0.0.0.0/0`을 넣었더니 conftest가 `FAIL`로 막았다(apply는 하지 않고 되돌림).

GitHub Actions(`terraform-ci`)는 push마다 fmt, validate, terraform test, tflint, checkov, conftest verify, gitleaks를 실행한다. S4에서 가짜 비밀번호를 올린 연습 브랜치는 이 파이프라인의 gitleaks 단계가 약 1분 만에 잡았다.

![CI 통과](../evidence/5.2_ci.png)
![정책 차단](../evidence/5.3_policy_deny.png)

### 5.4 시크릿 관리와 라이선스

- `.gitignore`로 `terraform.tfvars`, `*.tfstate`, `cloudstack.env`, `config/.env`, `config/inventory.env`, 키 파일을 제외했다. 제출 전에 `scripts/presubmit-check.sh`와 gitleaks로 한 번 더 확인한다.
- 캡처의 공인 IP(10.0.1.x 대역), 학번, 계정은 가렸다. 사설 대역(10.10.x.x)은 설계와 같다는 근거라 그대로 두었다.
- 오픈소스 이름, 버전, 라이선스, 출처는 THIRD_PARTY.md에 정리했다. Grafana와 k6는 AGPL이지만 수정이나 재배포 없이 도구로만 썼다.

---

## 6. 검증과 측정 결과

### 6.1 부하 테스트와 병목 분석

내 PC와 VPN이 병목이 되지 않도록 시뮬레이터는 loadgen VM에서 LB 공인 IP로 보냈다. 차량 수만 바꿔 같은 조건으로 단계를 올렸고, DB 유실과 지연은 `tests/load/check_loss.sql`로 DB에서 직접 셌다.

| 부하 (msg/s) | 시간 | 보낸 건수 | PUBACK | DB 유실 | 수집 지연 p50 / p95 / p99 / 최대 (초) | DB INSERT p95 | 브로커 VM CPU |
|---|---|---|---|---|---|---|---|
| 1,000 (목표) | 10분 | 600,332 | 100% | 0 | 0.110 / 0.207 / 0.217 / 0.450 | 25ms | 약 12% |
| 2,000 | 5분 | 600,619 | 100% | 0 | 0.114 / 0.215 / 0.253 / 0.446 | 25~40ms | 약 15% |
| 4,000 | 5분 | 1,202,505 | 100% | 0 | 0.119 / 0.225 / 0.241 / 0.973 | 75~125ms | 약 20~25% |
| 8,000 시도 (실제 6,787) | 5분 | 2,134,953 | 77.5% | 333,132 (15.8%) | 0.209 / 46.4 / 89.2 / 154.7 | 약 75ms | 약 35% (코어 1개 포화) |

![1,000 msg/s 10분](../evidence/6.1_load1000.png)
![8,000 msg/s 시도](../evidence/6.1_load8000.png)

목표인 1,000 msg/s, p95 2초 이하, 유실 0을 달성했고, 목표의 4배인 4,000 msg/s까지 유실 없이 p95 0.225초를 유지했다.

병목은 처음 예상과 달랐다. 4,000 msg/s에서 DB INSERT 시간이 25ms에서 125ms까지 늘어서 DB를 먼저 의심했다. 하지만 8,000 msg/s를 시도했을 때 DB INSERT p95와 수집기 저장 대기열은 더 늘지 않았고, 브로커 VM은 전체 CPU가 35%인데 vCPU 2개 중 1개를 다 쓰고 있었다. Mosquitto와 수집기가 각각 단일 스레드로 돌고 vCPU 클럭이 0.5GHz라서, 브로커 1대가 약 3,300 msg/s에서 수신이 평평해졌다. 그 뒤 브로커가 연결을 끊기 시작했고(`Connection reset by peer`, 재접속 499회) 유실이 생겼다. 그래서 한계는 브로커 2대 기준 약 6,000~6,800 msg/s이고 병목은 브로커 노드의 단일 코어다.

8,000 시도에서 DB 행 수(1,773,066)가 PUBACK 수(1,654,590)보다 많았는데, 브로커는 받아서 저장했지만 연결이 끊겨 PUBACK이 차량까지 못 간 경우다. 기본 키 (run_id, vehicle_id, seq) 덕분에 재전송돼도 중복 저장은 없었다.

개선안은 `broker_count = 3`(수평 확장, 약 10,000 msg/s 기대)이나 브로커만 `Large` offering으로 올리는 것이다. 마감 안에 개선 후 재측정은 하지 못했고, 대신 같은 브로커 노드의 다른 약점(재접속, 외부 통신)을 S1과 S4에서 고쳐 전후를 비교했다.

조회 API는 부하 중 `curl`로 차량 최신 상태가 정상 응답하는 것만 확인했고(4.1_api_response.png), k6로 50 RPS 부하를 건 p95 측정은 하지 못했다. 스크립트(`tests/load/api_load.js`, 50 RPS, p95 300ms 임계값)는 준비돼 있으므로 다음 측정 항목으로 남긴다.

### 6.2 장애 주입과 페일오버 측정

S1에서 1,000 msg/s 부하 중 broker-1 VM을 콘솔에서 강제로 정지했다(7.1 상세).

| 지표 | 개선 전 (keepalive 60) | 개선 후 (keepalive 5) | 목표 |
|---|---|---|---|
| 끊김 감지 (정지부터 장치가 알아챌 때까지) | 약 56초 | 약 10초 | |
| 재접속 (감지부터 다시 연결까지) 최대 | 1.04초 | 6.04초 | 10초 이하 |
| 절반의 차량이 멈춰 있던 시간 | 약 65초 | 약 15초 | |
| DB 유실 | 45건 (0.005%) | 109건 (0.012%) | 장애 중 0.1% 미만 |
| CollectorDown 경보 | firing | firing | 30초 이내 |
| broker-1 재시작 후 수집기 2대 회복 | 약 40초 | 1분 이내 | 10분 이내 |

DB 복제본 승격(페일오버)은 절차만 준비했고(`pg_promote()`) 측정하지는 못했다.

### 6.3 SLI, SLO 정의와 달성 여부

| SLI | SLO | 측정값 | 달성 |
|---|---|---|---|
| 수집 지연 p95 (1,000 msg/s) | 2초 이하 | 0.207초 (S1 장애 중에도 0.214초) | 달성 |
| 유실률 (정상) | 0건 | 0건 (1,000, 2,000, 4,000 msg/s) | 달성 |
| 유실률 (장애 중) | 0.1% 미만 | 0.005% (A), 0.012% (B) | 달성. 단 0건은 아님 |
| 재접속 시간 | 10초 이하 | 최대 6.04초 | 달성 |
| 피크 처리량 | 확장 목표 5,000 msg/s | 4,000은 유실 0, 6,787에서 15.8% 유실 | 5,000 이상은 브로커 3대 필요 |
| API p95 (50 RPS) | 300ms 이하 | 미측정 (curl 단건 정상 응답만 확인) | 확인 못 함 |
| 수집 가용성 (`up{job="collector"}` 1대 이상) | 월 99.9% | 측정한 실험 시간 동안 100% (S1 중에도 broker-2가 계속 수집) | 측정 구간에서는 달성 |

가용성은 수집기 기준으로 100%였지만, S4 중 DB 디스크가 가득 차 주 DB가 약 6분(23:22~23:28) 멈췄다. 이 동안 수집기는 살아 있어서 SLI에는 잡히지 않았고, 메시지는 수집기 대기열에 쌓였다가 복구 후 저장됐다. 실제 서비스라면 월 오류 예산 43분 중 6분을 쓴 사고이므로, SLI를 "DB 저장까지 성공한 비율"로 바꿔야 실제 사용자 경험과 맞는다는 것을 배웠다.

### 6.4 백업, 복구와 RPO, RTO

백업 컨테이너가 5분마다 `pg_dump -Fc`를 실행한다. 덤프 간격은 5분 5초, 5분 10초, 5분 18초였다. "끝나고 300초 쉬기" 방식이라 덤프 시간만큼 조금씩 밀리므로 RPO는 약 5분이다. 정각 기준 스케줄로 바꾸면 정확히 5분이 된다. 복제본을 쓰면 RPO는 수 초다.

복구 시험은 `scripts/restore-test.sh`로 했다. 98MB 덤프(4,194,532행)를 새 DB `telemetry_restore`에 복구하는 데 71.9초가 걸렸고, 백업 시점까지의 원본 행 수와 복구본 행 수가 같았다.

| 항목 | 목표 | 측정 |
|---|---|---|
| RPO | 5분 | 약 5분 (간격 5분 5초~5분 18초) |
| RTO (복구 시간) | 30분 | 71.9초 |
| 복구 후 행 수 일치 | 일치 | 4,194,532 = 4,194,532 |

![백업 간격](../evidence/6.2_backup_rpo.png)
![복구 시간](../evidence/6.2_restore_rto.png)

S4 중 이 백업 설정의 문제가 드러났다. 5분 백업을 48개(4시간) 보관했는데, 덤프가 데이터와 같은 10GB 디스크에 쌓여 5.1GB를 차지했고 결국 디스크가 100%가 되어 주 DB가 멈췄다(7.2). 보관 개수를 6개(30분)로 줄였고, 운영에서는 백업을 다른 디스크나 객체 저장소로 옮겨야 한다.

---

## 7. 시나리오 대응

상세 기록은 `scenarios/S1_장애.md`, `scenarios/S4_보안사고.md`에 있다.

### 7.1 시나리오 1: S1 장애, 부하 중 브로커 VM 1대 정지

#### 상황 설정과 대응 목표

차량 1,000대가 초당 1,000건을 보내는 중에 broker-1 VM이 갑자기 꺼지는 상황을 콘솔의 강제 정지(Force stop)로 재현했다. 전원이 나간 것과 같아서 TCP 연결이 정상 종료되지 않는다.

| 지표 | 목표 |
|---|---|
| 장치 재접속 시간 | 10초 이하 |
| 메시지 유실 | 0건 (장애 중 0.1% 미만까지 허용) |
| 장애 중 수집 지연 p95 | 2초 이하 |
| 탐지 (CollectorDown 경보) | 30초 이내 |
| 복구 (브로커 다시 2대) | 10분 이내 |

같은 장애를 두 번 일으켰다. A회차는 흔한 기본값인 장치 keepalive 60초, B회차는 5초로 바꿨다. LB 알고리즘은 처음부터 leastconn이었으므로 두 회차의 차이는 keepalive 하나다. 두 회차 모두 900초 동안 보내면서 약 300초에 정지, 약 600초에 다시 시작했다.

첫 시도(`s1a`)는 무효로 처리했다. 재접속 뒤 전송이 아예 멈추고 DB 유실이 31.5%까지 났는데, 원인은 loadgen VM의 MTU가 1500으로 남아 있던 것이었다(다른 VM은 1400). 재접속 순간 밀린 메시지를 한꺼번에 보내면 꽉 찬 크기의 패킷이 생기고, 학교 클라우드 경로가 이를 말없이 버렸다. `deploy.sh loadgen`으로 MTU를 1400으로 맞추고 다시 했다(증거 `S1_A1_*`).

#### 타임라인 (2026-12-07)

A회차 (keepalive 60, `s1a2`)

| 시각 | 본 것 | 한 일 |
|---|---|---|
| 22:19:00 | 처리량 1,000 msg/s, 수집기 2, 브로커별 연결 25/25 | 부하 시작 |
| 22:24:05 | broker-1 저장 기록 끊김, 처리량 500, unacked 증가 | broker-1 강제 정지 |
| 22:24 무렵 | CollectorDown firing | |
| 22:25:01 | 장치 연결 25개가 한꺼번에 끊김 감지 (정지 후 약 56초) | |
| 22:25:02 | 25개 모두 broker-2로 재접속 (감지 후 약 1초) | |
| 22:25:10 | 밀린 메시지 한꺼번에 저장 (10초에 21,258건), unacked 0 | |
| 22:29:00 | | broker-1 시작 |
| 22:29:40 | 수집기 2 회복, broker-1 연결은 0 (재분배 없음) | |
| 22:33:53 | 종료, PUBACK 900,517/900,517 | |

B회차 (keepalive 5, `s1b`)

| 시각 | 본 것 | 한 일 |
|---|---|---|
| 22:43:21 | 처리량 1,000 msg/s, 수집기 2, 연결 25/25 | 부하 시작 |
| 22:48:32 | broker-1 저장 기록 끊김, unacked 증가 | broker-1 강제 정지 |
| 22:48:42 | 25개 연결이 `Keep alive timeout`으로 끊김 감지 (약 10초) | |
| 22:48:43 | 12개 broker-2로 재접속 (감지 후 1초) | |
| 22:48:48 | 나머지 13개 재접속 (감지 후 6초) | |
| 22:48:50 무렵 | unacked 0, 1,000 msg/s 회복 | |
| 22:49 | CollectorDown firing 화면 캡처 | |
| 22:54:00 | 수집기 2 회복, broker-1 연결 0 | broker-1 시작 |
| 22:58:22 | 종료, PUBACK 900,502/900,502 | |

![A회차 Grafana](../evidence/S1_A_grafana.png)
![B회차 Grafana](../evidence/S1_B_grafana.png)
![CollectorDown 경보](../evidence/S1_alerts.png)

#### 조치와 전후 수치

| 지표 | A (keepalive 60) | B (keepalive 5) | 목표 | 판정 |
|---|---|---|---|---|
| 끊김 감지까지 | 약 56초 | 약 10초 | | B가 약 5배 빠름 |
| 재접속 최대 / p95 | 1.04 / 1.03초 | 6.04 / 6.02초 | 10초 이하 | 둘 다 충족 |
| 절반의 차량이 멈춰 있던 시간 | 약 65초 | 약 15초 | | B가 약 4배 짧음 |
| PUBACK | 100% | 100% | | |
| DB 유실 | 45건 (0.005%) | 109건 (0.012%) | 장애 중 0.1% 미만 | 0.1%는 충족, 0건은 미달 |
| 수집 지연 p95 | 0.222초 | 0.214초 | 2초 이하 | 충족 |
| 수집 지연 p99 / 최대 | 43.1 / 60.3초 | 0.238 / 14.4초 | | B 개선 |
| 재접속 순간 10초 저장 건수 | 21,258건 | 7,585건 | | B가 버스트 작음 |
| 복구 후 broker-1 연결 | 0 | 0 | 재분배 | 미달 |

조치는 장치 keepalive를 60초에서 5초로 바꾼 것이고, 시뮬레이터 기본값도 5초로 두었다(`app/simulator/simulator.py`). 이번 비교에서 Terraform 코드는 바꾸지 않았다. LB가 이미 leastconn이었고, 원인이 장치 설정과 LB 헬스 체크에 있었기 때문이다. Terraform으로 할 다음 변경은 `broker_count = 3`(N+1)이다. 브로커 1대가 빠져도 남은 2대가 나눠 받으므로 재접속 버스트와 재분배 문제가 줄고, 6.1의 처리량 한계도 함께 올라간다. 변수 하나만 바꾸면 VM, LB 멤버, 모니터링 대상이 같이 늘어나도록 이미 코드를 만들어 두었다.

#### 포스트모템

- 영향 범위: 장애 동안 broker-1에 붙어 있던 연결 25개(차량 500대)의 데이터가 지연됐다. A는 약 65초, B는 약 15초였다. broker-2 쪽 절반은 영향이 없었다.
- 근본 원인 1 (지연): 꺼진 VM은 TCP 연결을 정상 종료하지 않아서 장치는 keepalive가 끝날 때까지 끊긴 걸 모른다. LB는 새 연결만 다른 쪽으로 보낼 뿐 기존 연결을 끊어 주지 않는다. keepalive를 5초로 줄여 지연을 약 4분의 1로 줄였다.
- 근본 원인 2 (유실 45건, 109건): 브로커가 장치에 PUBACK을 보내는 시점이 DB 저장보다 빠르다. VM이 꺼지는 순간 수집기 메모리 대기열(평소 약 100건)에 있던 메시지가 함께 사라졌다. 그래서 유실은 keepalive와 상관없이 꺼지는 순간의 대기열 크기에 따라 달라졌다.
- 근본 원인 3 (B의 6초 재접속): 가상 라우터 LB가 꺼진 broker-1을 바로 빼지 않아서 재접속 첫 시도의 절반이 꺼진 쪽으로 갔다. 5초 연결 시간 초과 뒤 재시도해서 붙었다.
- 잘된 점: 브로커끼리 상태를 공유하지 않아 한쪽이 죽어도 다른 쪽 수집은 그대로였다. 장치 기준 PUBACK은 100%였고 수집 p95는 장애 중에도 0.22초였다.
- 아쉬운 점: 복구 후에도 연결이 broker-2에 몰려 있었다. 유실 0건 목표는 못 지켰다. loadgen MTU 설정이 빠진 것을 장애 실험 중에야 발견했다.
- 재발 방지
  1. 장치 keepalive 5초를 표준으로 한다 (적용 완료).
  2. 수집기가 DB에 저장한 뒤에 확인하도록 바꾼다. 브로커 영속 세션과 수집기 수동 확인(manual ack)을 쓰거나, 브로커 앞에 디스크 큐를 둔다.
  3. 헬스 체크를 조정할 수 있는 LB로 바꾸거나 장치의 연결 시간 초과를 1~2초로 줄인다.
  4. `broker_count = 3`으로 여유 브로커를 두고, 브로커가 돌아오면 MQTT 5 서버 재지정으로 일부 장치를 옮긴다.
  5. `deploy.sh check`에 모든 VM의 MTU 확인을 넣는다.

### 7.2 시나리오 2: S4 보안 사고, 장치 비밀번호 유출과 비정상 외부 통신

#### 상황 설정과 대응 목표

가짜 비밀번호와 내 VM만 썼다. 공격자 서버 역할도 내 모니터링 VM 위의 모의 수신기(fake-c2)이고, 보내는 내용도 "DUMMY" 문자열뿐이다. 실제 공격 도구는 쓰지 않았다.

1. 개발자가 실수로 장치 비밀번호가 든 `.env`를 저장소에 커밋했다 (가짜 값).
2. 유출된 비밀번호로 낯선 클라이언트 20개가 브로커에 붙어 가짜 차량(`evil...`) 데이터를 밀어 넣는다.
3. 같은 시기 broker-1에서 낯선 프로세스가 내부 데이터를 외부 주소(모의 C2, 모니터링 VM:8443)로 5초마다 보낸다.

| 지표 | 목표 |
|---|---|
| 유출 커밋 탐지 | 커밋 직후 (CI) |
| 악용 탐지 | 5분 이내 |
| 비밀번호 교체 | 10분 이내 |
| 교체 후 유출 계정 접속 | 0건 |
| app, data 티어에서 외부로 나가는 새 연결 | 차단 |
| 정상 수집 중단 시간 | 측정 (공유 계정의 대가) |

#### 타임라인 (2026-12-07)

| 시각 | 본 것 | 한 일 |
|---|---|---|
| 23:13 | | 정상 부하 `s4ok` 시작 (500대, 연결 20, 500 msg/s) |
| 23:14 | | 연습 브랜치 `s4-leak`에 가짜 `.env` 커밋, push |
| 23:15 | CI gitleaks `leaks found: 2` (push 후 약 1분) | |
| 23:20 | | 유출 비밀번호로 악용 시작 `s4evil` (연결 20) |
| 23:21:00 | 브로커 접속 합계 22에서 42로 증가 | |
| 23:21:15 | BrokerClientsSpike firing (23:21:45까지) | |
| 23:22~23:28 | 별도의 실제 장애: DB 디스크 100%로 주 DB 정지 | 백업 정리 후 23:28:25 복구 |
| 23:32 | broker-1에서 모의 C2로 전송 성공 (5초마다) | `fake_exfil.sh` 시작 |
| 23:38 | 브로커 로그에서 `sim-s4evil-N` 확인, 출발지는 모두 LB(10.10.1.1) | `detect.sh` |
| 23:46:07 | | 비밀번호 교체 시작 (`rotate-mqtt-password.sh`) |
| 23:46:11 | 악용 연결 20에서 0, 이후 재접속 계속 거절 | 교체 완료 (4초) |
| 23:48:50 | 정상 부하 새 비밀번호로 연결 20/20 | 정상 부하 `s4ok2` 재시작 |
| 23:53 | 1차 apply (`restrict_egress = true`) 후에도 C2 전송과 인터넷 접속이 계속됨 | |
| 23:57:34 | 2차 apply (전부 거부 규칙 추가) 후 C2 전송 `FAILED`, 인터넷 차단, DB 저장 정상 | |
| 23:59 | | 가짜 데이터 `DELETE 80168`, 연습 브랜치 삭제, 실습 포트 닫기 |

![gitleaks 탐지](../evidence/S4_gitleaks_ci.png)
![브로커 접속 수 급증](../evidence/S4_grafana_clients.png)
![교체 후 유출 계정 거절](../evidence/S4_evil_refused.png)
![egress 차단 후 전송 실패](../evidence/S4_exfil_failed.png)

#### 조치와 설계 변경 (Terraform 포함)

1. 비밀번호 교체: `scripts/rotate-mqtt-password.sh`가 새 비밀번호를 만들어 두 브로커의 비밀번호 파일을 바꾸고 다시 읽게 한다. 4초 만에 끝났고 유출 계정 연결 20개가 모두 끊긴 뒤 다시 붙지 못했다.
2. egress 차단 (Terraform): `terraform.tfvars`의 `restrict_egress`를 true로 바꾸고 plan을 확인한 뒤 apply 했다. 그런데 1차 apply 뒤에도 C2 전송과 인터넷 접속(1.1.1.1:443, google 200 응답)이 그대로 됐다. CloudStack ACL은 ingress에는 목록 끝의 기본 거부가 있지만 egress에는 없어서, 허용 규칙만 남기면 나머지가 막힌다는 가정이 틀렸던 것이다. `network.tf`에 app, data 티어용 "전부 거부" 규칙(`cloudstack_network_acl_rule.egress_deny`)을 허용 규칙 뒤에 만들어지도록(`depends_on`) 추가하고 다시 apply 했다. provider 0.5는 규칙 번호를 지정할 수 없어서 만들어지는 순서로 우선순위를 맞췄다. `terraform test`에도 egress 거부 규칙이 app, data 두 티어에 생기는지 확인하는 검사를 넣었다. plan 차이는 `evidence/S4_terraform_plan_acl.txt`에 있다.
3. 경보 수정: BrokerClientsSpike는 S1 때 부하 시작만으로도 울려서, 기준선이 3 이상이고 30% 이상, 5개 이상 늘었을 때만 울리게 고쳤다. S4에서는 23:21:15에 울렸지만 30초 만에 꺼져서 내가 화면을 열었을 때는 이미 꺼져 있었다(Prometheus ALERTS 기록으로 확인, `S4_alert_history.txt`). 기준선을 "1분 전까지 5분"으로 잡아 늘어난 값이 금방 기준선에 들어간 탓이라 `offset 5m`으로 옮겼고, `promtool test rules`로 부하 시작과 S1에는 안 울리고 S4에는 약 5분 울리는 것을 확인했다.

| 지표 | 대응 전 | 대응 후 |
|---|---|---|
| 유출 커밋 탐지 | – | CI gitleaks, push 후 약 1분 |
| 악용 탐지 (경보) | – | 접속 후 약 1분 15초 |
| 비밀번호 교체 소요 | – | 4초 (탐지부터 교체까지는 DB 장애 대응 때문에 약 25분) |
| 유출 계정 접속 | 20/20 성공 | 0/20, 재접속 계속 거절 |
| 브로커 접속 합계 | 42 | 22 |
| broker-1에서 모의 C2로 전송 | 분당 12회 성공 | 0 (23:57:34부터 FAILED) |
| broker-1에서 인터넷 | 열림 | 차단 |
| app 티어 egress 규칙 | 0.0.0.0/0 전체 허용 | DB 5432, DNS 53, NTP 123 허용 + 나머지 거부 |
| 정상 장치 끊김 (공유 계정 교체 대가) | – | 약 2분 40초 |
| 차단 후 정상 수집 | 500 msg/s | 500 msg/s 유지 |
| 경보 유지 시간 | 30초 | 약 5분 (promtool 시험) |

#### 실험 중 생긴 실제 장애: DB 디스크 가득 참

23:22에 주 DB가 `PANIC: No space left on device`로 멈췄다. 5분 백업 48개(5.1GB)가 데이터와 같은 10GB 디스크에 쌓여 있었고, 6단계와 S1에서 넣은 수백만 행이 더해져 디스크가 100%가 됐다. 수집기는 500행씩 붙잡고 재시도했고 대기열이 8만 건까지 쌓였다. 오래된 백업을 지우고 DB를 다시 올린 23:28:25에 대기열이 한 번에 저장됐다. 백업 보관을 6개로 줄였다(`config/db/docker-compose.yml`의 `BACKUP_KEEP`).

![DB 디스크 가득 참](../evidence/S4_db_disk_full_grafana.png)

#### 포스트모템

- 근본 원인: (1) 시크릿을 `.env` 파일로 다루면서 커밋 전에 검사하지 않았다. (2) 모든 장치가 계정 하나를 같이 쓴다. (3) 브로커 VM이 인터넷 어디로든 나갈 수 있었고, egress에는 기본 거부가 없다는 것을 몰랐다.
- 잘된 점: CI gitleaks가 push 1분 만에 유출을 잡았다. 브로커 로그에 client id가 남아 악용 연결을 구분할 수 있었다. ACL 변경이 Terraform 코드라 plan으로 차이를 확인하고 되돌리기 쉬웠다. 교체 스크립트 하나로 4초 만에 막았다.
- 아쉬운 점: 공유 계정이라 교체하는 순간 정상 장치 500대도 2분 40초 끊겼다. LB가 출발지 IP를 가상 라우터 주소(10.10.1.1)로 바꿔서 공격자의 실제 IP를 알 수 없었다. 경보가 30초만 울려 사람이 놓칠 뻔했다. 교체 스크립트는 첫 실행에서 `tr | head`의 SIGPIPE와 `pipefail` 때문에 아무 메시지 없이 멈췄다(고침).
- 재발 방지
  1. pre-commit 훅에 gitleaks를 넣어 push 전에 막는다.
  2. 장치별 계정과 ACL `pattern write vehicles/%u/#`, 장기적으로 장치 인증서(mTLS)로 바꿔 한 대만 폐기할 수 있게 한다.
  3. `restrict_egress = true`를 기본으로 유지한다. 패키지 설치가 필요하면 잠시 풀거나 mgmt 티어 프록시를 거친다.
  4. 출발지 IP가 보존되는 LB(PROXY protocol 지원)로 바꾸거나 가상 라우터 연결 기록을 남긴다.
  5. 백업은 데이터 디스크와 분리하고 디스크 사용률 경보를 추가한다.

---

## 8. AI 활용

자세한 기록은 ai-log.md에 있다.

### 8.1 활용 범위와 사전 설계, 지침

Claude(프로젝트 스레드와 Claude Code)를 요구사항 정리, 설계안, Terraform과 앱, 설정 초안, 실행 가이드, 오류 해석, 리포트 초안에 썼다. 먼저 CLAUDE.md에 금지 사항(시크릿 파일 읽기 금지, apply와 destroy는 사람만, 콘솔 수동 생성 금지)과 통과 조건(fmt, validate, terraform test, tflint, checkov, conftest verify)을 적고, 주제와 목표 수치, 시나리오 계획을 정한 뒤 그 안에서 코드를 맡겼다. API 키, 비밀번호, 실제 tfvars 값은 AI에 넣지 않았다.

### 8.2 AI 결과를 확인한 방법

- 코드: provider 스키마 대조, validate, mock provider 테스트, tflint, checkov, conftest verify, CI
- 동작: 로컬 Docker에서 실제 실행(처리량, 브로커 정지, DB 정지, 복제, 백업)한 뒤 클라우드에 올림
- 클라우드: plan을 직접 읽고 apply, 콘솔과 SSH로 결과 확인
- 시나리오: AI가 예상한 결과와 실제 측정값을 비교해 다르면 원인을 찾음 (egress 기본 거부, 경보 지속 시간, MTU)

### 8.3 AI가 틀린 사례

ai-log.md에 10건을 정리했다. 대표적인 것은 다음과 같다.
1. Solid Cloud를 OpenStack으로 가정하고 코드를 썼지만 실제는 CloudStack이었다. 콘솔 캡처로 발견해 전부 다시 썼다.
2. 최신 provider 0.7.0을 골랐지만 학생 계정에서 LB 규칙을 만들 때 crash 했다. 소스에서 원인을 찾고 0.5.x로 고정했다.
3. CloudStack egress에도 기본 거부가 있다고 가정했다. S4에서 차단 후에도 인터넷이 열려 있는 것을 보고 거부 규칙을 따로 만들었다.
4. 경보 기준선 offset을 1분으로 잡아 경보가 30초만 울렸다.
5. 백업 48개를 데이터와 같은 디스크에 두도록 설정해 실제로 DB가 멈췄다.

---

## 9. 비용과 상용화 검토

### 9.1 문제 선택과 차별점

대형 커넥티드카 플랫폼과 달리, 중소 운영사가 자기 클라우드 계정에 VM 5대로 올릴 수 있는 작은 구성이다. 브로커를 독립으로 두는 단순한 이중화라 운영 부담이 적고, `broker_count` 하나로 확장한다. 시뮬레이터와 유실 검증 SQL을 함께 제공해 도입 전에 "우리 차량 수에서 유실 없이 받는지"를 고객이 직접 확인할 수 있다는 점을 차별점으로 본다. 단말 쪽에서 보면 keepalive나 재전송 대기열 같은 단말 설정이 서버 가용성에 직접 영향을 준다는 것을 수치로 보여 줄 수 있다(S1).

### 9.2 비용 구조

Solid Cloud는 무료이므로 같은 사양을 AWS 서울 리전 온디맨드 단가로 바꿔 계산했다. 운영 구성은 loadgen을 뺀 VM 5대이고 한 달은 730시간으로 잡았다. 환율은 1달러 1,450원으로 가정했다. 단가는 2026-12 확인 기준이다(t3.medium 시간당 0.052달러, 공인 IPv4 시간당 0.005달러, NLB 시간당 0.0225달러와 NLCU 시간당 0.006달러, gp3 GB당 월 약 0.09달러).

| 자원 | 사양 | 수량 | 월 비용 (USD) |
|---|---|---|---|
| 브로커 VM | 2 vCPU, 4GB (t3.medium) | 2 | 75.9 |
| DB, 복제본 VM | 2 vCPU, 4GB | 2 | 75.9 |
| 모니터링 VM | 2 vCPU, 4GB | 1 | 38.0 |
| 디스크 | 루트 20GB x 5 + 데이터 10GB x 2 | 120GB | 10.9 |
| 공인 IP | | 2 | 7.3 |
| LB (NLB, 1 NLCU 가정) | | 1 | 20.8 |
| 합계 | | | 약 229 (약 33만 원) |

차량당 월 비용은 약 330원(1,000대 기준)이다. 처음 잡은 목표 200원보다 높다. 줄이는 방법은 다음과 같다.
- 1년 약정(Savings Plan)으로 VM 비용 약 30~40% 절감
- 모니터링 VM을 t3.small로 낮추기 (월 약 19달러 절감)
- 같은 구성에 브로커 1대만 더해(월 약 38달러 추가) 5,000대까지 받으면 차량당 약 75원

다만 데이터 보존 비용이 따로 커진다. 하루 26GB씩 쌓이므로 원본 30일 보존이면 약 780GB, 디스크만 월 약 70달러가 더 든다. 그래서 원본 보존 기간을 짧게 하고 집계 데이터만 오래 두는 정책이 비용에 직접 영향을 준다.

### 9.3 규모가 커질 때 바뀌는 점과 위험

- 처리량: 실측 한계가 브로커 2대에서 약 6,000 msg/s이므로 5,000대(5,000 msg/s)부터는 여유가 없다. `broker_count = 3` 이상이 필요하고, 브로커 수가 늘수록 장치별 계정 관리를 자동화해야 한다.
- 데이터: 시간 단위 파티셔닝(일 단위)과 보존 기간(원본 30일, 집계 1년), 또는 TimescaleDB 전환이 필요하다. 백업은 별도 저장소로 옮긴다(S4 디스크 장애).
- 보안: 인터넷으로 접속하는 장치가 생기면 TLS와 mTLS가 필수다. 장치별 자격 증명 폐기 절차와 출발지 IP가 보이는 LB가 필요하다(S4).
- 가용성: DB 자동 페일오버(Patroni 등), LB 헬스 체크(S1), 여러 존에 나눠 배치.

---

## 10. 회고

계획보다 실제 클라우드에서 배운 것이 훨씬 많았다. 로컬 Docker 리허설에서는 브로커 정지 시 재접속 2초, 유실 0으로 깔끔했는데, 학교 클라우드에서는 MTU, VPN NAT, 학생 계정 API 제한, LB 헬스 체크처럼 로컬에서는 보이지 않는 문제가 연달아 나왔다. 코드가 validate를 통과해도 실제 환경에서 돌려 봐야 안다는 것을 여러 번 확인했다.

수치로 비교하는 습관이 가장 도움이 됐다. 8,000 msg/s에서 DB를 의심했지만 INSERT 시간이 더 늘지 않는 것을 보고 브로커 단일 코어가 병목이라는 것을 찾았다. S1에서도 유실이 keepalive와 무관하다는 것을 A, B 비교로 알 수 있었다.

AI는 초안과 오류 해석 시간을 크게 줄여 줬지만, 틀린 가정을 그럴듯한 코드로 만드는 경우가 있었다(OpenStack, egress 기본 거부, 백업 보관 위치). 가정을 문서에 "확인 필요"로 적어 두고 실제로 확인하는 단계를 따로 두는 것이 중요했다.

시간 때문에 못 한 것도 있다. 조회 API의 k6 부하 측정, 브로커 3대로 늘린 뒤의 재측정, DB 복제본 승격 시간 측정이다. 다음에 한다면 이 세 가지를 먼저 하고, 장치별 계정과 저장 후 확인(manual ack)으로 유실 0건 목표를 다시 시험하고 싶다.

---

## 부록 A. 가정 목록

| ID | 가정 | 근거 | 확정 여부 |
|---|---|---|---|
| A1 | Solid Cloud는 Apache CloudStack, provider 0.5.x | 12/4 콘솔 대시보드 확인, 12/7 0.7.0 crash로 0.5.x 고정 | 확정 |
| A2 | compute offering 허용 목록 Small, Medium, Large | 콘솔 이름 확인 | 확정 |
| A3 | 호스트 anti-affinity 사용 | 학생 계정은 affinity group API 차단 | 불가, 끔 |
| A4 | Default VPC offering에 LB 서비스 포함 | apply 성공 | 확정 |
| A5 | 장치와 시뮬레이터는 VPN 대역에서 접속 | VPN이 출발지를 10.0.x.x로 NAT 하므로 두 대역 허용 | 확정 |
| A6 | 가상 라우터 ACL은 응답 트래픽을 허용(상태 추적) | 서비스 동작 확인 | 확정 |
| A7 | egress에도 기본 거부가 있음 | S4 실측에서 틀림, 거부 규칙 추가 | 틀림, 수정 |
| A8 | 배스천은 모니터링 VM과 겸용 | VM 한도 | 확정 |
| A9 | 템플릿 기본 사용자 ubuntu | SSH 접속 성공 | 확정 |
| A10 | 자원 한도 인스턴스 24, vCPU 24, 메모리 48GiB, 스토리지 360GiB | 12/5 증설 후 대시보드 | 확정 |
| A11 | 클라우드 내부 경로 MTU 1400 | 1500에서 큰 패킷이 버려짐 (5단계, S1 첫 시도) | 확정 |

## 부록 B. 캡처 목록

모든 파일은 `evidence/` 폴더에 있다. 공인 IP(10.0.1.x), 학번, 계정, 비밀번호는 저장 전에 가렸다.

| 절 | 파일 | 내용 | 마스킹 |
|---|---|---|---|
| 2.1 | 2.1_console_instances.png, 2.1_console_vpc_tiers.png | VM 6대, VPC 티어 3개 | 공인 IP, 계정 가림 |
| 4.6 | 3.7_quota.png | 자원 한도 | 계정 가림 |
| 4.1 | 4.1_service_working.png, 4.1_api_response.png, 4.1_deploy_log.txt | 서비스 동작, API 응답 | 공인 IP 가림 |
| 4.4 | 4.2_plan.png | plan 24 to add | VPN 대역, 공개키 가림 |
| 4.3 | 4.3_fmt_validate_test.png | fmt, validate, test 통과 | 해당 없음 |
| 4.4 | 4.4_apply.png, 4.4_destroy.png, 4.4_reapply.png | 생성, 삭제, 재생성 시간 | 공인 IP 가림 |
| 4.4 | 4.4_provider_crash.png, 4.4_apply_errors.txt | provider crash와 오류 원문 | 계정명 지움 |
| 5.1 | 5.1_deploy_check.png, 5.1_mqtt_auth_denied.png, 5.1_mqtt_auth_denied_events.txt | 배포 확인, 인증 거절 | 공인 IP 가림 |
| 5.3 | 5.2_ci.png, 5.2_ci_runs.png, 5.3_policy_deny.png, 5.3_tags_vpc.png | CI, 정책 차단, 태그 | 해당 없음 |
| 6.1 | 6.1_load1000/2000/4000/8000 (png, simulator.png, simulator.txt), 6.1_load1000_loss.txt, 6.1_load8000_error.png, 6.1_peak_loss.txt | 단계별 부하 | 주소창 IP 가림 |
| 6.4 | 6.2_backup_rpo.png, 6.2_restore_rto.png, 6.2_restore_rto.txt | 백업 간격, 복구 시간 | 공인 IP 가림 |
| 7.1 | S1_A_*, S1_B_*, S1_alerts.png, S1_loss.txt | S1 두 회차 | 주소창 IP, 학번 가림 |
| 7.1 | S1_A1_* | 무효 처리한 첫 시도 (MTU) | 주소창 IP 가림 |
| 7.2 | S4_gitleaks_ci.png, S4_normal_load.png, S4_evil_connected.png, S4_grafana_clients.png, S4_alert_history.txt, S4_mosquitto_log.png, S4_mosquitto_log.txt | 유출, 악용, 탐지 | 공인 IP 가림 |
| 7.2 | S4_exfil_sent.png, S4_fake_c2_received.png, S4_fake_c2_before_after.txt, S4_exfil_failed.png, S4_egress_verify.png, S4_normal_after_egress.png | 외부 통신과 차단 | 해당 없음 |
| 7.2 | S4_rotate_output.txt, S4_evil_refused.png, S4_terraform_plan_acl.txt, S4_db_disk_full_grafana.png | 비밀번호 교체, ACL 변경, DB 디스크 장애 | 새 비밀번호 출력 없음, VPN 대역 가림 |
| 참고 | local-test/ | 로컬 Docker 리허설 | 해당 없음 |

## 부록 C. 참고 자료

- 과목 최종 과제 안내서 (2026학년도 2학기)
- Apache CloudStack 문서, terraform-provider-cloudstack 0.5.0 소스와 문서
- Eclipse Mosquitto 문서 (mosquitto.conf, ACL), MQTT 3.1.1 명세 (keepalive, QoS1)
- PostgreSQL 16 문서 (pg_dump, pg_basebackup, 스트리밍 복제)
- Prometheus 문서 (경보 규칙, promtool), Grafana 문서
- Conftest, Checkov, tflint, gitleaks 문서
- AWS 요금 페이지 (EC2, Elastic Load Balancing, VPC 공인 IPv4, EBS), 2026-12 확인
- 사용한 오픈소스와 라이선스는 THIRD_PARTY.md 참고
