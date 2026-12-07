# ─────────────────────────────────────────────────────────────
# 네트워크 (② 네트워크와 접근 경로 분리, ⑤ 접근 제어)
#
#   인터넷/VPN ── [VPC 가상 라우터: Source NAT, LB, 포트포워딩, Network ACL]
#                   ├── app  티어 (tier_cidrs.app)  : broker-1, broker-2 (Mosquitto + 수집기)
#                   ├── data 티어 (tier_cidrs.data) : db (PostgreSQL), db-replica(선택)
#                   └── mgmt 티어 (tier_cidrs.mgmt) : monitoring(Prometheus·Grafana·배스천), loadgen(선택)
#
# CloudStack VPC에는 보안 그룹이 없고, 티어마다 붙는 Network ACL이 방화벽 역할을 합니다.
# ACL은 "티어로 들어오는 트래픽(ingress)"과 "티어에서 나가는 트래픽(egress)"을 규칙 번호 순으로 검사합니다.
# 계층을 건너뛴 접근(예: 장치 → DB 직접, app → mgmt)이 막히도록 출발지를 티어 대역으로 좁혔습니다.
# 같은 티어 안 VM끼리의 통신은 ACL 대상이 아닙니다.
# ─────────────────────────────────────────────────────────────

resource "cloudstack_vpc" "main" {
  name         = "${local.name_prefix}-vpc"
  display_text = "telemetry VPC (${var.environment})"
  cidr         = var.vpc_cidr
  vpc_offering = var.vpc_offering
  zone         = var.zone
  tags         = local.common_tags
}

locals {
  tiers = ["app", "data", "mgmt"]

  icmp_from_vpc = { num = 90, action = "allow", protocol = "icmp", cidrs = [var.vpc_cidr], port = null, traffic = "ingress" }

  # restrict_egress=false: 모든 egress 허용 (초기 구성, S4 재현 전 상태)
  # restrict_egress=true : app·data 티어는 VPC 내부·DNS·NTP만. 인터넷으로 나가는 새 연결은 차단 (S4 개선)
  #   응답 트래픽(이미 맺은 연결)은 가상 라우터가 상태 추적으로 허용합니다.
  #   mgmt 티어(모니터링·배스천)는 패키지 설치를 위해 항상 egress를 허용합니다.
  egress_open = [
    { num = 900, action = "allow", protocol = "all", cidrs = ["0.0.0.0/0"], port = null, traffic = "egress" },
  ]
  egress_restricted = {
    app = [
      { num = 800, action = "allow", protocol = "tcp", cidrs = [var.tier_cidrs.data], port = tostring(var.db_port), traffic = "egress" },
      { num = 810, action = "allow", protocol = "udp", cidrs = ["0.0.0.0/0"], port = "53", traffic = "egress" },
      { num = 820, action = "allow", protocol = "udp", cidrs = ["0.0.0.0/0"], port = "123", traffic = "egress" },
      { num = 900, action = "deny", protocol = "all", cidrs = ["0.0.0.0/0"], port = null, traffic = "egress" },
    ]
    data = [
      { num = 810, action = "allow", protocol = "udp", cidrs = ["0.0.0.0/0"], port = "53", traffic = "egress" },
      { num = 820, action = "allow", protocol = "udp", cidrs = ["0.0.0.0/0"], port = "123", traffic = "egress" },
      { num = 900, action = "deny", protocol = "all", cidrs = ["0.0.0.0/0"], port = null, traffic = "egress" },
    ]
  }

  acl_rules = {
    app = concat([
      # 장치(VPN 대역) → LB → 브로커. VPC 내부(가상 라우터 LB, loadgen)도 허용
      { num = 10, action = "allow", protocol = "tcp", cidrs = var.client_cidr_blocks, port = tostring(var.mqtt_port), traffic = "ingress" },
      { num = 11, action = "allow", protocol = "tcp", cidrs = [var.vpc_cidr], port = tostring(var.mqtt_port), traffic = "ingress" },
      # 조회 API·헬스 체크·/metrics
      { num = 20, action = "allow", protocol = "tcp", cidrs = var.client_cidr_blocks, port = tostring(var.api_port), traffic = "ingress" },
      { num = 21, action = "allow", protocol = "tcp", cidrs = [var.vpc_cidr], port = tostring(var.api_port), traffic = "ingress" },
      # 관리: mgmt 티어(배스천)에서만 SSH, 모니터링에서만 node_exporter
      { num = 30, action = "allow", protocol = "tcp", cidrs = [var.tier_cidrs.mgmt], port = "22", traffic = "ingress" },
      { num = 40, action = "allow", protocol = "tcp", cidrs = [var.tier_cidrs.mgmt], port = "9100", traffic = "ingress" },
      local.icmp_from_vpc,
    ], var.restrict_egress ? local.egress_restricted.app : local.egress_open)

    data = concat([
      # 수집기(app 티어)만 DB 접속. 복제는 같은 티어라 ACL 대상 아님
      { num = 10, action = "allow", protocol = "tcp", cidrs = [var.tier_cidrs.app], port = tostring(var.db_port), traffic = "ingress" },
      { num = 30, action = "allow", protocol = "tcp", cidrs = [var.tier_cidrs.mgmt], port = "22", traffic = "ingress" },
      { num = 40, action = "allow", protocol = "tcp", cidrs = [var.tier_cidrs.mgmt], port = "9100", traffic = "ingress" },
      { num = 41, action = "allow", protocol = "tcp", cidrs = [var.tier_cidrs.mgmt], port = "9187", traffic = "ingress" },
      local.icmp_from_vpc,
    ], var.restrict_egress ? local.egress_restricted.data : local.egress_open)

    mgmt = concat([
      # 관리 공인 IP 포트포워딩으로 들어오는 SSH·Grafana. 관리 CIDR(VPN)만
      { num = 10, action = "allow", protocol = "tcp", cidrs = var.admin_cidr_blocks, port = "22", traffic = "ingress" },
      { num = 20, action = "allow", protocol = "tcp", cidrs = var.admin_cidr_blocks, port = tostring(var.grafana_port), traffic = "ingress" },
      local.icmp_from_vpc,
      ], var.s4_lab_c2_port == null ? [] : [
      # S4 실습 전용: 모니터링 VM의 "모의 외부 서버(fake-c2)"로 app 티어가 나갈 수 있는지 시험
      { num = 30, action = "allow", protocol = "tcp", cidrs = [var.tier_cidrs.app], port = tostring(var.s4_lab_c2_port), traffic = "ingress" },
    ], local.egress_open)
  }
}

