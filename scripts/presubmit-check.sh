#!/usr/bin/env bash
# 제출 zip을 만들기 전에 넣으면 안 되는 파일이 있는지 확인합니다. (시크릿 노출 -10점 방지)
set -u
cd "$(dirname "$0")/.."
fail=0

bad=$(find . \( -name .git -o -name node_modules \) -prune -o \
  \( -name '.terraform' -o -name '*.tfstate' -o -name '*.tfstate.*' -o -name '*.tfplan' -o -name 'tfplan' -o -name 'plan.json' \
     -o -name '*.tfvars' -o -name '*.tfvars.json' -o -name '.env' -o -name '.env.*' ! -name '.env.example' \
     -o -name '*.pem' -o -name '*.key' -o -name 'id_rsa*' -o -name 'id_ed25519*' -o -name 'kubeconfig' -o -name '*-openrc.sh' -o -name 'clouds.yaml' -o -name 'cloudstack.env' -o -name 'inventory.env' -o -name '.env.bak.*' \) -print)
if [ -n "$bad" ]; then
  echo "[실패] 제출에서 빼야 할 파일:"; echo "$bad"; fail=1
else
  echo "[통과] 제외 대상 파일 없음"
fi

if grep -rIEn --exclude-dir=.git --exclude-dir=.terraform --exclude=presubmit-check.sh \
  -e 'AKIA[0-9A-Z]{16}' -e '-----BEGIN [A-Z ]*PRIVATE KEY-----' -e 'aws_secret_access_key' -e 'CLOUDSTACK_SECRET_KEY=[A-Za-z0-9_-]{20,}' . ; then
  echo "[실패] 시크릿으로 보이는 문자열이 있습니다"; fail=1
else
  echo "[통과] 간단 시크릿 패턴 없음 (정밀 검사는 make secrets)"
fi

for f in README.md docs/REPORT.md docs/REPORT.pdf ai-log.md THIRD_PARTY.md; do
  [ -e "$f" ] || { echo "[누락] $f"; fail=1; }
done

exit $fail
