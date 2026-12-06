package main

import rego.v1

# 규칙 2: 모든 VM에 Project, Environment, Owner 태그 (소유자·비용 추적)
required_keys := {"Project", "Environment", "Owner"}

deny contains msg if {
	rc := input.resource_changes[_]
	rc.type == "cloudstack_instance"
	not rc.change.actions == ["delete"]
	tags := object.get(rc.change.after, "tags", {})
	missing := required_keys - {k | tags[k]}
	count(missing) > 0
	msg := sprintf("%s: 필수 태그 누락 %v", [rc.address, missing])
}
