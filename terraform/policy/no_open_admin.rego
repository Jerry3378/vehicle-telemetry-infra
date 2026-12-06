package main

import rego.v1

# 규칙 1: 관리 포트(22, 3389)나 전체 프로토콜을 0.0.0.0/0에 여는 ingress ACL 금지
admin_ports := {22, 3389}

open_cidrs := {"0.0.0.0/0", "::/0"}

# port 비어 있음 = 모든 포트, "a-b" = 범위, "n" = 단일 포트
covers_port(rule, _) if rule.protocol == "all"

covers_port(rule, _) if {
	rule.protocol in {"tcp", "udp"}
	object.get(rule, "port", "") in {"", null}
}

covers_port(rule, p) if {
	parts := split(rule.port, "-")
	count(parts) == 2
	to_number(parts[0]) <= p
	p <= to_number(parts[1])
}

covers_port(rule, p) if {
	not contains(rule.port, "-")
	to_number(rule.port) == p
}

deny contains msg if {
	rc := input.resource_changes[_]
	rc.type == "cloudstack_network_acl_ruleset"
	rule := rc.change.after.rule[_]
	object.get(rule, "traffic_type", "ingress") == "ingress"
	object.get(rule, "action", "allow") == "allow"
	cidr := rule.cidr_list[_]
	open_cidrs[cidr]
	p := admin_ports[_]
	covers_port(rule, p)
	msg := sprintf("%s: 관리 포트 %d이(가) %s에 열려 있습니다 (rule %v)", [rc.address, p, cidr, rule.rule_number])
}
