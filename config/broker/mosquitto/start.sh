#!/bin/sh
# .env의 비밀번호로 Mosquitto 비밀번호 파일을 만든 뒤 브로커를 띄웁니다.
# 비밀번호를 바꾸면(S4 대응) 컨테이너만 재시작하면 됩니다: docker compose restart mosquitto
set -e
PW=/mosquitto/data/passwd
rm -f "$PW"
umask 077
touch "$PW"
mosquitto_passwd -b "$PW" "$DEVICE_USER" "$DEVICE_PASS"
mosquitto_passwd -b "$PW" "$COLLECTOR_USER" "$COLLECTOR_PASS"
chown mosquitto:mosquitto "$PW"
chmod 0700 "$PW"
exec mosquitto -c /mosquitto/config/mosquitto.conf