resource "cloudstack_network_acl" "tier" {
  for_each = toset(local.tiers)

  name        = "${local.name_prefix}-${each.key}-acl"
  description = "ACL for ${each.key} tier"
  vpc_id      = cloudstack_vpc.main.id
}

# provider 0.5.x(강의 자료 기준)의 cloudstack_network_acl_rule 사용.
#   0.5.x는 규칙 번호(rule_number)·설명을 지정할 수 없고 rule이 집합(set)이라 순서가 보장되지 않습니다.
#   그래서 이 리소스에는 "deny" 규칙을 넣지 않습니다(허용 규칙보다 먼저 평가되면 정상 트래픽까지 막힘).
#   ingress는 목록 끝의 기본 거부로 막히지만, egress는 기본 거부가 없었음(S4 실측) → 아래 egress_deny 리소스.
#   locals의 num 값은 문서·리포트에서 규칙을 가리키는 번호로만 씁니다.
resource "cloudstack_network_acl_rule" "tier" {
  for_each = toset(local.tiers)

  acl_id = cloudstack_network_acl.tier[each.key].id

  dynamic "rule" {
    for_each = [for r in local.acl_rules[each.key] : r if r.action == "allow"]
    content {
      action       = rule.value.action
      protocol     = rule.value.protocol
      cidr_list    = rule.value.cidrs
      ports        = (rule.value.protocol == "tcp" || rule.value.protocol == "udp") && rule.value.port != null ? [rule.value.port] : null
      icmp_type    = rule.value.protocol == "icmp" ? -1 : null
      icmp_code    = rule.value.protocol == "icmp" ? -1 : null
      traffic_type = rule.value.traffic
    }
  }
}

# restrict_egress=true 일 때 app·data 티어 egress "전부 거부" 규칙.
#   12/7 S4 실측: 허용 규칙만 남기면 기본 거부가 egress에는 적용되지 않아 인터넷(1.1.1.1:443, google 200)과
#   다른 티어로의 유출이 그대로 나갔음. 그래서 거부 규칙을 명시합니다.
#   0.5.x는 규칙 번호를 지정할 수 없으므로 "별도 리소스 + depends_on"으로 허용 규칙보다 나중에 만들어
#   CloudStack이 더 큰 번호(= 나중에 평가)를 붙이게 합니다.
resource "cloudstack_network_acl_rule" "egress_deny" {
  for_each = var.restrict_egress ? toset(["app", "data"]) : toset([])

  acl_id = cloudstack_network_acl.tier[each.key].id

  rule {
    action       = "deny"
    protocol     = "all"
    cidr_list    = ["0.0.0.0/0"]
    traffic_type = "egress"
  }

  depends_on = [cloudstack_network_acl_rule.tier]
}

resource "cloudstack_network" "tier" {
  for_each = toset(local.tiers)

  name             = "${local.name_prefix}-${each.key}"
  display_text     = "${each.key} tier"
  cidr             = var.tier_cidrs[each.key]
  gateway          = cidrhost(var.tier_cidrs[each.key], 1)
  network_offering = var.tier_network_offering
  vpc_id           = cloudstack_vpc.main.id
  acl_id           = cloudstack_network_acl.tier[each.key].id
  zone             = var.zone
  tags             = local.common_tags
}
