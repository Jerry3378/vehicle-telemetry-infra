# 처음부터 따라 하는 실행 가이드

이 문서는 **처음 해 보는 사람 기준**으로, 어디서 무엇을 누르고 어떤 명령을 치면 되는지, 그리고 **성공하면 무엇이 보이는지**를 순서대로 적었습니다.
각 단계 끝의 ✅ 줄이 보이면 다음 단계로 넘어가면 됩니다. 막히면 그 단계의 "자주 막히는 곳"을 먼저 보세요.

> 표기: `이렇게 생긴 글자`는 그대로 입력하는 명령입니다. `<꺾쇠>`는 본인 값으로 바꿉니다.
> 명령은 **Git Bash**(Windows) 또는 터미널(macOS/Linux)에서 입력합니다. PowerShell은 쓰지 않습니다.

---

## 전체 진행률

| # | 단계 | 비중 | 상태 | 예상 시간 | 권장 날짜 |
|---|---|---|---|---|---|
| 1 | 주제·요구사항·목표 수치 정하기 | 10% | ✅ 완료 | – | 11/24 |
| 2 | 설계와 코드 준비 (Terraform, 앱, 설정, 시나리오 절차) | 30% | ✅ 완료 | – | 12/4 |
| 3 | 내 PC 도구 설치, VPN, API 키, 콘솔 값 확인 | 5% | ⬜ | 1~2시간 | 12/5(토) |
| 4 | Terraform으로 인프라 만들기 + 지우고 다시 만들기(재현성) | 10% | ⬜ | 1~2시간 | 12/5(토) |
| 5 | 앱 배포와 동작 확인, 정적 분석·정책 캡처 | 5% | ⬜ | 1시간 | 12/5(토) |
| 6 | 부하 테스트, 백업·복구 측정 | 10% | ⬜ | 2~3시간 | 12/6(일) |
| 7 | S1 장애 시나리오 | 8% | ⬜ | 1~2시간 | 12/6(일) |
| 8 | S4 보안 사고 시나리오 | 8% | ⬜ | 1~2시간 | 12/7(월) 오전 |
| 9 | 리포트(REPORT.md·PDF), ai-log, README 채우기 | 12% | ⬜ | 4~5시간 | 12/7(월) |
| 10 | 제출 전 점검, zip 만들어 LMS 제출 | 2% | ⬜ | 30분 | 12/8(화) 오전 |

**지금 진행률: 40%** (1·2단계 완료). 단계를 끝낼 때마다 상태 칸을 ✅로 바꾸고 비중을 더하면 됩니다.
마감은 **12/8(화) 12:00**입니다. 12/5에 컴퓨트 한도가 **인스턴스 24, vCPU 24, 메모리 48GiB**로 증설되어 **VM 6대짜리 "프로필 B"로 바로 진행**합니다(DB 복제본·부하 발생기 VM 포함).

> 모든 단계에서 캡처를 남기세요. 근거 없는 설명은 0점입니다. 캡처는 `evidence/`에 `<절번호>_<내용>.png`로 저장하고, **IP·키·계정은 가립니다**.

---

## 3단계. 준비 (내 PC, VPN, API 키, 콘솔 값)  — 비중 5%

### 3-1. 프로그램 설치 (Windows 기준)
1. **Git for Windows** 설치: https://git-scm.com/download/win → 기본값으로 계속 Next. 설치 후 시작 메뉴에서 **Git Bash**를 엽니다.
2. **Terraform** 설치: 시작 메뉴에서 "PowerShell"을 열고(이것만 PowerShell) `winget install Hashicorp.Terraform` 입력. 끝나면 PowerShell을 닫습니다.
3. Git Bash를 새로 열고 확인:
   ```bash
   terraform -version
   ssh -V
   ```
   ✅ `Terraform v1.9.x`(1.7 이상이면 됨)와 `OpenSSH_...`가 보이면 성공.
