# 자격 증명은 코드와 tfvars에 쓰지 않습니다. 환경 변수로만 주입합니다.
#   export CLOUDSTACK_API_URL="https://<Solid Cloud 주소>/client/api"
#   export CLOUDSTACK_API_KEY="..."      # 콘솔 > 우측 상단 계정 > Generate keys
#   export CLOUDSTACK_SECRET_KEY="..."
# 위 값은 scripts/cloudstack.env(.gitignore 대상)에 두고 `source`해서 씁니다.
# Terraform 배포와 VM 접속은 VPN에 연결한 상태에서 진행합니다.
provider "cloudstack" {
  timeout = var.api_timeout_seconds
}
