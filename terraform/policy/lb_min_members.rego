package main

import rego.v1

# 규칙 4: LB 규칙 멤버는 2대 이상 (SPOF 금지, 가용성 2순위)
# member_ids는 plan 시점에 값을 모를 수 있으므로, 알려진 경우에만 검사합니다.
deny contains msg if {
	rc := input.resource_changes[_]
	rc.type == "cloudstack_loadbalancer_rule"
	not rc.change.actions == ["delete"]
	members := rc.change.after.member_ids
	is_array(members)
	count(members) < 2
	msg := sprintf("%s: LB 멤버가 %d대뿐입니다 (최소 2대)", [rc.address, count(members)])
}