4. (선택) 시뮬레이터를 내 PC에서 돌리려면 **Python 3.12**: https://www.python.org/downloads/ (설치 첫 화면에서 "Add python.exe to PATH" 체크).
   loadgen VM을 쓰면(증설 후) 필요 없습니다.

> macOS: `brew install terraform`. Linux: HashiCorp 안내대로 apt 설치. 나머지는 같습니다.

### 3-2. 과제 폴더 받기
프로젝트 파일의 `학번_이름_최종과제` 폴더를 내 PC로 내려받아 예: `C:\infra\학번_이름_최종과제`에 둡니다. 폴더 이름의 학번·이름은 제출 직전에 바꿔도 됩니다.
```bash
cd /c/infra/학번_이름_최종과제     # Git Bash에서 C:\ 는 /c/ 입니다
ls
```
✅ `README.md  app  config  docs  scenarios  scripts  terraform ...`가 보이면 성공.

**GitHub 공개(+2점)를 할 거라면 지금** 저장소를 만들고 push 해 두세요(시크릿 파일은 .gitignore가 막아 줍니다):
```bash
git init && git add . && git commit -m "초기 구성"
# GitHub에서 New repository(Public) 만든 뒤 화면에 나오는 git remote add ... / git push 두 줄 실행
```

### 3-3. SSH 키 만들기
```bash
ls ~/.ssh/id_ed25519.pub || ssh-keygen -t ed25519 -N "" -f ~/.ssh/id_ed25519
cat ~/.ssh/id_ed25519.pub
```
✅ `ssh-ed25519 AAAA... 이름@PC`로 시작하는 한 줄이 나오면 성공. 이 **공개키** 한 줄만 나중에 tfvars에 넣습니다. `id_ed25519`(.pub 없는 파일)는 개인키라 절대 공유·제출 금지.

### 3-4. VPN 연결하고 내 VPN 주소 대역 확인
1. 수업에서 안내받은 방법으로 Solid Cloud **VPN에 연결**합니다.
2. Git Bash에서 `ipconfig | grep -A4 -i -E "vpn|tap|wireguard|ppp"` (macOS는 `ifconfig`)로 VPN 어댑터의 IPv4 주소를 봅니다. 예: `10.8.3.27`.
3. 이 주소의 앞 두 칸으로 대역을 정합니다: `10.8.0.0/16`. → 이 값을 **admin_cidr_blocks**와 **client_cidr_blocks**에 씁니다.
   ✅ VPN 주소를 메모했으면 성공. (모르겠으면 주소만 알려 주세요. 대역을 같이 정해 드립니다.)

### 3-5. CloudStack API 키 발급
1. 브라우저로 Solid Cloud 콘솔에 로그인.
2. 오른쪽 위 **이름(학번 이름) 클릭 → Profile**(또는 "내 프로필") → 위쪽 버튼 중 **Generate keys**(열쇠 아이콘) → Yes.
3. 화면에 생긴 **API Key**와 **Secret Key**를 복사합니다.
4. 과제 폴더에 `cloudstack.env` 파일을 만듭니다(이 파일은 .gitignore 대상이라 커밋·제출되지 않음):
   ```bash
   cat > cloudstack.env <<'EOF'
   export CLOUDSTACK_API_URL="https://<콘솔 주소>/client/api"
   export CLOUDSTACK_API_KEY="<API Key>"
   export CLOUDSTACK_SECRET_KEY="<Secret Key>"
   EOF
   ```
   `<콘솔 주소>`는 브라우저 주소창의 도메인입니다(예: 콘솔이 `https://cloud.example.ac.kr/client/#/`면 `https://cloud.example.ac.kr/client/api`).
5. 확인: `source cloudstack.env && curl -s -o /dev/null -w "%{http_code}\n" "$CLOUDSTACK_API_URL"`
   ✅ `401`이나 `200`처럼 **숫자**가 나오면 주소는 맞습니다(000이면 VPN 연결이나 주소를 다시 확인).
