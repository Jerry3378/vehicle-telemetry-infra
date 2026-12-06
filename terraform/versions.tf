# Solid Cloud = Apache CloudStack (2026-12-04 콘솔 대시보드로 확인).
# 처음엔 OpenStack으로 가정했으나 틀려서 CloudStack provider로 교체했습니다. (ai-log.md 사례 1)
terraform {
  required_version = ">= 1.6.0"

  required_providers {
    cloudstack = {
      source  = "cloudstack/cloudstack"
      version = "~> 0.7.0"
    }
  }

  # state는 로컬에 두고 .gitignore로 제외합니다.
}
