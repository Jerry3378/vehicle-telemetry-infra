package main

import rego.v1

# conftest verify --policy policy/ 로 실행. 일부러 규칙을 어긴 입력이 실제로 걸러지는지 시험합니다.

acl(rules) := {"resource_changes": [{
	"address": "cloudstack_network_acl_rule.tier[\"mgmt\"]",
	"type": "cloudstack_network_acl_rule",
	"change": {"actions": ["create"], "after": {"rule": rules}},
}]}

vm(tags, offering) := {"resource_changes": [{
	"address": "cloudstack_instance.vm[\"broker-1\"]",
	"type": "cloudstack_instance",
	"change": {"actions": ["create"], "after": {"tags": tags, "service_offering": offering}},
}]}

good_tags := {"Project": "p", "Environment": "dev", "Owner": "me"}

test_ssh_open_to_world_denied if {
	count(deny) > 0 with input as acl([{"rule_number": 10, "action": "allow", "protocol": "tcp", "port": "22", "cidr_list": ["0.0.0.0/0"], "traffic_type": "ingress"}])
}

# provider 0.5.x 표기 (ports 목록, rule_number 없음)
test_ssh_open_to_world_denied_ports_list if {
	count(deny) > 0 with input as acl([{"action": "allow", "protocol": "tcp", "ports": ["22"], "cidr_list": ["0.0.0.0/0"], "traffic_type": "ingress"}])
}

test_ssh_from_vpn_allowed_ports_list if {
	count(deny) == 0 with input as acl([{"action": "allow", "protocol": "tcp", "ports": ["22"], "cidr_list": ["10.8.0.0/16"], "traffic_type": "ingress"}])
}

test_port_range_covering_ssh_denied if {
	count(deny) > 0 with input as acl([{"rule_number": 10, "action": "allow", "protocol": "tcp", "port": "1-1024", "cidr_list": ["0.0.0.0/0"], "traffic_type": "ingress"}])
}

test_all_protocol_open_denied if {
	count(deny) > 0 with input as acl([{"rule_number": 10, "action": "allow", "protocol": "all", "cidr_list": ["0.0.0.0/0"], "traffic_type": "ingress"}])
}

test_ssh_from_vpn_allowed if {
	count(deny) == 0 with input as acl([{"rule_number": 10, "action": "allow", "protocol": "tcp", "port": "22", "cidr_list": ["10.8.0.0/16"], "traffic_type": "ingress"}])
}

test_open_egress_not_flagged if {
	count(deny) == 0 with input as acl([{"rule_number": 900, "action": "allow", "protocol": "all", "cidr_list": ["0.0.0.0/0"], "traffic_type": "egress"}])
}

test_missing_owner_tag_denied if {
	count(deny) > 0 with input as vm({"Project": "p", "Environment": "dev"}, "Small")
}

test_big_offering_denied if {
	count(deny) > 0 with input as vm(good_tags, "XLarge")
}

test_good_vm_allowed if {
	count(deny) == 0 with input as vm(good_tags, "Small")
}

test_single_lb_member_denied if {
	count(deny) > 0 with input as {"resource_changes": [{
		"address": "cloudstack_loadbalancer_rule.broker[\"mqtt\"]",
		"type": "cloudstack_loadbalancer_rule",
		"change": {"actions": ["create"], "after": {"member_ids": ["only-one"]}},
	}]}
}