> ⚠ API 키는 AI 대화, 캡처, 리포트에 절대 넣지 마세요(-10점).

### 3-6. 콘솔에서 이름 5개 확인 (tfvars에 넣을 값)
| 넣을 곳 | 콘솔 위치 | 예시 |
|---|---|---|
| `zone` | 왼쪽 메뉴 **Zones** (안 보이면 Compute > Instances > Add Instance 첫 화면) | `zone1` |
| `template` | **Images > Templates** 에서 Ubuntu 22.04(또는 24.04) 이름 | `Ubuntu-22.04` |
| `service_offerings` | **Service offerings > Compute offerings** 이름과 CPU·메모리 | `Small Instance`(1 vCPU/2GB) |
| `db_disk_offering` | **Service offerings > Disk offerings** (크기를 고르는 "Custom"이 있으면 그것) | `Custom` |
| `vpc_offering`, `tier_network_offering` | **Network > VPC > Add VPC** 화면의 VPC offering 드롭다운, VPC 안 **Add network(tier)** 화면의 Network offering 드롭다운 (확인만 하고 취소) | `Default VPC offering`, `DefaultIsolatedNetworkOfferingForVpcNetworks` |

✅ 다섯 가지 이름을 메모했으면 성공. 캡처해서 보내 주시면 tfvars를 대신 채워 드릴 수도 있습니다(키·IP는 가리고).

### 3-7. 자원 한도 확인 (12/5 증설 완료 → 기존 VM 삭제는 선택)
12/5 증설 후 한도와 이번 과제(프로필 B, VM 6대)에 필요한 양입니다.

| 항목 | 한도 | 기존 VM 3대가 쓰는 양 | 이번에 새로 필요 | 합계 | 판단 |
|---|---|---|---|---|---|
| 인스턴스 | 24 | 3 | 6 | 9 | 여유 |
| vCPU | 24 | 6 | 12 | 18 | 여유 |
| 메모리 | 48GiB | 12GiB | 24GiB | 36GiB | 여유 |
| 볼륨 | 24 | 6 | 8 (루트 6 + DB 데이터 2) | 14 | 여유 |
| 주 스토리지 | 360GiB | 120GiB | 약 140GiB (루트 20GiB 가정) | 약 260GiB | 여유 |

**결론: 기존 VM 3대는 지우지 않아도 됩니다.** S1 개선 때 브로커를 3대로 늘려도(vCPU 20, 볼륨 15, 약 280GiB) 한도 안입니다.

- (선택) 기존 VM(`lb-32221861` 등)이 이전 실습용이라 더 안 쓴다면, **Compute > Instances** → VM 선택 → **Destroy**(휴지통) → **Expunge 체크** → OK로 정리해도 됩니다. 다른 실습에 쓰는 거면 그대로 두세요.
- 기존 VM은 이번 과제 VPC와 따로 있어 서로 영향이 없습니다. 리포트의 자원·비용 계산에는 **이번 과제 VM 6대만** 넣습니다.
- 볼륨 스냅샷 한도(24)도 생겼으니, 6단계 백업 측정 때 DB 데이터 디스크 스냅샷을 추가 근거로 써도 됩니다(선택).

✅ 확인만 하면 끝. 바로 4단계로 갑니다.

**3단계 끝 → 진행률 45%**

---

## 4단계. Terraform으로 인프라 만들기  — 비중 10%

### 4-1. tfvars 작성
```bash
cd /c/infra/학번_이름_최종과제/terraform
cp terraform.tfvars.example terraform.tfvars
notepad terraform.tfvars        # macOS는 open -e terraform.tfvars
```
바꿀 곳: `owner`(별명), `zone`, `template`, `ssh_public_key`(3-3의 한 줄), `admin_cidr_blocks`·`client_cidr_blocks`(3-4), `service_offerings`(3-6 이름, **프로필 B**: 주석 처리된 B 블록을 살리고 A 블록 대신 사용), `db_disk_offering`.
`service_offerings`에 넣은 이름이 `policy/offering_allowlist.rego`의 목록에 없으면 그 파일 목록도 같은 이름으로 고칩니다.

