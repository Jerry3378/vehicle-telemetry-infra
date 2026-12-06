#!/usr/bin/env bash
# VM에 앱과 설정을 올리고 docker compose로 띄웁니다. 본인 PC(Git Bash, WSL, macOS, Linux)에서 VPN 연결 후 실행.
#
# 준비:
#   1) terraform apply 완료
#   2) terraform -chdir=terraform output -raw deploy_env > config/inventory.env
#   3) bash scripts/gen-secrets.sh            (config/.env 생성, 처음 한 번)
# 실행:
#   bash scripts/deploy.sh all                # 전체 (db → replica → brokers → monitoring → loadgen)
#   bash scripts/deploy.sh brokers            # 일부만: db | replica | brokers | monitoring | loadgen | check
# SSH 키: 기본 ~/.ssh/id_ed25519. 다른 키면 SSH_KEY=~/.ssh/다른키 bash scripts/deploy.sh all
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
[ -f config/inventory.env ] || { echo "config/inventory.env 가 없습니다. 위 '준비 2)'를 먼저 하세요."; exit 1; }
[ -f config/.env ] || { echo "config/.env 가 없습니다. bash scripts/gen-secrets.sh 를 먼저 하세요."; exit 1; }
# shellcheck disable=SC1091
source config/inventory.env
# shellcheck disable=SC1091
source config/.env

KEY="${SSH_KEY:-$HOME/.ssh/id_ed25519}"
VM_MTU="${VM_MTU:-1400}"   # 0이면 MTU 조정 안 함
SSH_BASE=(-i "$KEY" -o StrictHostKeyChecking=accept-new -o ConnectTimeout=30 -o ServerAliveInterval=15)
JUMP=(-J "$SSH_USER@$BASTION")

ssh_to() {  # ssh_to <사설IP 또는 bastion> <명령>
  local host="$1"; shift
  if [ "$host" = "bastion" ] || [ "$host" = "$MONITORING_IP" ]; then
    ssh "${SSH_BASE[@]}" "$SSH_USER@$BASTION" "$@"
  else
    ssh "${SSH_BASE[@]}" "${JUMP[@]}" "$SSH_USER@$host" "$@"
  fi
}

push() {  # push <host> <경로...> : 저장소 일부를 ~/fleet 아래로 복사
  local host="$1"; shift
  tar czf - "$@" | ssh_to "$host" "mkdir -p ~/fleet && tar xzf - -C ~/fleet"
}

