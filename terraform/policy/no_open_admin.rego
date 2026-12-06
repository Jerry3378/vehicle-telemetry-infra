package main

import rego.v1

# 규칙 1: 관리 포트(22, 3389)나 전체 프로토콜을 0.0.0.0/0에 여는 ingress ACL 금지
admin_ports := {22, 3389}

open_cidrs := {"0.0.0.0/0", "::/0"}

# 포트 표기: provider 0.5.x는 ports = ["22", "1-1024"] (목록), 0.6+는 port = "22" (문자열)
# 비어 있음 = 모든 포트, "a-b" = 범위, "n" = 단일 포트
ports_list(rule) := x if {
	x := rule.ports
	is_array(x)
} else := []

port_list(rule) := [rule.port] if {
	is_string(rule.port)
	rule.port != ""
} else := []

port_specs(rule) := array.concat(ports_list(rule), port_list(rule))

covers_port(rule, _) if rule.protocol == "all"

covers_port(rule, _) if {
	rule.protocol in {"tcp", "udp"}
	count(port_specs(rule)) == 0
}

covers_port(rule, p) if {
	some spec in port_specs(rule)
	parts := split(spec, "-")
	count(parts) == 2
	to_number(parts[0]) <= p
	p <= to_number(parts[1])
}

covers_port(rule, p) if {
	some spec in port_specs(rule)
	not contains(spec, "-")
	to_number(spec) == p
}

acl_types := {"cloudstack_network_acl_rule", "cloudstack_network_acl_ruleset"}

deny contains msg if {
	rc := input.resource_changes[_]
	acl_types[rc.type]
	rule := rc.change.after.rule[_]
	object.get(rule, "traffic_type", "ingress") == "ingress"
	object.get(rule, "action", "allow") == "allow"
	cidr := rule.cidr_list[_]
	open_cidrs[cidr]
	p := admin_ports[_]
	covers_port(rule, p)
	msg := sprintf("%s: 관리 포트 %d이(가) %s에 열려 있습니다 (rule %v)", [rc.address, p, cidr, object.get(rule, "rule_number", "-")])
}
