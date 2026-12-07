#!/usr/bin/env bash
# S4 대응: 유출된 장치(device) 비밀번호를 새 값으로 바꾸고 모든 브로커에 적용합니다.
#   bash scripts/rotate-mqtt-password.sh
# 바뀐 뒤에는 예전 비밀번호로 접속하는 클라이언트가 "not authorised"로 거절됩니다.
# 주의(트레이드오프): 모든 장치가 같은 계정을 쓰므로 정상 장치도 새 비밀번호를 받을 때까지 끊깁니다.
set -euo pipefail
cd "$(dirname "$0")/.."
source config/inventory.env
start=$(date +%s)
# tr은 head가 끝나면 SIGPIPE로 끝나므로(pipefail에서 실패로 처리돼 스크립트가 조용히 멈춤) || true
new=$(LC_ALL=C tr -dc 'A-Za-z0-9' </dev/urandom 2>/dev/null | head -c 24 || true)
[ ${#new} -eq 24 ] || { echo "새 비밀번호 생성 실패"; exit 1; }
cp config/.env config/.env.bak.$start && chmod 600 config/.env.bak.$start
sed -i.tmp "s/^DEVICE_PASS=.*/DEVICE_PASS=$new/" config/.env && rm -f config/.env.tmp
echo "[$(date +%T)] config/.env 의 DEVICE_PASS 교체 (이전 값은 config/.env.bak.$start, 확인 후 삭제)"
source config/.env
KEY="${SSH_KEY:-$HOME/.ssh/id_ed25519}"
for pair in $BROKERS; do
  ip="${pair#*=}"
  tar czf - config/.env | ssh -i "$KEY" -J "$SSH_USER@$BASTION" "$SSH_USER@$ip" \
    "tar xzf - -C ~/fleet && cd ~/fleet/config/broker && sudo docker compose --env-file ../.env --env-file host.env up -d --force-recreate mosquitto"
  echo "[$(date +%T)] ${pair%%=*} 적용"
done
echo "완료: $(( $(date +%s) - start ))초. 정상 시뮬레이터는 새 비밀번호로 다시 실행하세요 (export MQTT_PASS=… 는 config/.env 참고)."
