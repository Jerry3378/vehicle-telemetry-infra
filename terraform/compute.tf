# ─────────────────────────────────────────────────────────────
# VM 구성 (Kubernetes 없이 VM + Docker Compose)
#
#   broker-1..N  app  티어  Mosquitto + 수집기(collector)   host anti-affinity (② 이중화)
#   db           data 티어  PostgreSQL 주 + 5분 주기 백업     데이터 디스크 별도
#   db-replica   data 티어  PostgreSQL 스트리밍 복제 (enable_db_replica)
#   monitoring   mgmt 티어  Prometheus + Grafana + 배스천 겸용
#   loadgen      mgmt 티어  차량 시뮬레이터 (enable_loadgen, 끄면 본인 PC에서 실행)
#
# 사설 IP는 고정합니다. 설정 파일(config/)과 Prometheus 대상이 IP를 그대로 쓰도록 하기 위해서입니다.
# VM 크기(service_offerings)·디스크 크기는 모두 변수라 증설 전/후 tfvars만 바꿔 적용합니다.
# ─────────────────────────────────────────────────────────────

resource "cloudstack_ssh_keypair" "admin" {
  name       = "${local.name_prefix}-admin"
  public_key = var.ssh_public_key
}

# 학교 Solid Cloud(DKU)는 학생 계정에 affinity group API(listAffinityGroups)를 열어 두지 않아
# 2026-12-07 첫 apply에서 실패함 → enable_anti_affinity=false(기본값)면 그룹을 만들지 않음.
resource "cloudstack_affinity_group" "broker" {
  count       = var.enable_anti_affinity ? 1 : 0
  name        = "${local.name_prefix}-broker-aa"
  description = "brokers on different hosts"
  type        = var.anti_affinity_type
}

resource "cloudstack_affinity_group" "db" {
  count       = var.enable_anti_affinity ? 1 : 0
  name        = "${local.name_prefix}-db-aa"
  description = "db primary/replica on different hosts"
  type        = var.anti_affinity_type
}

locals {
  brokers = {
    for i in range(var.broker_count) : "broker-${i + 1}" => {
      tier     = "app"
      host     = 11 + i
      role     = "broker"
      affinity = var.enable_anti_affinity ? cloudstack_affinity_group.broker[0].name : null
    }
  }

  dbs = merge(
    { "db" = { tier = "data", host = 11, role = "db", affinity = var.enable_anti_affinity ? cloudstack_affinity_group.db[0].name : null } },
    var.enable_db_replica ? { "db-replica" = { tier = "data", host = 12, role = "db", affinity = var.enable_anti_affinity ? cloudstack_affinity_group.db[0].name : null } } : {}
  )

  mgmt = merge(
    { "monitoring" = { tier = "mgmt", host = 11, role = "monitoring", affinity = null } },
    var.enable_loadgen ? { "loadgen" = { tier = "mgmt", host = 12, role = "loadgen", affinity = null } } : {}
  )

  servers = merge(local.brokers, local.dbs, local.mgmt)
}

resource "cloudstack_instance" "vm" {
  for_each = local.servers

  name                 = "${local.name_prefix}-${each.key}"
  display_name         = "${local.name_prefix}-${each.key}"
  service_offering     = var.service_offerings[each.value.role]
  template             = var.template
  zone                 = var.zone
  network_id           = cloudstack_network.tier[each.value.tier].id
  ip_address           = cidrhost(var.tier_cidrs[each.value.tier], each.value.host)
  keypair              = cloudstack_ssh_keypair.admin.name
  affinity_group_names = each.value.affinity == null ? null : [each.value.affinity]
  root_disk_size       = var.root_disk_size_gb[each.value.role]
  expunge              = true # destroy 시 바로 삭제해 주 스토리지·볼륨 한도를 돌려받음

  user_data = templatefile("${path.module}/templates/cloud-init.yaml.tftpl", {
    hostname = each.key
  })

  tags = merge(local.common_tags, { Role = each.value.role, Name = each.key })
}

# ── DB 데이터 디스크 (④ 백업·복구) ──
# VM을 다시 만들어도 데이터가 남도록 PostgreSQL 데이터는 별도 디스크(/srv/pgdata)에 둡니다.
resource "cloudstack_disk" "db_data" {
  for_each = local.dbs

  name               = "${local.name_prefix}-${each.key}-data"
  disk_offering      = var.db_disk_offering
  size               = var.db_disk_size_gb
  zone               = var.zone
  attach             = true
  virtual_machine_id = cloudstack_instance.vm[each.key].id
  tags               = merge(local.common_tags, { Role = "db-data" })
}