### 4-2. 초기화와 검사
```bash
source ../cloudstack.env
terraform init
terraform fmt -check -recursive && terraform validate
terraform test
```
✅ `Terraform has been successfully initialized!`, `Success! The configuration is valid.`, `Success! 4 passed, 0 failed.` 세 줄이 보이면 성공. **이 화면을 캡처** → `evidence/4.3_fmt_validate_test.png`.

### 4-3. plan → 정책 검사 → apply
```bash
terraform plan -out tfplan
```
✅ 마지막에 `Plan: 2X to add, 0 to change, 0 to destroy.`(숫자는 약 25~30). 캡처 → `evidence/4.2_plan.png`.

(선택, 정책 점수용) conftest가 설치돼 있으면:
```bash
terraform show -json tfplan > plan.json && conftest test plan.json --policy policy/
```
✅ `X tests, X passed, 0 failures`.

```bash
time terraform apply tfplan
```
5~15분 걸립니다. ✅ `Apply complete! Resources: 2X added` 와 출력값(`lb_public_ip`, `mgmt_public_ip`, `grafana_url` …)이 나오면 성공. **걸린 시간(real)을 메모**하고 캡처 → `evidence/4.4_apply.png`(IP 가리기).
콘솔 **Network > VPC**에 `…-vpc`와 티어 3개, **Compute > Instances**에 VM 4대가 보이면 확인 끝.

**자주 막히는 곳**
- `Error: ... service offering ... not found` → 3-6의 이름 오타. 콘솔 이름을 그대로 복사.
- `affinity group ... Unable to create a deployment` → 호스트가 1대라 anti-affinity 불가. tfvars `anti_affinity_type = "non-strict host anti-affinity"`로 바꾸고 plan/apply 다시.
- `Insufficient ... capacity / resource limit` → 한도는 충분하므로 대부분 호스트 자체 용량 부족(학교 서버가 붐빔)입니다. 잠시 뒤 다시 apply, 그래도 안 되면 `enable_loadgen = false`(시뮬레이터는 내 PC)로 VM 1대를 줄여 apply.
- `cidrlist` 관련 오류(LB 규칙) → `lb.tf`의 `cidrlist = var.client_cidr_blocks` 줄을 지우고 다시(ACL이 같은 역할). 고친 사실을 ai-log에 기록.
- 에러 메시지를 복사해 보내 주시면 바로 봐 드립니다(키·IP는 지우고).

### 4-4. 접속 확인
```bash
terraform output -raw deploy_env > ../config/inventory.env
ssh ubuntu@$(terraform output -raw mgmt_public_ip) hostname
```
✅ `monitoring`이 출력되면 성공(처음엔 `yes` 입력). 접속 거부되면 템플릿 기본 사용자가 다를 수 있습니다(`root` 또는 `cloud-user`로 시도 후 tfvars `ssh_user` 수정).

### 4-5. 재현성: 지우고 다시 만들기 (5점짜리, 꼭)
```bash
time terraform destroy        # yes 입력
time terraform apply          # yes 입력
terraform output -raw deploy_env > ../config/inventory.env
```
✅ 두 명령 모두 성공 + 걸린 시간 메모 → 리포트 4.4에 "destroy X분, apply Y분" 기록, 캡처 `evidence/4.4_destroy_apply.png`.

**4단계 끝 → 진행률 55%**

---

## 5단계. 앱 배포와 동작 확인  — 비중 5%

### 5-1. 비밀번호 만들기 (처음 한 번)
```bash
cd /c/infra/학번_이름_최종과제
bash scripts/gen-secrets.sh
```
✅ `생성 완료: config/.env`. 이 파일은 제출·커밋 금지(자동 제외됨).

