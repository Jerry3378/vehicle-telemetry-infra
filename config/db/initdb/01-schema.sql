-- 텔레메트리 테이블. (run_id, vehicle_id, seq)로 재전송 중복을 막고, 유실 계산에 씁니다.
CREATE TABLE IF NOT EXISTS telemetry (
    run_id       text        NOT NULL,
    vehicle_id   text        NOT NULL,
    seq          bigint      NOT NULL,
    ts           timestamptz NOT NULL,              -- 차량이 측정한 시각
    received_at  timestamptz NOT NULL DEFAULT now(), -- DB에 들어온 시각
    ingest_node  text        NOT NULL,              -- 어느 브로커/수집기를 거쳤는지 (S1 분석)
    speed_kmh    real,
    rpm          integer,
    lat          double precision,
    lon          double precision,
    battery_v    real,
    coolant_c    real,
    dtc          text[],
    PRIMARY KEY (run_id, vehicle_id, seq)
);
CREATE INDEX IF NOT EXISTS telemetry_vehicle_ts ON telemetry (vehicle_id, ts DESC);
CREATE INDEX IF NOT EXISTS telemetry_received ON telemetry (received_at);

-- 유실 확인용 뷰: 차량별로 0..max(seq) 중 빠진 개수
CREATE OR REPLACE VIEW run_loss AS
SELECT run_id,
       sum(n)                  AS received,
       sum(max_seq + 1)        AS expected,
       sum(max_seq + 1 - n)    AS missing,
       round(100.0 * sum(max_seq + 1 - n) / nullif(sum(max_seq + 1), 0), 4) AS missing_pct,
       min(first_at)           AS started_at,
       max(last_at)            AS finished_at
FROM (SELECT run_id, vehicle_id, max(seq) AS max_seq, count(*) AS n,
             min(received_at) AS first_at, max(received_at) AS last_at
      FROM telemetry GROUP BY run_id, vehicle_id) v
GROUP BY run_id;