fix_mtu() {  # 학교 클라우드 경로에서 1500바이트 패킷이 막혀 큰 다운로드가 멈추는 문제(TLS handshake timeout) 대응
  # NIC MTU를 낮추고, 컨테이너·빌드 트래픽도 TCP MSS를 줄이도록 설정. 재부팅 후에도 유지되게 systemd 서비스로 등록
  ssh_to "$1" "set -e
    nic=\$(ip route show default | awk '{print \$5; exit}')
    sudo tee /etc/systemd/system/fleet-mtu.service >/dev/null <<UNIT
[Unit]
Description=Lower MTU and clamp TCP MSS (cloud path MTU issue)
After=network-online.target
Wants=network-online.target
[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/usr/sbin/ip link set \$nic mtu $VM_MTU
ExecStart=/bin/sh -c 'iptables -t mangle -C POSTROUTING -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --clamp-mss-to-pmtu 2>/dev/null || iptables -t mangle -A POSTROUTING -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --clamp-mss-to-pmtu'
[Install]
WantedBy=multi-user.target
UNIT
    sudo systemctl daemon-reload
    sudo systemctl enable fleet-mtu.service >/dev/null 2>&1
    sudo systemctl restart fleet-mtu.service
    echo \"[MTU] \$nic \$(cat /sys/class/net/\$nic/mtu)\""
}

ensure_docker() {
  [ "$VM_MTU" = "0" ] || fix_mtu "$1"
  # 새로 만든 VM은 cloud-init이 apt로 Docker를 설치하는 중일 수 있으므로, 끝날 때까지 기다린 뒤 확인
  ssh_to "$1" 'set -e
    if command -v cloud-init >/dev/null; then echo "[cloud-init 끝날 때까지 대기]"; sudo cloud-init status --wait >/dev/null 2>&1 || true; fi
    if ! (command -v docker >/dev/null && docker compose version >/dev/null 2>&1); then
      echo "[docker 설치]"
      sudo apt-get -o DPkg::Lock::Timeout=600 update -qq
      sudo DEBIAN_FRONTEND=noninteractive apt-get -o DPkg::Lock::Timeout=600 install -y -qq docker.io docker-compose-v2 chrony
    fi
    sudo systemctl enable --now docker >/dev/null 2>&1 || true
    command -v docker >/dev/null || { echo "[docker 설치 실패] 위 apt 오류를 확인하세요"; exit 1; }'
}

prepare_data_disk() {  # DB 데이터 디스크를 /srv/pgdata에 포맷·마운트 (이미 되어 있으면 건너뜀)
  ssh_to "$1" 'set -e
    if mountpoint -q /srv/pgdata; then echo "[디스크] /srv/pgdata 이미 마운트됨"; exit 0; fi
    root=$(lsblk -no PKNAME "$(findmnt -no SOURCE /)" 2>/dev/null || true)
    dev=""
    for d in $(lsblk -dno NAME,TYPE | awk "\$2==\"disk\"{print \$1}"); do
      [ "$d" = "$root" ] && continue
      [ -z "$(lsblk -no MOUNTPOINT /dev/$d | tr -d "[:space:]")" ] && { dev=/dev/$d; break; }
    done
    [ -n "$dev" ] || { echo "[디스크] 데이터 디스크를 찾지 못했습니다 (lsblk 확인)"; exit 1; }
    sudo blkid "$dev" >/dev/null || sudo mkfs.ext4 -q -L pgdata "$dev"
    sudo mkdir -p /srv/pgdata
    grep -q "LABEL=pgdata" /etc/fstab || echo "LABEL=pgdata /srv/pgdata ext4 defaults,nofail 0 2" | sudo tee -a /etc/fstab >/dev/null
    sudo mount -a
    sudo mkdir -p /srv/pgdata/data /srv/pgdata/backup
    echo "[디스크] $dev → /srv/pgdata"'
}

compose_up() {  # compose_up <host> <config 하위 폴더> [추가 env 줄...]
  local host="$1" dir="$2"; shift 2
  local extra=""; for l in "$@"; do extra+="$l"$'\n'; done
  printf '%s' "$extra" | ssh_to "$host" "cat > ~/fleet/config/$dir/host.env && cd ~/fleet/config/$dir &&
    sudo docker compose --env-file ../.env --env-file host.env up -d --build --remove-orphans &&
    sudo docker compose --env-file ../.env --env-file host.env ps"
}

db_dsn() {
  local hosts="$DB_IP:5432"
  [ -n "${DB_REPLICA_IP:-}" ] && hosts="$hosts,$DB_REPLICA_IP:5432"
  # 여러 호스트 + read-write: 복제본이 승격되면 수집기가 자동으로 새 주 DB에 붙음
  echo "postgresql://$DB_USER:$DB_PASSWORD@$hosts/$DB_NAME?target_session_attrs=read-write&connect_timeout=3"
}

deploy_db() {
  echo "=== db ($DB_IP) ==="
  ensure_docker "$DB_IP"; prepare_data_disk "$DB_IP"
  push "$DB_IP" config/.env config/db
  compose_up "$DB_IP" db "DATA_TIER_CIDR=$DATA_TIER_CIDR"
}

deploy_replica() {
  [ -n "${DB_REPLICA_IP:-}" ] || { echo "(replica 없음: enable_db_replica=false)"; return; }
  echo "=== db-replica ($DB_REPLICA_IP) ==="
  ensure_docker "$DB_REPLICA_IP"; prepare_data_disk "$DB_REPLICA_IP"
  push "$DB_REPLICA_IP" config/.env config/db-replica
  compose_up "$DB_REPLICA_IP" db-replica "PRIMARY_HOST=$DB_IP"
}

deploy_brokers() {
  for pair in $BROKERS; do
    local name="${pair%%=*}" ip="${pair#*=}"
    echo "=== $name ($ip) ==="
    ensure_docker "$ip"
    push "$ip" config/.env config/broker app/collector scenarios/s4
    compose_up "$ip" broker "NODE_NAME=$name" "DB_DSN=$(db_dsn)"
  done
}

write_targets() {  # Prometheus 대상 파일 생성
  local t=config/monitoring/prometheus/targets
  local col="" node="\"$MONITORING_IP:9100\"" pg="\"$DB_IP:9187\""
  for pair in $BROKERS; do
    local name="${pair%%=*}" ip="${pair#*=}"
    col+="{\"targets\":[\"$ip:8080\"],\"labels\":{\"host\":\"$name\"}},"
    node+=",\"$ip:9100\""
  done
  node+=",\"$DB_IP:9100\""
  [ -n "${DB_REPLICA_IP:-}" ] && { node+=",\"$DB_REPLICA_IP:9100\""; pg+=",\"$DB_REPLICA_IP:9187\""; }
  [ -n "${LOADGEN_IP:-}" ] && node+=",\"$LOADGEN_IP:9100\""
  echo "[${col%,}]" > $t/collector.json
  echo "[{\"targets\":[$node]}]" > $t/node.json
  echo "[{\"targets\":[$pg]}]" > $t/postgres.json
  if [ -n "${LOADGEN_IP:-}" ]; then echo "[{\"targets\":[\"$LOADGEN_IP:9102\"]}]" > $t/simulator.json; else echo "[]" > $t/simulator.json; fi
}

deploy_monitoring() {
  echo "=== monitoring ($MONITORING_IP, 배스천) ==="
  write_targets
  ensure_docker "$MONITORING_IP"
  push "$MONITORING_IP" config/.env config/monitoring
  compose_up "$MONITORING_IP" monitoring
}

deploy_loadgen() {
  [ -n "${LOADGEN_IP:-}" ] || { echo "(loadgen 없음: 시뮬레이터는 본인 PC에서 실행)"; return; }
  echo "=== loadgen ($LOADGEN_IP) ==="
  ensure_docker "$LOADGEN_IP"
  push "$LOADGEN_IP" config/.env config/loadgen app/simulator
  ssh_to "$LOADGEN_IP" "cd ~/fleet/config/loadgen && sudo docker compose --env-file ../.env build"
  ssh_to "$LOADGEN_IP" "sudo apt-get install -y -qq prometheus-node-exporter >/dev/null 2>&1 || true"
}

check() {
  echo "=== 상태 확인 ==="
  for pair in $BROKERS; do
    local name="${pair%%=*}" ip="${pair#*=}"
    printf '%-10s ' "$name"; ssh_to "$MONITORING_IP" "curl -s -m 3 http://$ip:8080/health || echo 응답없음"; echo
  done
  printf '%-10s ' "LB"; ssh_to "$MONITORING_IP" "curl -s -m 3 http://$LB_IP:8080/health || echo '응답없음 (VPC 내부에서 LB 공인 IP로 못 갈 수 있음. 본인 PC에서 curl http://<LB_IP>:8080/health 로 확인)'"; echo
}

# 배스천(monitoring)을 거쳐 다른 VM으로 SSH할 때도 큰 패킷이 막힐 수 있어 배스천 MTU부터 맞춥니다
if [ "$VM_MTU" != "0" ] && [ "${1:-all}" != "check" ]; then echo "=== 배스천 MTU ==="; fix_mtu bastion; fi

case "${1:-all}" in
  db) deploy_db ;;
  replica) deploy_replica ;;
  brokers) deploy_brokers ;;
  monitoring) deploy_monitoring ;;
  loadgen) deploy_loadgen ;;
  check) check ;;
  all) deploy_db; deploy_replica; deploy_brokers; deploy_monitoring; deploy_loadgen; check ;;
  *) echo "사용법: $0 [all|db|replica|brokers|monitoring|loadgen|check]"; exit 1 ;;
esac
echo "완료."
