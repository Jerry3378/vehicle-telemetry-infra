#!/usr/bin/env bash
# config/.env 에 무작위 비밀번호를 만듭니다. (이 파일은 .gitignore 대상, 제출·커밋 금지)
#   bash scripts/gen-secrets.sh        # 없을 때만 생성
#   bash scripts/gen-secrets.sh -f     # 덮어쓰기 (주의: 배포된 서비스 비밀번호와 달라짐)
set -euo pipefail
cd "$(dirname "$0")/.."
out=config/.env
if [ -e "$out" ] && [ "${1:-}" != "-f" ]; then
  echo "이미 $out 이 있습니다. 새로 만들려면 -f"; exit 0
fi
rnd() { LC_ALL=C tr -dc 'A-Za-z0-9' </dev/urandom | head -c 24; }
umask 077
cat > "$out" <<EOT
DEVICE_USER=device
DEVICE_PASS=$(rnd)
COLLECTOR_USER=collector
COLLECTOR_PASS=$(rnd)
DB_USER=telemetry
DB_PASSWORD=$(rnd)
DB_NAME=telemetry
REPLICATION_PASSWORD=$(rnd)
GRAFANA_ADMIN_PASSWORD=$(rnd)
EOT
echo "생성 완료: $out (값은 화면에 출력하지 않습니다. 필요하면 직접 열어 보세요)"
