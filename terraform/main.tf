locals {
  name_prefix = "${var.project_name}-${var.environment}"

  # CloudStack 자원 태그(key=value). Policy as Code(policy/required_tags.rego)에서
  # Project, Environment, Owner를 필수로 검사합니다.
  common_tags = merge({
    Project     = var.project_name
    Environment = var.environment
    Owner       = var.owner
    ManagedBy   = "terraform"
  }, var.extra_tags)
}

# ─────────────────────────────────────────────────────────────
# 서비스: 차량 텔레메트리 수집 (MQTT 브로커 2 + 수집기 + PostgreSQL + 모니터링)
# 클라우드: Solid Cloud (Apache CloudStack), VM + Docker Compose
#
#   network.tf  VPC 1개, 티어 3개(app/data/mgmt), 티어별 Network ACL
#   compute.tf  SSH 키, anti-affinity 그룹, VM (broker×2, db(+replica), monitoring, loadgen), DB 데이터 디스크
#   lb.tf       공인 IP 2개: LB용(MQTT 1883·API 8080 → broker×2), 관리용(SSH·Grafana 포트포워딩)
#
# 장치는 LB 공인 IP:1883으로 붙고, VPC 가상 라우터의 LB가 두 브로커 중 하나로 보냅니다.
# 각 브로커 VM의 수집기는 자기 브로커만 구독해 DB에 쓰므로, 브로커끼리 메시지를 주고받지 않아도
# 수집이 되고 한 대가 죽어도 나머지가 계속 받습니다. (S1 시나리오)
# 콘솔에서 만든 자원은 인정되지 않으므로 모든 자원을 이 폴더 코드로 만듭니다.
# ─────────────────────────────────────────────────────────────