### 5-2. 배포
```bash
bash scripts/deploy.sh all
```
각 VM에 Docker를 깔고 컨테이너를 띄웁니다. 처음엔 10~20분 걸립니다.
✅ 마지막 `=== 상태 확인 ===`에서 브로커마다 `{"node": "broker-1", "mqtt": true, "db_recent": true, ...}`가 나오고 `완료.`가 보이면 성공.

### 5-3. 대시보드 열기
1. 브라우저에서 `terraform -chdir=terraform output -raw grafana_url`로 나온 주소 접속.
2. 아이디 `admin`, 비밀번호는 `config/.env`의 `GRAFANA_ADMIN_PASSWORD` 값.
3. 왼쪽 **Dashboards → Fleet Telemetry (수집·SLO)**.
✅ "살아 있는 수집기 2"가 보이면 성공.

### 5-4. 첫 데이터 보내 보기 (내 PC에서)
```bash
pip install paho-mqtt==2.1.0 prometheus-client==0.21.1
source config/.env && export MQTT_PASS="$DEVICE_PASS"
python app/simulator/simulator.py --hosts $(terraform -chdir=terraform output -raw lb_public_ip) --vehicles 100 --connections 5 --duration 60
curl http://$(terraform -chdir=terraform output -raw lb_public_ip):8080/api/vehicles/car00001/latest
```
✅ 5초마다 `sent 100.0/s acked 100.0/s conn 5/5`, 마지막 curl에 차량 JSON이 나오면 **서비스 동작 증거(4점)** 확보. 대시보드 캡처 → `evidence/4.1_service_working.png`.

### 5-5. 정적 분석·정책 캡처 (보안 점수)
도구 설치가 번거로우면 GitHub에 push 했을 때 **Actions 탭의 terraform-ci 결과**를 캡처해도 됩니다(fmt, validate, test, tflint, checkov, conftest verify, gitleaks가 모두 돌아감).
✅ Actions 초록 체크 캡처 → `evidence/5.2_ci.png`. 일부러 `admin_cidr_blocks` 대신 ACL 규칙에 `0.0.0.0/0`을 넣은 plan을 conftest로 검사해 **실패하는 화면**도 캡처 → `evidence/5.3_policy_deny.png`.

**5단계 끝 → 진행률 60%**

---

## 6단계. 부하 테스트와 백업·복구 측정  — 비중 10%
자세한 표는 [tests/load/README.md](../tests/load/README.md).
1. 시뮬레이터를 1,000대로: `--vehicles 1000 --connections 50 --duration 600 --run-id load1000`
   - 내 PC가 버거우면(acked가 1,000에 못 미침) 증설 후 loadgen VM에서 실행합니다.
2. 끝나면 DB 확인:
   ```bash
   source config/inventory.env
   ssh -J ubuntu@$BASTION ubuntu@$DB_IP "cd ~/fleet/config/db && sudo docker compose exec -T db psql -U telemetry -d telemetry" < tests/load/check_loss.sql
   ```
   ✅ `run_loss`의 `missing`이 0, p95_s가 2 이하면 목표 달성. 대시보드 캡처 `evidence/6.1_load1000.png`.
3. 2,000 / 3,000 … 으로 올리며 **어디서 먼저 한계가 오는지**(CPU, DB INSERT, 대기열) 기록 → 6.1 병목 분석.
4. 백업·복구(RPO·RTO):
   ```bash
   ssh -J ubuntu@$BASTION ubuntu@$DB_IP "ls -lt /srv/pgdata/backup | head -3"     # 5분마다 새 파일 = RPO ≤ 5분
   ```
   복구 시험(시간 재기): `time` 으로 새 DB `telemetry_restore`를 만들어 최신 덤프를 `pg_restore` 한 뒤 행 수 비교. 명령은 막히면 물어보세요. 소요 시간이 RTO입니다.

**6단계 끝 → 진행률 70%**

---

