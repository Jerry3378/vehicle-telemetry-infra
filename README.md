# FleetPulse — 차량 텔레메트리 수집 인프라 (인프라 설계 및 구축 최종 과제)

> 단국대학교 컴퓨터공학과 · 인프라 설계 및 구축 · 2026학년도 2학기 · 개인 과제
> 공개 저장소: https://github.com/Jerry3378/vehicle-telemetry-infra
> 시연 영상: (링크, 권장)

## 한 줄 소개
소규모 차량 운영사(렌터카·배송 차량 수백~수천 대)가 차량 상태(속도, 위치, 배터리, 냉각수 온도, 고장 코드)를
MQTT로 모으고 조회할 수 있게 하는 수집 백엔드입니다. 실제 차량 대신 **가상 차량 시뮬레이터**로 부하를 만듭니다.
(서비스 이름 FleetPulse는 과제용 가칭이며 실제 서비스와 무관합니다.)

## 우선순위
| 순위 | 항목 | 수치 목표 |
|---|---|---|
| 1 | 성능·확장 | 1,000 msg/s에서 수집 지연 p95 ≤ 2초, 유실 0 / 조회 API p95 ≤ 300ms @ 50 RPS |
| 2 | 가용성 | 브로커 1대 장애 시 재접속 ≤ 10초, 월 가용성 99.9%, RPO 5분 / RTO 30분 |

## 구성도
```
 차량(시뮬레이터) ──MQTT 1883──▶ [LB 공인 IP] ─ VPC 가상 라우터 (LB leastconn, NAT, Network ACL)
 관리자(VPN) ──SSH 22 / Grafana 3000──▶ [관리 공인 IP] ──┐
                                                         │
  ┌── app 티어 10.10.1.0/24 ─────────────┐   ┌── data 티어 10.10.2.0/24 ──────────┐
  │ broker-1: Mosquitto + collector ─────┼──▶│ db: PostgreSQL + 5분 백업          │
  │ broker-2: Mosquitto + collector ─────┼──▶│ db-replica: 스트리밍 복제 (선택)   │
  └──────────────────────────────────────┘   └────────────────────────────────────┘
  ┌── mgmt 티어 10.10.3.0/24 ────────────────────────────────────────────────────┐
  │ monitoring: Prometheus + Grafana + 배스천   │  loadgen: 시뮬레이터 (선택)     │
  └──────────────────────────────────────────────────────────────────────────────┘
```

- 클라우드: **Solid Cloud (Apache CloudStack)**, Terraform provider `cloudstack/cloudstack ~> 0.5.0` (0.7.0은 학생 계정에서 LB 규칙 생성 시 crash)
- 브로커끼리 메시지를 공유하지 않습니다. 각 브로커의 수집기가 자기 브로커만 구독해 DB에 쓰므로 한 대가 죽어도 나머지가 계속 수집합니다.
- 장치는 QoS1로 보내고, 끊기면 LB로 재접속하면서 못 보낸 메시지를 다시 보냅니다. DB 기본 키 (run_id, vehicle_id, seq)로 중복은 버립니다.

## 주요 수치
| 지표 | 목표 | 결과 |
|---|---|---|
| 수집 처리량 / 지연 p95 | 1,000 msg/s / ≤ 2초 | 1,000 msg/s 10분, p95 0.207초, 유실 0 |
| 피크 처리량 (p95 ≤ 2초 유지) | – | 4,000 msg/s 유실 0 (p95 0.225초), 한계 약 6,000~6,800 msg/s (브로커 단일 코어 병목) |
| 브로커 장애 재접속 / 유실 | ≤ 10초 / 0 | 최대 6.04초 / 109건 (0.012%), keepalive 5초 기준 |
| RPO / RTO | 5분 / 30분 | 약 5분 / 71.9초 (행 수 일치) |
| 월 비용 / 차량당 비용 | – | 약 229달러(AWS 서울 환산) / 차량당 약 330원 |

로컬 Docker 리허설(클라우드 아님): 2,000 msg/s 유실 0, 브로커 1대 정지 시 재접속 최대 2.03초·유실 0 → [tests/load/README.md](tests/load/README.md)

## 실행 방법
```bash
# Solid Cloud VPN 연결 + API 키를 환경 변수로 (cloudstack.env, 커밋 금지)
source cloudstack.env
cd terraform && cp terraform.tfvars.example terraform.tfvars   # 실제 값 입력 (커밋·제출 금지)
terraform init && terraform fmt -check -recursive && terraform validate && terraform test
terraform plan -out tfplan && terraform apply tfplan
terraform output -raw deploy_env > ../config/inventory.env && cd ..
bash scripts/gen-secrets.sh && bash scripts/deploy.sh all
# 재현성 확인: terraform destroy && terraform apply
```
정적 분석·정책 검사는 `make check` (fmt, validate, test, tflint, checkov, conftest verify). 클라우드 없이 앱만 보려면 `make local-up local-test`.

## 폴더 구성
```
├─ README.md          소개, 구성도, 주요 수치, 실행 방법
├─ CLAUDE.md          AI 작업 지침 (AI 활용 사전 설계)
├─ docs/              REPORT.md, REPORT.pdf, images/
├─ terraform/         인프라 코드 (VPC·ACL·VM·LB), tests/(mock provider 테스트), policy/(Policy as Code)
├─ app/               collector(수집기·API), simulator(가상 차량 부하 발생기)
├─ config/            broker(Mosquitto), db, db-replica, monitoring(Prometheus·Grafana), loadgen
├─ tests/             load/(부하 테스트 절차·SQL·k6), local/(로컬 Docker 리허설)
├─ scenarios/         S1 장애, S4 보안 사고 절차·기록
├─ scripts/           deploy, gen-secrets, rotate-mqtt-password, presubmit-check
├─ evidence/          캡처 (IP·키·계정 마스킹)
├─ ai-log.md          AI 활용 기록
└─ THIRD_PARTY.md     오픈소스 이름·버전·라이선스·출처
```
