"""차량 텔레메트리 수집기 (collector)

같은 VM의 Mosquitto 브로커를 구독해 PostgreSQL에 배치로 저장하고,
조회 API·헬스 체크·Prometheus 지표를 HTTP(기본 8080)로 제공합니다.

  장치 ─MQTT→ [LB] → Mosquitto(이 VM) ─구독→ collector ─배치 INSERT→ PostgreSQL

설계 메모
- 브로커마다 수집기가 하나씩 붙고 자기 브로커만 구독합니다. 브로커끼리 메시지를 주고받지 않으므로
  같은 메시지가 두 번 저장되지 않고, 브로커 1대가 죽어도 나머지 쪽 수집기가 계속 저장합니다.
- 고정 client_id + clean_session=False + QoS1: 수집기가 잠깐 재시작해도 그동안 온 메시지를 브로커가 보관합니다.
- (run_id, vehicle_id, seq) 기본 키 + ON CONFLICT DO NOTHING: 재전송으로 생긴 중복은 버립니다.
- DB가 잠깐 끊기면 배치를 메모리에 들고 재시도합니다(최대 BUFFER_MAX건, 넘치면 dropped로 셉니다).
"""
import json
import logging
import os
import queue
import re
import threading
import time
from datetime import datetime, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

import paho.mqtt.client as mqtt
import psycopg
from prometheus_client import CONTENT_TYPE_LATEST, Counter, Gauge, Histogram, generate_latest
from psycopg_pool import ConnectionPool

NODE = os.getenv("NODE_NAME", "broker-x")
MQTT_HOST = os.getenv("MQTT_HOST", "mosquitto")
MQTT_PORT = int(os.getenv("MQTT_PORT", "1883"))
MQTT_USER = os.getenv("MQTT_USER", "collector")
MQTT_PASS = os.getenv("MQTT_PASS", "")
TOPIC = os.getenv("MQTT_TOPIC", "vehicles/+/telemetry")
DB_DSN = os.getenv("DB_DSN", "postgresql://telemetry:telemetry@db:5432/telemetry")
BATCH_SIZE = int(os.getenv("BATCH_SIZE", "500"))
FLUSH_MS = int(os.getenv("FLUSH_MS", "200"))
BUFFER_MAX = int(os.getenv("BUFFER_MAX", "200000"))
API_PORT = int(os.getenv("API_PORT", "8080"))

logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s")
log = logging.getLogger("collector")

# ── 지표 ──
M_RECV = Counter("telemetry_messages_received_total", "MQTT로 받은 메시지 수", ["node"])
M_BAD = Counter("telemetry_messages_invalid_total", "형식이 잘못된 메시지 수", ["node"])
M_STORED = Counter("telemetry_rows_inserted_total", "DB에 저장 시도한 행 수(중복 포함)", ["node"])
M_DROP = Counter("telemetry_messages_dropped_total", "버퍼가 넘쳐 버린 메시지 수", ["node"])
M_DBERR = Counter("telemetry_db_errors_total", "DB 쓰기 실패 횟수", ["node"])
M_QUEUE = Gauge("telemetry_queue_depth", "저장 대기 중인 메시지 수", ["node"])
M_MQTT_UP = Gauge("telemetry_mqtt_connected", "브로커 연결 여부(1/0)", ["node"])
M_CLIENTS = Gauge("mqtt_broker_clients_connected", "브로커에 붙은 클라이언트 수($SYS)", ["node"])
M_E2E = Histogram(
    "telemetry_ingest_latency_seconds",
    "차량이 만든 시각(ts) → DB 커밋까지 걸린 시간",
    ["node"],
    buckets=(0.05, 0.1, 0.25, 0.5, 1, 2, 3, 5, 10, 30),
)
M_BATCH = Histogram("telemetry_db_batch_seconds", "배치 INSERT 소요 시간", ["node"],
                    buckets=(0.005, 0.01, 0.025, 0.05, 0.1, 0.25, 0.5, 1, 2))

buf: "queue.Queue[tuple]" = queue.Queue(maxsize=BUFFER_MAX)
state = {"mqtt": False, "db_ok_at": 0.0}

INSERT_SQL = """
INSERT INTO telemetry (run_id, vehicle_id, seq, ts, ingest_node, speed_kmh, rpm, lat, lon,
                       battery_v, coolant_c, dtc)
VALUES (%s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s)
ON CONFLICT DO NOTHING
"""


def parse(payload: bytes):
    d = json.loads(payload)
    ts = datetime.fromtimestamp(float(d["ts"]) / 1000.0, tz=timezone.utc)
    return (
        str(d.get("run", "na"))[:32],
        str(d["vid"])[:32],
        int(d["seq"]),
        ts,
        NODE,
        float(d.get("speed", 0)),
        int(d.get("rpm", 0)),
        float(d.get("lat", 0)),
        float(d.get("lon", 0)),
        float(d.get("batt", 0)),
        float(d.get("coolant", 0)),
        list(d.get("dtc", []))[:8],
    )


# ── MQTT ──
def on_connect(client, userdata, flags, reason_code, properties):
    if reason_code.is_failure:
        log.error("MQTT connect failed: %s", reason_code)
        return
    state["mqtt"] = True
    M_MQTT_UP.labels(NODE).set(1)
    client.subscribe([(TOPIC, 1), ("$SYS/broker/clients/connected", 0)])
    log.info("MQTT connected to %s:%s, subscribed %s", MQTT_HOST, MQTT_PORT, TOPIC)


