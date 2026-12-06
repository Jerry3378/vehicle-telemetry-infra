#!/usr/bin/env bash
# S4 탐지: 브로커 로그에서 접속 IP·client id를 모아 평소와 다른 것을 찾습니다. 본인 PC(저장소 루트)에서 실행.
#   bash scenarios/s4/detect.sh [최근 몇 분, 기본 30]
set -euo pipefail
cd "$(dirname "$0")/../.."
source config/inventory.env
mins="${1:-30}"; KEY="${SSH_KEY:-$HOME/.ssh/id_ed25519}"
for pair in $BROKERS; do
  ip="${pair#*=}"
  echo "=== ${pair%%=*}: 최근 ${mins}분 접속 (출발지 IP별, client id 접두사별) ==="
  ssh -i "$KEY" -J "$SSH_USER@$BASTION" "$SSH_USER@$ip" \
    "cd ~/fleet/config/broker && sudo docker compose logs --since ${mins}m mosquitto 2>/dev/null" \
    | grep -E "New client connected|not authori" \
    | sed -E 's/.*from ([0-9.]+):[0-9]+ as ([A-Za-z]+-[A-Za-z0-9]+).*u.([a-z]+).*/\1 \2 user=\3/; s/.*(not authori[sz]ed).*/AUTH_FAIL/' \
    | sort | uniq -c | sort -rn | head -20
done
echo "※ 정상 시뮬레이터 client id는 sim-<run_id>-N, 수집기는 collector-broker-N 입니다. 그 밖의 run_id·IP가 보이면 의심."
