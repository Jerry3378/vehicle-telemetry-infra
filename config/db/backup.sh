#!/bin/sh
# BACKUP_INTERVAL(기본 300초=5분)마다 pg_dump. 최근 BACKUP_KEEP개만 보관. → RPO 5분 목표
set -eu
mkdir -p /backup
while true; do
  f="/backup/telemetry_$(date -u +%Y%m%dT%H%M%SZ).dump"
  if pg_dump -h db -U "$PGUSER" -d "$PGDATABASE" -Fc -f "$f.part"; then
    mv "$f.part" "$f"
    date -u +%s > /backup/LAST_SUCCESS
    echo "$(date -u +%FT%TZ) backup ok $(du -h "$f" | cut -f1) $f"
  else
    echo "$(date -u +%FT%TZ) backup FAILED"; rm -f "$f.part"
  fi
  ls -1t /backup/*.dump 2>/dev/null | tail -n +$((BACKUP_KEEP + 1)) | xargs -r rm -f
  sleep "$BACKUP_INTERVAL"
done
