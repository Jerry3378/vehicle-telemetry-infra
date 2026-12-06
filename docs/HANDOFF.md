# 작업 인계 메모 (Claude 프로젝트 스레드 → 내 PC의 Claude Code)

> 이 파일은 claude.ai 프로젝트 스레드에서 진행한 내용을 내 PC의 Claude Code가 이어받도록 정리한 것입니다.
> Claude Code는 이 파일, `CLAUDE.md`(작업 규칙), `docs/GUIDE.md`(단계별 실행 가이드)를 먼저 읽고 시작합니다.
> 작성: 2026-12-07 00:30 KST

## 1. 과제 한 줄 요약
- 과목: 인프라 설계 및 구축(2026-2) 기말 개인 과제. **마감 2026-12-08(화) 12:00 KST**, LMS에 `학번_이름_최종과제.zip` 제출.
- 서비스: **FleetPulse**(가칭), 차량 텔레메트리 수집. 가상 차량 시뮬레이터 → MQTT(Mosquitto) → 수집기(Python) → PostgreSQL. Grafana로 관측.
- 우선순위: 1 성능·확장(1,000 msg/s에서 수집 p95 ≤ 2초, 유실 0 / API p95 ≤ 300ms @ 50 RPS), 2 가용성(브로커 장애 재접속 ≤ 10초, 99.9%, RPO 5분 / RTO 30분).
- 시나리오: **S1**(부하 중 브로커 VM 1대 정지) + **S4**(가짜 장치 비밀번호 유출 + 모의 외부 통신). 절차는 `scenarios/`.
- 배점 핵심: Terraform 미사용 시 구축 12점 0점, 시크릿 실제값 노출 -10점, 근거(캡처·수치) 없으면 미충족. 공개 GitHub 주소 README 기재 +2점.

## 2. 확정된 결정과 이유
| 결정 | 내용 | 이유 |
|---|---|---|
| 클라우드 | Solid Cloud = **Apache CloudStack** (처음 OpenStack으로 잘못 가정 → 12/4 대시보드로 확인 후 전면 교체) | ai-log 사례 1 |
| Terraform provider | `cloudstack/cloudstack ~> 0.7.0`, 자격 증명은 `cloudstack.env`의 CLOUDSTACK_* 환경 변수 | 코드·tfvars에 키 금지 |
| 네트워크 | VPC 1개, 티어 3개(app 10.10.1.0/24, data 10.10.2.0/24, mgmt 10.10.3.0/24), 티어별 Network ACL | 접근 경로 분리 |
| LB | VPC 가상 라우터 LB 규칙(1883, 8080, leastconn). 별도 LB VM 없음 | VM 절약, 대가는 헬스 체크 조정 불가 |
| 공인 IP | 2개: LB용, 관리용(monitoring으로 22·3000 포트포워딩, 배스천 겸용) | |
| VM | **프로필 B(기본값)**: broker-1·2(10.10.1.11/12), db(10.10.2.11), db-replica(10.10.2.12), monitoring(10.10.3.11), loadgen(10.10.3.12) = 6대 | 12/5 한도 증설 |
| 자원 한도(12/5) | 인스턴스 24, vCPU 24, 메모리 48GiB, 볼륨 24, 주 스토리지 360GiB(120 사용), 스냅샷 24 | 기존 VM 3대는 **지우지 않아도 됨**(합계 18 vCPU, 약 260GiB) |
| 워크로드 | VM + Docker Compose (k8s 안 씀) | 일정·할당량 |

## 3. 지금까지 진행 상황
**진행률 약 42%** (GUIDE.md 진행률 표 기준: 1·2단계 완료, 3단계 3-1~3-5 완료)

- ✅ 코드 전부 준비됨: `terraform/`(validate·`terraform test` 4건·tflint·checkov·`conftest verify` 9건 통과), `app/`, `config/`, `scripts/`, `scenarios/`, `tests/`
- ✅ 로컬 Docker 리허설(클라우드 아님): 2,000 msg/s 유실 0, 브로커 1대 정지 시 재접속 최대 2.03초·유실 0, DB 8초 정지 유실 0 → `evidence/local-test/`
- ✅ 3-1 Git Bash·Terraform 설치
- ✅ 3-2 폴더: `C:\infra\학번_이름_최종과제`, GitHub 공개 저장소 `https://github.com/Jerry3378/vehicle-telemetry-infra` (git 인증은 credential manager/토큰으로 해결)
- ✅ 3-3 SSH 키 `~/.ssh/id_ed25519` (메인 PC, 기존 키가 있으면 재사용)
- ✅ 3-4 VPN 주소 확인, 3-5 API 키 → `cloudstack.env`
- ⬜ 3-6 콘솔 이름 5개 확인 (zone, template, compute offering, disk offering, VPC·tier network offering)
- ⬜ 확인 필요: README의 `공개 저장소:` 줄에 저장소 주소를 넣었는지, Actions(terraform-ci) 결과가 초록인지

