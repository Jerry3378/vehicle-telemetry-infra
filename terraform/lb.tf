# ─────────────────────────────────────────────────────────────
# 공인 IP, 로드 밸런서, 관리 접속 (② 부하 분산, 접근 경로 분리)
#
#   lb   공인 IP : MQTT(1883)·API(8080) → broker-1..N  (VPC 가상 라우터 LB, leastconn)
#   mgmt 공인 IP : SSH(22)·Grafana(3000) → monitoring   (포트포워딩, ACL로 관리 CIDR만)
#
# 별도 LB VM 없이 CloudStack 가상 라우터의 LB 규칙을 씁니다.
#   장점: VM 1대(=vCPU·메모리·스토리지) 절약, 라우터는 사용자 한도에 포함되지 않음
#   대가: 헬스 체크·타임아웃을 세밀하게 조정할 수 없음 → S1에서 실제 전환 시간을 측정해 확인
# ─────────────────────────────────────────────────────────────

resource "cloudstack_ipaddress" "lb" {
  vpc_id = cloudstack_vpc.main.id
  zone   = var.zone
  tags   = merge(local.common_tags, { Role = "lb" })
}

resource "cloudstack_ipaddress" "mgmt" {
  vpc_id = cloudstack_vpc.main.id
  zone   = var.zone
  tags   = merge(local.common_tags, { Role = "mgmt" })
}

locals {
  lb_ports = {
    mqtt = var.mqtt_port
    api  = var.api_port
  }
}

resource "cloudstack_loadbalancer_rule" "broker" {
  for_each = local.lb_ports

  name          = "${local.name_prefix}-${each.key}"
  description   = "${each.key} to brokers"
  ip_address_id = cloudstack_ipaddress.lb.id
  network_id    = cloudstack_network.tier["app"].id
  algorithm     = var.lb_algorithm
  protocol      = "tcp"
  public_port   = each.value
  private_port  = each.value
  # cidrlist(출발지 제한)는 provider 0.5.x에 없음 → app 티어 ACL(1883·8080은 client_cidr_blocks·VPC만)이 같은 역할
  member_ids = [for k, _ in local.brokers : cloudstack_instance.vm[k].id]
}

resource "cloudstack_port_forward" "mgmt" {
  ip_address_id = cloudstack_ipaddress.mgmt.id

  forward {
    protocol           = "tcp"
    public_port        = 22
    private_port       = 22
    virtual_machine_id = cloudstack_instance.vm["monitoring"].id
  }

  forward {
    protocol           = "tcp"
    public_port        = var.grafana_port
    private_port       = var.grafana_port
    virtual_machine_id = cloudstack_instance.vm["monitoring"].id
  }
}
