# Solid Cloud = Apache CloudStack (2026-12-04 콘솔 대시보드로 확인).
# 처음엔 OpenStack으로 가정했으나 틀려서 CloudStack provider로 교체했습니다. (ai-log.md 사례 1)
terraform {
  required_version = ">= 1.6.0"

  required_providers {
    cloudstack = {
      source = "cloudstack/cloudstack"
      # 강의 자료 기준 0.5.x로 고정 (2026-12-07)
      #   0.7.0은 학교 계정에서 LB 규칙 생성·삭제 때 crash(panic): LB 규칙 Read가 listAutoScaleVmGroups를 호출하는데
      #   학생 계정은 이 API가 막혀 있어 nil을 그대로 사용함 (resource_cloudstack_loadbalancer_rule.go:274). ai-log 참고
      version = "~> 0.5.0"
    }
  }

  # state는 로컬에 두고 .gitignore로 제외합니다.
}
