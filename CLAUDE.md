# AI 작업 지침

AI 도구(Claude Code 등)가 이 저장소에서 작업할 때 따르는 규칙입니다. 안내서 5장 "설계와 지침을 먼저 정해 두고 활용"에 해당하며, ai-log.md에 이 파일을 사용한 사실을 적습니다.

## 반드시 지킬 것
- 실제 API 키, 비밀번호, tfvars 값, tfstate, kubeconfig를 읽거나 출력하거나 커밋하지 않는다.
- `terraform apply`, `destroy`는 실행하지 않는다. plan까지만 만들고 사람이 확인 후 실행한다.
- 콘솔 수동 생성을 제안하지 않는다. 모든 인프라 자원은 terraform/ 안의 코드로 만든다.
- 변수는 variables.tf, 출력은 outputs.tf에 둔다. 새 변수는 terraform.tfvars.example에도 예시를 추가한다.
- 모든 변수·출력에 description을 단다. 이름은 snake_case.

## 통과 조건 (변경마다)
1. `terraform fmt -check -recursive`
2. `terraform validate`
3. `tflint --recursive`
4. `checkov -d . --config-file .checkov.yaml` 새 실패 없음 (조치 안 한 항목은 사유 기록)
5. `terraform test` (가짜 provider로 구성 로직 검사), `conftest verify --policy policy/` (정책 자체 시험)
6. `conftest test plan.json --policy policy/` 통과 (VPN에서 plan 만든 뒤)

## 설계 원칙
- 클라우드는 Solid Cloud = **Apache CloudStack** (2026-12-04 대시보드로 확인. 처음엔 OpenStack으로 잘못 가정했음).
  provider는 cloudstack/cloudstack ~> 0.7.0. 자격 증명은 CLOUDSTACK_API_URL/API_KEY/SECRET_KEY 환경 변수로만 주입한다.
- 관리 포트(22, 3389)는 admin_cidr_blocks에만 연다. 0.0.0.0/0 금지.
- VPC 1개, 티어 3개(app/data/mgmt). 티어 사이 접근은 Network ACL로 최소한만 연다. 공인 IP는 LB용·관리용 2개만.
- 브로커·DB는 host anti-affinity 그룹으로 서로 다른 호스트에 둔다.
- 모든 VM에 Project, Environment, Owner 태그. VM은 expunge=true.
- VM 크기·개수는 변수로만 바꾼다(증설 전/후 프로필은 terraform.tfvars.example 참고).
- 앱 설정 파일은 config/, 비밀번호는 config/.env(커밋 금지)에서만 읽는다.