## 4. 다음 할 일 (GUIDE.md 순서)
0. **3-6**: 콘솔에서 이름 5개 확인 (GUIDE 3-6 표)
1. **3-7**: 콘솔 Dashboard 캡처 → `evidence/3.7_quota.png` (학번 가리기)
2. **4-1**: `terraform/terraform.tfvars` 작성 (3-4·3-6 값). offering 이름이 `policy/offering_allowlist.rego` 목록에 없으면 목록도 수정
3. **4-2~4-5**: init → fmt/validate/test → plan → (conftest) → apply → destroy → apply (시간 측정·캡처)
4. **5단계**: `bash scripts/gen-secrets.sh` → `bash scripts/deploy.sh all` → Grafana → 시뮬레이터 첫 데이터
5. 6단계 부하·백업, 7단계 S1, 8단계 S4, 9단계 리포트, 10단계 제출
권장 일정: 12/7(월) 오전 4·5단계, 오후 6·7단계, 저녁 8단계 / 12/8 새벽~오전 9·10단계

## 5. 예상되는 막힘과 대처 (아직 실제 클라우드에서 검증 안 된 부분)
- `service offering ... not found` → 콘솔 이름 그대로 복사
- `affinity group ... Unable to create a deployment` → `anti_affinity_type = "non-strict host anti-affinity"`
- LB 규칙 `cidrlist` 관련 오류 → `lb.tf`의 `cidrlist` 줄 제거(ACL이 대신 막음), ai-log에 기록
- VPC offering/티어 network offering에 LB 서비스가 없다는 오류 → 콘솔에서 LB 포함 offering 이름 확인
- SSH 사용자: 템플릿 기본이 `ubuntu`가 아니면 `ssh_user` 변경
- loadgen VM에서 LB 공인 IP로 접속 안 됨(헤어핀) → `--hosts 10.10.1.11,10.10.1.12`로 실행, 리포트에 기록
- 템플릿에 cloud-init이 없으면 Docker 미설치 → `deploy.sh`가 SSH로 다시 설치하므로 대부분 자동 해결
- 실제 오류가 나면 **오류 메시지와 해결 과정을 ai-log.md "AI가 틀린 사례"에 추가**(평가 ⑥)

## 6. Claude Code가 지킬 규칙 (CLAUDE.md 요약)
- `cloudstack.env`, `terraform.tfvars`, `config/.env`, `*.tfstate`의 **내용을 읽거나 출력하지 않는다**.
- `terraform apply` / `destroy`는 **사람이 직접** 실행한다. Claude는 plan까지, 결과 해석·코드 수정을 돕는다.
- 콘솔 수동 생성 금지(장애 주입용 VM Stop, API 키 발급은 예외). 모든 자원은 terraform 코드로.
- 사용자는 초보 기준 안내를 원함: 단계마다 **어디서 무엇을 누르고/입력하고, 성공하면 무엇이 보이는지**, 그리고 **전체 진행률(%)**을 알려 준다. 📸 캡처 지점은 GUIDE.md 체크리스트 이름을 따른다.
- 커밋 전 `git status`로 시크릿 파일이 없는지 확인.

## 7. 주요 파일 지도
| 파일 | 역할 |
|---|---|
| docs/GUIDE.md | 단계별 실행 가이드 + 📸 캡처 체크리스트 + 진행률 |
| docs/REPORT.md | 리포트(설계 부분 작성됨, `( )` 칸은 측정 후 채움) |
| ai-log.md | AI 활용 기록(틀린 사례 4건 작성됨) |
| terraform/*.tf, terraform.tfvars.example | 인프라 코드, 프로필 A/B 예시 |
| scripts/deploy.sh | VM에 앱 배포 (`all/db/replica/brokers/monitoring/loadgen/check`) |
| scenarios/S1_장애.md, S4_보안사고.md | 시나리오 절차·기록 양식 |
| tests/load/README.md, check_loss.sql, api_load.js | 부하 테스트 절차 |
