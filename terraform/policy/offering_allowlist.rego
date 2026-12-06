package main

import rego.v1

# 규칙 3: 허용 목록 밖 compute offering 금지 (할당량·비용 상한)
# 콘솔 > Service offerings에서 실제 이름을 확인해 목록을 맞춥니다.
# Solid Cloud(DKU) 실제 이름 (2026-12-07 콘솔 확인): Small 1C/2G, Medium 2C/4G, Large 4C/8G, XLarge 8C/16G, Custom
# XLarge·Custom은 한도·비용 상한을 넘기기 쉬워 금지
allowed_offerings := {"Small", "Medium", "Large"}

deny contains msg if {
	rc := input.resource_changes[_]
	rc.type == "cloudstack_instance"
	not rc.change.actions == ["delete"]
	o := rc.change.after.service_offering
	not allowed_offerings[o]
	msg := sprintf("%s: offering '%s'는 허용 목록 밖입니다", [rc.address, o])
}