def on_disconnect(client, userdata, flags, reason_code, properties):
    state["mqtt"] = False
    M_MQTT_UP.labels(NODE).set(0)
    log.warning("MQTT disconnected: %s", reason_code)


def on_message(client, userdata, msg):
    if msg.topic.startswith("$SYS/"):
        try:
            M_CLIENTS.labels(NODE).set(float(msg.payload))
        except ValueError:
            pass
        return
    M_RECV.labels(NODE).inc()
    try:
        row = parse(msg.payload)
    except (ValueError, KeyError, TypeError):
        M_BAD.labels(NODE).inc()
        return
    try:
        buf.put_nowait(row)
    except queue.Full:
        M_DROP.labels(NODE).inc()


def start_mqtt():
    c = mqtt.Client(mqtt.CallbackAPIVersion.VERSION2, client_id=f"collector-{NODE}", clean_session=False)
    c.username_pw_set(MQTT_USER, MQTT_PASS)
    c.on_connect, c.on_disconnect, c.on_message = on_connect, on_disconnect, on_message
    c.reconnect_delay_set(1, 5)
    c.max_inflight_messages_set(1000)
    while True:
        try:
            c.connect(MQTT_HOST, MQTT_PORT, keepalive=15)
            break
        except OSError as e:
            log.warning("MQTT not ready (%s), retry in 2s", e)
            time.sleep(2)
    c.loop_start()
    return c


# ── DB 쓰기 ──
def writer():
    pending: list = []
    conn = None
    while True:
        deadline = time.monotonic() + FLUSH_MS / 1000.0
        while len(pending) < BATCH_SIZE:
            timeout = deadline - time.monotonic()
            if timeout <= 0:
                break
            try:
                pending.append(buf.get(timeout=timeout))
            except queue.Empty:
                break
        M_QUEUE.labels(NODE).set(buf.qsize() + len(pending))
        if not pending:
            continue
        try:
            if conn is None or conn.closed:
                conn = psycopg.connect(DB_DSN, connect_timeout=3)
            t0 = time.perf_counter()
            with conn.cursor() as cur:
                cur.executemany(INSERT_SQL, pending)
            conn.commit()
            M_BATCH.labels(NODE).observe(time.perf_counter() - t0)
            now = datetime.now(timezone.utc)
            for r in pending:
                M_E2E.labels(NODE).observe(max(0.0, (now - r[3]).total_seconds()))
            M_STORED.labels(NODE).inc(len(pending))
            state["db_ok_at"] = time.time()
            pending = []
        except psycopg.Error as e:
            M_DBERR.labels(NODE).inc()
            log.warning("DB write failed (%d rows kept): %s", len(pending), str(e).strip()[:200])
            try:
                if conn is not None:
                    conn.close()
            except psycopg.Error:
                pass
            conn = None
            time.sleep(1)


# ── HTTP API ──
pool: ConnectionPool | None = None
VID_RE = re.compile(r"^/api/vehicles/([A-Za-z0-9_-]{1,32})/latest$")


class Handler(BaseHTTPRequestHandler):
    def log_message(self, fmt, *args):  # 접근 로그는 지표로 대신
        pass

    def _send(self, code, body, ctype="application/json"):
        data = body if isinstance(body, bytes) else json.dumps(body, default=str).encode()
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        if self.path == "/metrics":
            return self._send(200, generate_latest(), CONTENT_TYPE_LATEST)
        if self.path == "/health":
            db_fresh = time.time() - state["db_ok_at"] < 30 or buf.qsize() == 0
            ok = state["mqtt"] and db_fresh
            return self._send(200 if ok else 503, {"node": NODE, "mqtt": state["mqtt"], "db_recent": db_fresh,
                                                   "queue": buf.qsize()})
        m = VID_RE.match(self.path)
        try:
            if m:
                with pool.connection() as conn:
                    row = conn.execute(
                        "SELECT vehicle_id, ts, speed_kmh, rpm, lat, lon, battery_v, coolant_c, dtc, ingest_node "
                        "FROM telemetry WHERE vehicle_id = %s ORDER BY ts DESC LIMIT 1", (m.group(1),)).fetchone()
                if not row:
                    return self._send(404, {"error": "not found"})
                keys = ["vehicle_id", "ts", "speed_kmh", "rpm", "lat", "lon", "battery_v", "coolant_c", "dtc",
                        "ingest_node"]
                return self._send(200, dict(zip(keys, row)))
            if self.path == "/api/stats":
                with pool.connection() as conn:
                    row = conn.execute(
                        "SELECT count(*), count(DISTINCT vehicle_id) FROM telemetry "
                        "WHERE received_at > now() - interval '60 seconds'").fetchone()
                return self._send(200, {"node": NODE, "rows_last_60s": row[0], "vehicles_last_60s": row[1]})
        except psycopg.Error as e:
            return self._send(503, {"error": "db unavailable", "detail": str(e).strip()[:120]})
        return self._send(404, {"error": "unknown path"})


def main():
    global pool
    pool = ConnectionPool(DB_DSN, min_size=1, max_size=8, open=False, timeout=3,
                          kwargs={"connect_timeout": 3})
    pool.open(wait=False)
    threading.Thread(target=writer, daemon=True, name="writer").start()
    start_mqtt()
    log.info("collector %s API on :%d", NODE, API_PORT)
    ThreadingHTTPServer(("0.0.0.0", API_PORT), Handler).serve_forever()


if __name__ == "__main__":
    main()
