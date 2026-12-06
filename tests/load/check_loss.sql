-- 부하 테스트·시나리오 후 유실과 지연을 DB에서 확인합니다.
-- 실행(배스천 경유): ssh -J ubuntu@<관리IP> ubuntu@10.10.2.11 \
--   "cd ~/fleet/config/db && sudo docker compose exec -T db psql -U telemetry -d telemetry" < tests/load/check_loss.sql
-- 특정 run만 보려면 맨 아래 WHERE 절의 run_id를 바꿉니다.

-- 1) run별 유실 (missing = 보냈어야 할 seq 중 DB에 없는 개수)
SELECT * FROM run_loss ORDER BY started_at DESC LIMIT 10;

-- 2) run별 수집 지연 분포 (received_at - ts, 초)
SELECT run_id,
       count(*) AS rows,
       round(percentile_cont(0.50) WITHIN GROUP (ORDER BY extract(epoch FROM received_at - ts))::numeric, 3) AS p50_s,
       round(percentile_cont(0.95) WITHIN GROUP (ORDER BY extract(epoch FROM received_at - ts))::numeric, 3) AS p95_s,
       round(percentile_cont(0.99) WITHIN GROUP (ORDER BY extract(epoch FROM received_at - ts))::numeric, 3) AS p99_s,
       round(max(extract(epoch FROM received_at - ts))::numeric, 3) AS max_s
FROM telemetry
WHERE received_at > now() - interval '3 hours'
GROUP BY run_id ORDER BY min(received_at) DESC;

-- 3) 10초 단위 노드별 저장 건수 (S1: 장애 순간 한쪽이 0이 되고 다른 쪽이 늘어나는지)
SELECT date_trunc('second', received_at) - (extract(second FROM received_at)::int % 10) * interval '1 second' AS t10,
       ingest_node, count(*)
FROM telemetry
WHERE received_at > now() - interval '30 minutes'
GROUP BY 1, 2 ORDER BY 1, 2;

-- 4) S4: 정상 차량 접두사(car)가 아닌 데이터 (유출 계정으로 들어온 가짜 데이터)
SELECT split_part(vehicle_id, '0', 1) AS prefix, ingest_node, count(*), min(received_at), max(received_at)
FROM telemetry
WHERE vehicle_id NOT LIKE 'car%'
GROUP BY 1, 2;
