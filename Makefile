# 저장소 루트에서 실행. 도구 설치: terraform, tflint, checkov, conftest, gitleaks
# Solid Cloud(CloudStack): plan/apply는 VPN 연결 + CLOUDSTACK_* 환경 변수 필요. fmt/validate/test/lint/scan/verify는 오프라인 가능
TF_DIR := terraform

.PHONY: fmt validate test lint scan verify policy check secrets presubmit local-up local-test local-down

fmt:
	terraform -chdir=$(TF_DIR) fmt -check -recursive

validate:
	terraform -chdir=$(TF_DIR) init -backend=false -input=false >/dev/null
	terraform -chdir=$(TF_DIR) validate

test:
	terraform -chdir=$(TF_DIR) test

verify:
	conftest verify --policy $(TF_DIR)/policy

lint:
	cd $(TF_DIR) && tflint --init && tflint --recursive

scan:
	cd $(TF_DIR) && checkov -d . --config-file .checkov.yaml

# plan에는 VPN 연결, CloudStack API 키(환경 변수), terraform.tfvars가 필요합니다.
policy:
	cd $(TF_DIR) && terraform plan -out tfplan && terraform show -json tfplan > plan.json
	conftest test $(TF_DIR)/plan.json --policy $(TF_DIR)/policy

check: fmt validate test lint scan verify

secrets:
	gitleaks detect --source . --verbose

presubmit: check secrets
	bash scripts/presubmit-check.sh

# 로컬 Docker로 앱 흐름 확인 (클라우드 없이)
local-up:
	cd tests/local && docker compose --env-file ../../config/.env up -d --build

local-test:
	cd tests/local && docker compose --env-file ../../config/.env run --rm simulator --hosts broker-1,broker-2 --vehicles 500 --connections 20 --duration 60

local-down:
	cd tests/local && docker compose --env-file ../../config/.env down -v
