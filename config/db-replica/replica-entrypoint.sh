#!/bin/bash
# 데이터 폴더가 비어 있으면 주 DB에서 pg_basebackup으로 복제본을 만들고(-R: standby 설정 자동 생성)
# 그다음 평소처럼 postgres를 띄웁니다. 승격(페일오버): docker compose exec db psql -U $DB_USER -c "SELECT pg_promote();"
set -e
if [ ! -s "$PGDATA/PG_VERSION" ]; then
  echo "replica: cloning from ${PRIMARY_HOST}"
  mkdir -p "$PGDATA" && chown -R postgres:postgres "$(dirname "$PGDATA")" && chmod 700 "$PGDATA"
  until gosu postgres env PGPASSWORD="$REPLICATION_PASSWORD" pg_basebackup -h "$PRIMARY_HOST" -U replicator \
        -D "$PGDATA" -R -X stream -c fast -P; do
    echo "replica: primary not ready, retry in 5s"; rm -rf "${PGDATA:?}"/*; sleep 5
  done
fi
exec docker-entrypoint.sh postgres -c hot_standby=on -c shared_buffers=512MB
