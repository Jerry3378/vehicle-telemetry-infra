#!/usr/bin/env bash
# 백업 복구 시험 (리포트 6.2 RTO 측정)
# 최신 pg_dump 파일을 새 DB(telemetry_restore)에 복구하고, 걸린 시간과 행 수를 원본과 비교합니다.
# 원본 DB(telemetry)는 건드리지 않습니다. 본인 PC(Git Bash)에서 VPN 연결 후 실행:
#   bash scripts/restore-test.sh
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
# shellcheck disable=SC1091
source config/inventory.env
KEY="${SSH_KEY:-$HOME/.ssh/id_ed25519}"

# 원격 스크립트를 파일로 먼저 올린 뒤 실행 (bash -s로 넘기면 docker가 stdin을 먹어 중간에 끝나는 문제가 있었음)
SSH=(ssh -i "$KEY" -o StrictHostKeyChecking=accept-new -J "$SSH_USER@$BASTION" "$SSH_USER@$DB_IP")
"${SSH[@]}" 'cat > /tmp/restore-test-remote.sh' <<'REMOTE'
set -euo pipefail
cd ~/fleet/config/db
B=/srv/pgdata/backup
# docker가 stdin을 읽지 않도록 </dev/null, compose 변수 경고가 없도록 --env-file
DC=(sudo docker compose --env-file ../.env)
psql_db() { "${DC[@]}" exec -T db psql -U telemetry -At "$@" </dev/null; }

f=$(sudo ls -1t "$B" | grep '\.dump$' | head -1)
[ -n "$f" ] || { echo "백업 파일이 없습니다 ($B)"; exit 1; }
echo "복구할 백업 : $f ($(sudo du -h "$B/$f" | cut -f1))"

psql_db -d telemetry -q -c "DROP DATABASE IF EXISTS telemetry_restore" -c "CREATE DATABASE telemetry_restore"

echo "복구 시작   : $(date '+%F %T %Z')"
t0=$(date +%s.%N)
sudo cat "$B/$f" | "${DC[@]}" exec -T db pg_restore -U telemetry -d telemetry_restore --no-owner
t1=$(date +%s.%N)
echo "복구 끝     : $(date '+%F %T %Z')"
awk -v a="$t0" -v b="$t1" 'BEGIN{printf "복구 시간   : %.1f 초\n", b-a}'

cut=$(psql_db -d telemetry_restore -c "SELECT max(received_at) FROM telemetry")
n_restore=$(psql_db -d telemetry_restore -c "SELECT count(*) FROM telemetry")
n_orig=$(psql_db -d telemetry -c "SELECT count(*) FROM telemetry WHERE received_at <= '$cut'")
n_now=$(psql_db -d telemetry -c "SELECT count(*) FROM telemetry")
echo
echo "백업 시점(마지막 행) : $cut"
echo "원본 행 수(같은 시점까지) : $n_orig"
echo "복구본 행 수              : $n_restore"
echo "원본 행 수(지금 전체)     : $n_now"
if [ "$n_orig" = "$n_restore" ]; then echo "결과: 일치 (백업 시점까지 데이터 손실 없음)"; else echo "결과: 불일치 ($((n_orig - n_restore))행 차이)"; fi
echo
echo "run별 행 수 (복구본):"
psql_db -d telemetry_restore -c "SELECT run_id || ' : ' || count(*) FROM telemetry GROUP BY run_id ORDER BY min(received_at)"
REMOTE
"${SSH[@]}" 'bash /tmp/restore-test-remote.sh' </dev/null
