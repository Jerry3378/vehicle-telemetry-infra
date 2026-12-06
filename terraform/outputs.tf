output "name_prefix" {
  description = "자원 이름 접두사"
  value       = local.name_prefix
}

output "lb_public_ip" {
  description = "장치·시뮬레이터가 접속할 LB 공인 IP (MQTT·API). 캡처 시 마스킹"
  value       = cloudstack_ipaddress.lb.ip_address
}

output "mgmt_public_ip" {
  description = "관리 진입점(모니터링 겸 배스천) 공인 IP. 캡처 시 마스킹"
  value       = cloudstack_ipaddress.mgmt.ip_address
}

output "grafana_url" {
  description = "Grafana 주소 (관리 CIDR에서만 접근)"
  value       = "http://${cloudstack_ipaddress.mgmt.ip_address}:${var.grafana_port}"
}

output "private_ips" {
  description = "VM별 사설 IP (config/, Prometheus 대상, deploy.sh에서 사용)"
  value       = { for k, v in cloudstack_instance.vm : k => v.ip_address }
}

output "broker_names" {
  description = "LB 멤버 브로커 VM 이름"
  value       = keys(local.brokers)
}

output "ssh_examples" {
  description = "배스천(monitoring)을 거쳐 내부 VM에 SSH 하는 예시"
  value = {
    bastion = "ssh ${var.ssh_user}@${cloudstack_ipaddress.mgmt.ip_address}"
    jump    = "ssh -J ${var.ssh_user}@${cloudstack_ipaddress.mgmt.ip_address} ${var.ssh_user}@<private_ip>"
  }
}

output "network_ids" {
  description = "티어별 네트워크 ID"
  value       = { for k, v in cloudstack_network.tier : k => v.id }
}

output "egress_mode" {
  description = "현재 egress 정책 (S4 전후 비교용)"
  value       = var.restrict_egress ? "restricted" : "open"
}

output "deploy_env" {
  description = "scripts/deploy.sh가 읽는 셸 변수 (terraform output -raw deploy_env > ../config/inventory.env)"
  value       = <<-EOT
    SSH_USER=${var.ssh_user}
    BASTION=${cloudstack_ipaddress.mgmt.ip_address}
    LB_IP=${cloudstack_ipaddress.lb.ip_address}
    BROKERS="${join(" ", [for k, _ in local.brokers : "${k}=${cloudstack_instance.vm[k].ip_address}"])}"
    DB_IP=${cloudstack_instance.vm["db"].ip_address}
    DB_REPLICA_IP=${var.enable_db_replica ? cloudstack_instance.vm["db-replica"].ip_address : ""}
    MONITORING_IP=${cloudstack_instance.vm["monitoring"].ip_address}
    LOADGEN_IP=${var.enable_loadgen ? cloudstack_instance.vm["loadgen"].ip_address : ""}
    DATA_TIER_CIDR=${var.tier_cidrs.data}
  EOT
}