## 7단계. S1 장애 시나리오  — 비중 8%
[scenarios/S1_장애.md](../scenarios/S1_장애.md)의 3절 절차를 그대로 따라 A회차(keepalive 60), B회차(keepalive 5)를 합니다. 핵심 행동은 **콘솔 > Instances > broker-1 > Stop(Force)** 한 번입니다.
✅ 두 회차의 재접속 시간·유실·경보 시각을 5절 표에 채우고 캡처 4장을 남기면 끝.

**7단계 끝 → 진행률 78%**

---

## 8단계. S4 보안 사고 시나리오  — 비중 8%
[scenarios/S4_보안사고.md](../scenarios/S4_보안사고.md)의 3절 ①~⑦을 순서대로. 가짜 비밀번호와 본인 VM만 씁니다.
✅ 비밀번호 교체 후 유출 계정이 거절되는 로그, `restrict_egress = true` apply 후 `fake_exfil.sh`가 FAILED로 바뀌는 화면을 캡처하면 끝.

**8단계 끝 → 진행률 86%**

---

## 9단계. 리포트 쓰기  — 비중 12%
1. `docs/REPORT.md`의 각 절을 채웁니다. 이미 채워 둔 설계 설명(2·4·5장 일부)은 실제 값으로 고치기만 하면 됩니다.
2. 측정 표는 6~8단계에서 메모한 숫자를 그대로 옮깁니다.
3. `ai-log.md`에 이번에 AI가 틀린 사례 2건이 이미 적혀 있습니다(OpenStack 오판, Mosquitto 주석). 본인이 겪은 것을 더 적으면 좋습니다.
4. PDF 만들기: VS Code에서 REPORT.md 열기 → 확장 "Markdown PDF" 설치 → 마우스 오른쪽 **Markdown PDF: Export (pdf)** → `docs/REPORT.pdf`.
✅ REPORT.md와 REPORT.pdf 내용이 같으면 끝.

**9단계 끝 → 진행률 98%**

---

## 10단계. 제출  — 비중 2%
```bash
bash scripts/presubmit-check.sh
```
✅ `[통과]` 두 줄 + 누락 없음. 실패로 나온 파일은 zip에서 빼야 합니다(`terraform.tfvars`, `cloudstack.env`, `config/.env`, `config/inventory.env`, `.terraform/` 등).
1. 폴더 이름을 `학번_이름_최종과제`로 바꾼 뒤, 위 제외 파일이 없는 복사본을 zip으로 압축.
2. LMS에 **12/8(화) 12:00 전** 업로드. 늦으면 당일 23:59까지 20% 감점.
3. 과제가 끝나면 `terraform destroy`로 자원 정리.

**10단계 끝 → 진행률 100%** 🎉

---

## 부록: 자원 한도와 VM 크기
12/5 기준 한도: 인스턴스 24, vCPU 24, 메모리 48GiB, 볼륨 24, 주 스토리지 360GiB, 스냅샷 24.

| 프로필 | VM | vCPU | 메모리 | 볼륨 / 스토리지(루트 20GB 가정) | 언제 |
|---|---|---|---|---|---|
| A (최소) | broker×2, db, monitoring = 4대 | 6 | 12GiB | 5개 / 약 90GB | 학교 호스트 용량이 모자랄 때 |
| **B (권장, 지금)** | + db-replica, loadgen = 6대 | 12 | 24GiB | 8개 / 약 140GB | 기본 |
| B + 브로커 3대 | `broker_count = 3` | 14 | 28GiB | 9개 / 약 160GB | S1 개선 후 측정(N+1) |

기존 VM 3대(6코어, 12GiB)를 남겨도 B + 브로커 3대까지 vCPU 20/24, 메모리 40/48GiB라 컴퓨트는 들어갑니다.
VM 크기는 `service_offerings`만 바꾸면 되고, 바꾼 뒤 `terraform plan`으로 어떤 VM이 다시 만들어지는지 확인하고 apply 합니다.
