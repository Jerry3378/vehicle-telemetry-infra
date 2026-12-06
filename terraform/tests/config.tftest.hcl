# 자격 증명 없이 구성 로직을 (가짜 provider로 apply까지) 검사하는 테스트 (Terraform 1.7+ mock provider)
#   terraform init -backend=false && terraform test
# 실제 클라우드에 접속하지 않으므로 CI에서도 돌릴 수 있습니다.

mock_provider "cloudstack" {}

variables {
  project_name       = "fleetpulse"
  owner              = "tester"
  zone               = "zone1"
  template           = "Ubuntu-22.04"
  ssh_public_key     = "ssh-ed25519 AAAATEST test"
  admin_cidr_blocks  = ["10.8.0.0/16"]
  client_cidr_blocks = ["10.8.0.0/16"]
  db_disk_offering   = "Custom"
  service_offerings = {
    broker     = "Small Instance"
    db         = "Medium Instance"
    monitoring = "Medium Instance"
    loadgen    = "Small Instance"
  }
}

run "minimal_profile" {
  command = apply

  assert {
    condition     = length(cloudstack_instance.vm) == 4
    error_message = "증설 전 프로필은 VM 4대(broker×2, db, monitoring)여야 합니다."
  }

  assert {
    condition     = cloudstack_instance.vm["broker-1"].ip_address == "10.10.1.11" && cloudstack_instance.vm["db"].ip_address == "10.10.2.11"
    error_message = "고정 사설 IP 규칙이 깨졌습니다 (config/가 이 IP를 씀)."
  }

  assert {
    condition     = alltrue([for k, v in cloudstack_instance.vm : contains(keys(v.tags), "Owner") && contains(keys(v.tags), "Project")])
    error_message = "모든 VM에 Owner·Project 태그가 필요합니다."
  }

  assert {
    condition     = length(cloudstack_loadbalancer_rule.broker["mqtt"].member_ids) == 2
    error_message = "MQTT LB 규칙의 멤버는 브로커 2대여야 합니다."
  }
}

run "full_profile" {
  command = apply

  variables {
    enable_db_replica = true
    enable_loadgen    = true
  }

  assert {
    condition     = length(cloudstack_instance.vm) == 6 && length(cloudstack_disk.db_data) == 2
    error_message = "증설 후 프로필은 VM 6대, DB 디스크 2개여야 합니다."
  }
}

run "egress_restricted" {
  command = apply

  variables {
    restrict_egress = true
  }

  assert {
    condition     = anytrue([for r in cloudstack_network_acl_ruleset.tier["app"].rule : r.traffic_type == "egress" && r.action == "deny"])
    error_message = "restrict_egress=true면 app 티어에 egress deny 규칙이 있어야 합니다."
  }

  assert {
    condition     = !anytrue([for r in cloudstack_network_acl_ruleset.tier["app"].rule : r.traffic_type == "egress" && r.action == "allow" && contains(r.cidr_list, "0.0.0.0/0") && r.protocol == "all"])
    error_message = "restrict_egress=true인데 app 티어가 인터넷 전체로 열려 있습니다."
  }
}

run "reject_open_admin" {
  command = plan

  variables {
    admin_cidr_blocks = ["0.0.0.0/0"]
  }

  expect_failures = [var.admin_cidr_blocks]
}
