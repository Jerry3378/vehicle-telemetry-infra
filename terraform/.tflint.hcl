# tflint 설정. 실행: tflint --init && tflint --recursive
# CloudStack 전용 tflint 규칙 세트는 없어서 Terraform 공통 규칙을 씁니다. 보안 점검은 Checkov로 보완합니다.
config {
  call_module_type = "local"
}

plugin "terraform" {
  enabled = true
  preset  = "recommended"
}

rule "terraform_naming_convention" {
  enabled = true
}

rule "terraform_documented_variables" {
  enabled = true
}

rule "terraform_documented_outputs" {
  enabled = true
}

rule "terraform_standard_module_structure" {
  enabled = true
}
