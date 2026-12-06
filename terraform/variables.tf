# ── 공통 ──
variable "project_name" {
  description = "자원 이름 접두사로 쓰는 프로젝트 이름 (실제 회사·서비스명과 겹치지 않게)"
  type        = string

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{2,20}$", var.project_name))
    error_message = "project_name은 소문자로 시작하는 3~21자의 소문자·숫자·하이픈이어야 합니다."
  }
}

variable "environment" {
  description = "배포 환경 이름"
  type        = string
  default     = "dev"

  validation {
    condition     = contains(["dev", "stg", "prod"], var.environment)
    error_message = "environment는 dev, stg, prod 중 하나여야 합니다."
  }
}

variable "owner" {
  description = "필수 태그 Owner 값 (학번 대신 별칭 권장)"
  type        = string
}

variable "extra_tags" {
  description = "공통 태그에 덧붙일 키·값"
  type        = map(string)
  default     = {}
}

variable "api_timeout_seconds" {
  description = "CloudStack API 비동기 작업 대기 시간(초). VM 생성이 느리면 늘림"
  type        = number
  default     = 900
}

# ── 위치·이미지 ──
variable "zone" {
  description = "CloudStack zone 이름 (콘솔 > Zones)"
  type        = string
}

variable "template" {
  description = "VM 템플릿 이름 또는 ID (콘솔 > Images > Templates, 예: Ubuntu 22.04)"
  type        = string
}

variable "ssh_user" {
  description = "템플릿 기본 SSH 사용자 (출력값의 접속 예시에만 사용)"
  type        = string
  default     = "ubuntu"
}

variable "ssh_public_key" {
  description = "VM 접속용 SSH 공개키 (개인키는 절대 넣지 않음)"
  type        = string
}

# ── 네트워크 ──
variable "vpc_offering" {
  description = "VPC offering 이름 (콘솔 > Network > VPC 생성 화면에서 확인)"
  type        = string
  default     = "Default VPC offering"
}

variable "tier_network_offering" {
  description = "VPC 티어용 network offering. app 티어는 LB(Lb 서비스)가 있는 offering이어야 함"
  type        = string
  default     = "DefaultIsolatedNetworkOfferingForVpcNetworks"
}

variable "vpc_cidr" {
  description = "VPC 전체 대역"
  type        = string
  default     = "10.10.0.0/16"

  validation {
    condition     = can(cidrhost(var.vpc_cidr, 0))
    error_message = "vpc_cidr는 올바른 CIDR이어야 합니다."
  }
}

variable "tier_cidrs" {
  description = "티어별 대역. app=브로커·수집기, data=DB, mgmt=모니터링·배스천·부하 발생기"
  type = object({
    app  = string
    data = string
    mgmt = string
  })
  default = {
    app  = "10.10.1.0/24"
    data = "10.10.2.0/24"
    mgmt = "10.10.3.0/24"
  }
}

variable "admin_cidr_blocks" {
  description = "관리 접속(SSH, Grafana)을 허용할 CIDR (VPN 대역 등). 0.0.0.0/0 금지"
  type        = list(string)

  validation {
    condition     = length(var.admin_cidr_blocks) > 0 && alltrue([for c in var.admin_cidr_blocks : c != "0.0.0.0/0"])
    error_message = "admin_cidr_blocks는 1개 이상이어야 하고 0.0.0.0/0을 넣을 수 없습니다."
  }
}

variable "client_cidr_blocks" {
  description = "MQTT·API(LB)에 접속할 장치·시뮬레이터 대역. 기본은 VPN 대역"
  type        = list(string)

  validation {
    condition     = length(var.client_cidr_blocks) > 0
    error_message = "client_cidr_blocks에 최소 1개 CIDR이 필요합니다."
  }
}

variable "restrict_egress" {
  description = "true면 app·data 티어의 인터넷 egress를 막고 VPC 내부·DNS·NTP만 허용 (S4 개선). false면 전체 허용"
  type        = bool
  default     = false
}

