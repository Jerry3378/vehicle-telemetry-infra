#!/bin/bash
# 복제 계정과 pg_hba 규칙 (db-replica가 pg_basebackup·스트리밍 복제에 사용)
set -e
psql -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname "$POSTGRES_DB" <<SQL
CREATE ROLE replicator WITH REPLICATION LOGIN PASSWORD '${REPLICATION_PASSWORD}';
SQL
# data 티어 대역에서만 복제 접속 허용
echo "host replication replicator ${DATA_TIER_CIDR:-10.10.2.0/24} scram-sha-256" >> "$PGDATA/pg_hba.conf"
