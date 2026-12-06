# Policy as Code

직접 정한 규칙으로 코드를 검사합니다. 안내서 2장 "권장" 항목이며 ⑤ 보안 2점과 연결됩니다.
CloudStack은 Checkov 기본 검사가 없어서 두 도구를 나눠 씁니다.

| # | 규칙 | Conftest (plan.json, 값 기준) | Checkov (코드 기준) | 근거 |
|---|---|---|---|---|
| 1 | 관리 포트(22·3389)나 전체 프로토콜을 0.0.0.0/0에 여는 ingress ACL 금지 (포트 범위 포함) | no_open_admin.rego | CKV2_CUSTOM_1 (LB로 22 노출 금지) | 최소 권한 |
| 2 | VM 필수 태그 Project/Environment/Owner | required_tags.rego | CKV2_CUSTOM_2 (tags 존재) | 소유자·비용 추적 |
| 3 | 허용 목록 밖 compute offering 금지 | offering_allowlist.rego | | 할당량·비용 상한 |
| 4 | LB 멤버 2대 이상 | lb_min_members.rego | | SPOF 금지 |
| 5 | VM expunge=true | | CKV2_CUSTOM_3 | destroy 후 한도 반환, 재현성 |

## 1) 규칙 자체 시험 (자격 증명 없이)
```bash
cd terraform
conftest verify --policy policy/        # policy/tests/policy_test.rego: 일부러 어긴 입력 9건이 걸러지는지
terraform test                          # tests/config.tftest.hcl: 가짜 provider로 구성 로직 4건 검사
checkov -d . --config-file .checkov.yaml
```

## 2) 실제 plan 결과 검사 (VPN·API 키 필요)
```bash
cd terraform
terraform plan -out tfplan
terraform show -json tfplan > plan.json   # plan.json은 .gitignore로 제외
conftest test plan.json --policy policy/
```

**증빙**: `conftest verify` 결과와, 일부러 `admin_cidr_blocks`에 넣지 않고 ACL 규칙의 cidr를 0.0.0.0/0으로 바꿔 본 plan이 `conftest test`에서 실패하는 화면을 `evidence/`에 캡처합니다.