variable "s4_lab_c2_port" {
  description = "S4 실습용. 숫자를 넣으면 app 티어 → 모니터링 VM의 모의 외부 서버(fake-c2) 포트를 엽니다. 실습이 끝나면 null"
  type        = number
  default     = null
}

# ── 서비스 포트 ──
variable "mqtt_port" {
  description = "장치가 접속하는 MQTT 포트 (Mosquitto 기본 1883)"
  type        = number
  default     = 1883
}

variable "api_port" {
  description = "수집기의 HTTP API·헬스 체크·/metrics 포트"
  type        = number
  default     = 8080
}

variable "db_port" {
  description = "PostgreSQL 포트"
  type        = number
  default     = 5432
}

variable "grafana_port" {
  description = "Grafana 포트 (관리 CIDR에서만, 관리 공인 IP로 포트포워딩)"
  type        = number
  default     = 3000
}

variable "lb_algorithm" {
  description = "LB 알고리즘. MQTT는 연결이 오래 유지되므로 leastconn 권장"
  type        = string
  default     = "leastconn"

  validation {
    condition     = contains(["roundrobin", "leastconn", "source"], var.lb_algorithm)
    error_message = "lb_algorithm은 roundrobin, leastconn, source 중 하나여야 합니다."
  }
}

# ── 컴퓨트 (VM 크기는 전부 변수: 증설 전/후 tfvars만 바꿔서 적용) ──
variable "service_offerings" {
  description = "역할별 compute offering 이름 (콘솔 > Service offerings > Compute offerings). policy/offering_allowlist.rego로 상한 검사"
  type = object({
    broker     = string
    db         = string
    monitoring = string
    loadgen    = string
  })
}

variable "root_disk_size_gb" {
  description = "역할별 루트 디스크 크기(GB). null이면 템플릿 기본 크기. 주 스토리지 한도 계산에 사용"
  type = object({
    broker     = optional(number)
    db         = optional(number)
    monitoring = optional(number)
    loadgen    = optional(number)
  })
  default = {}
}

variable "broker_count" {
  description = "LB 뒤에 둘 브로커(+수집기) VM 수"
  type        = number
  default     = 2

  validation {
    condition     = var.broker_count >= 2 && var.broker_count <= 4
    error_message = "broker_count는 이중화를 위해 2 이상, 할당량 때문에 4 이하여야 합니다."
  }
}

variable "enable_db_replica" {
  description = "PostgreSQL 스트리밍 복제 VM 생성 여부 (자원 증설 후 true 권장)"
  type        = bool
  default     = false
}

variable "enable_loadgen" {
  description = "부하 발생기(시뮬레이터) VM 생성 여부. false면 본인 PC에서 시뮬레이터 실행"
  type        = bool
  default     = false
}

variable "enable_anti_affinity" {
  description = "affinity group으로 같은 역할 VM을 다른 호스트에 배치할지. 학교 클라우드 학생 계정은 affinity API가 막혀 있어 false"
  type        = bool
  default     = false
}

variable "anti_affinity_type" {
  description = "같은 역할 VM을 다른 호스트에 두는 affinity group 유형. 호스트가 1대라 배치가 실패하면 'non-strict host anti-affinity'"
  type        = string
  default     = "host anti-affinity"

  validation {
    condition     = contains(["host anti-affinity", "non-strict host anti-affinity"], var.anti_affinity_type)
    error_message = "anti_affinity_type은 'host anti-affinity' 또는 'non-strict host anti-affinity'여야 합니다."
  }
}

# ── 스토리지 ──
variable "db_disk_offering" {
  description = "DB 데이터 디스크 offering 이름 (콘솔 > Service offerings > Disk offerings)"
  type        = string
}

variable "db_disk_size_gb" {
  description = "DB 데이터 디스크 크기(GB). 크기를 고르는 Custom offering일 때만 쓰임, 고정 크기 offering이면 null"
  type        = number
  default     = 10

  validation {
    condition     = var.db_disk_size_gb == null ? true : (var.db_disk_size_gb >= 5 && var.db_disk_size_gb <= 100)
    error_message = "db_disk_size_gb는 5~100 사이거나 null이어야 합니다."
  }
}
