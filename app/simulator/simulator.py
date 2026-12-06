"""가상 차량 텔레메트리 시뮬레이터 (부하 발생기)

차량 N대가 초당 rate건씩 MQTT(QoS1)로 상태를 보냅니다. 실제 차량에서는 텔레매틱스 단말(TCU)이
CAN 신호(속도, RPM, 배터리 전압, 냉각수 온도, 고장 코드)를 모아 올리는 흐름을 흉내 냅니다.

- 연결 C개가 차량을 나눠 맡습니다(게이트웨이 방식). 1000대 × 1Hz = 초당 1000건.
- 연결이 끊기면 --hosts 목록의 다음 주소로 1초 뒤 재접속합니다(LB 주소 1개만 줘도 됨).
  끊긴 동안 만든 메시지는 paho가 메모리에 쌓아 두었다가 재접속 후 보냅니다(유실 최소화).
- 출력: 5초마다 전송/확인(PUBACK) 건수, 연결 수, PUBACK p95. 끝나면 요약과 재접속 기록 CSV.
- --metrics-port를 주면 Prometheus가 긁어 갈 수 있게 /metrics를 엽니다.

예) python simulator.py --hosts <LB_IP> --vehicles 1000 --connections 50 --rate 1 --duration 600
    비밀번호는 환경 변수 MQTT_PASS로 줍니다(명령줄에 쓰면 셸 기록에 남음).
"""
import argparse
import csv
import json
import math
import os
import random
import threading
import time
import uuid

import paho.mqtt.client as mqtt
from prometheus_client import Counter, Gauge, Histogram, start_http_server

P_SENT = Counter("sim_published_total", "보낸 메시지 수")
P_ACK = Counter("sim_acked_total", "PUBACK 받은 메시지 수")
P_ERR = Counter("sim_connect_failures_total", "접속 실패 수")
P_RECON = Counter("sim_reconnects_total", "재접속 성공 수")
P_CONN = Gauge("sim_connected", "현재 연결된 연결 수")
P_LAT = Histogram("sim_puback_seconds", "publish → PUBACK 시간",
                  buckets=(0.005, 0.01, 0.025, 0.05, 0.1, 0.25, 0.5, 1, 2, 5, 10))

lock = threading.Lock()
lat_samples: list[float] = []  # 5초 구간 PUBACK 지연
events: list[dict] = []        # 끊김·재접속 기록
totals = {"sent": 0, "acked": 0}


def percentile(values, p):
    if not values:
        return float("nan")
    s = sorted(values)
    k = max(0, min(len(s) - 1, math.ceil(p / 100 * len(s)) - 1))
    return s[k]


class Vehicle:
    def __init__(self, vid: str):
        self.vid = vid
        self.seq = 0
        self.lat = 37.32 + random.uniform(-0.05, 0.05)   # 가상 좌표(용인 근처), 실제 개인정보 아님
        self.lon = 127.12 + random.uniform(-0.05, 0.05)
        self.speed = random.uniform(0, 80)
        self.batt = random.uniform(12.2, 14.4)
        self.coolant = random.uniform(70, 95)

    def next_payload(self, run_id: str) -> bytes:
        self.speed = max(0.0, min(160.0, self.speed + random.uniform(-5, 5)))
        heading = random.uniform(0, 2 * math.pi)
        step = self.speed / 3600 / 111  # 1초 이동 거리(도 단위, 대략)
        self.lat += step * math.cos(heading)
        self.lon += step * math.sin(heading)
        self.batt = max(11.0, min(14.8, self.batt + random.uniform(-0.05, 0.05)))
        self.coolant = max(60.0, min(115.0, self.coolant + random.uniform(-0.5, 0.6)))
        dtc = ["P0217"] if self.coolant > 110 else []      # 과열 코드(예시)
        msg = {
            "run": run_id, "vid": self.vid, "seq": self.seq, "ts": int(time.time() * 1000),
            "speed": round(self.speed, 1), "rpm": int(800 + self.speed * 30 + random.uniform(-100, 100)),
            "lat": round(self.lat, 6), "lon": round(self.lon, 6),
            "batt": round(self.batt, 2), "coolant": round(self.coolant, 1), "dtc": dtc,
        }
        self.seq += 1
        return json.dumps(msg, separators=(",", ":")).encode()


class Link(threading.Thread):
    """MQTT 연결 1개가 차량 여러 대를 맡습니다."""

    def __init__(self, idx, vehicles, args, stop: threading.Event):
        super().__init__(daemon=True, name=f"link-{idx}")
        self.idx, self.vehicles, self.args, self.stop = idx, vehicles, args, stop
        self.hosts = args.hosts.split(",")
        self.host_i = idx % len(self.hosts)  # 직접 브로커 목록을 줄 때 연결을 고르게 나눔
        self.connected = threading.Event()
        self.inflight: dict[int, float] = {}
        self.down_at = None
        self.reconnecting = False
        c = mqtt.Client(mqtt.CallbackAPIVersion.VERSION2, client_id=f"sim-{args.run_id}-{idx}", clean_session=True)
        c.username_pw_set(args.user, os.getenv("MQTT_PASS", args.password))
        c.max_queued_messages_set(0)          # 끊긴 동안 쌓을 수 있는 수 제한 없음
        c.max_inflight_messages_set(200)
        c.on_connect, c.on_disconnect, c.on_publish = self.on_connect, self.on_disconnect, self.on_publish
        self.c = c

    def on_connect(self, client, userdata, flags, rc, props):
        if rc.is_failure:
            self.log_event("connect_refused", str(rc))
            return
        self.connected.set()
        P_CONN.inc()
        if self.down_at is not None:
            gap = time.time() - self.down_at
            P_RECON.inc()
            self.log_event("reconnected", f"{gap:.2f}s", gap)
            self.down_at = None

    def on_disconnect(self, client, userdata, flags, rc, props):
        if self.connected.is_set():
            P_CONN.dec()
        self.connected.clear()
        if self.down_at is None:
            self.down_at = time.time()
        self.log_event("disconnected", str(rc))

    def on_publish(self, client, userdata, mid, rc, props):
        t = self.inflight.pop(mid, None)
        if t is not None:
            d = time.perf_counter() - t
            P_LAT.observe(d)
            P_ACK.inc()
            with lock:
                lat_samples.append(d)
                totals["acked"] += 1

    def log_event(self, kind, detail, gap=None):
        with lock:
            events.append({"time": time.strftime("%H:%M:%S"), "epoch": round(time.time(), 3), "link": self.idx,
                           "host": self.hosts[self.host_i], "event": kind, "detail": detail,
                           "gap_s": None if gap is None else round(gap, 3)})

    def connect_loop(self):
        """연결될 때까지 hosts를 돌아가며 시도."""
        while not self.stop.is_set() and not self.connected.is_set():
            host = self.hosts[self.host_i]
            try:
                self.c.loop_stop()
                self.c.connect(host, self.args.port, keepalive=self.args.keepalive)
                self.c.loop_start()
                if self.connected.wait(5):
                    return
                self.log_event("connect_timeout", host)
            except OSError as e:
                P_ERR.inc()
                self.log_event("connect_error", f"{host}: {e}")
            self.host_i = (self.host_i + 1) % len(self.hosts)
            time.sleep(1)

    def _reconnect(self):
        time.sleep(1)
        if not self.connected.is_set():  # paho 자체 재접속(같은 주소)이 먼저 성공했을 수 있음
            self.host_i = (self.host_i + 1) % len(self.hosts)
            self.connect_loop()
        self.reconnecting = False

    def run(self):
        period = 1.0 / self.args.rate
        gap = period / max(1, len(self.vehicles))
        self.connect_loop()
        nxt = time.perf_counter()
        while not self.stop.is_set():
            for v in self.vehicles:
                if self.stop.is_set():
                    break
                info = self.c.publish(f"vehicles/{v.vid}/telemetry", v.next_payload(self.args.run_id), qos=self.args.qos)
                self.inflight[info.mid] = time.perf_counter()
                P_SENT.inc()
                with lock:
                    totals["sent"] += 1
                nxt += gap
                sleep = nxt - time.perf_counter()
                if sleep > 0:
                    time.sleep(sleep)
            if not self.connected.is_set() and not self.reconnecting:
                # 차량은 멈추지 않으므로 메시지는 계속 만들어 큐에 쌓고, 재접속은 별도 스레드에서 다음 호스트로 시도
                self.reconnecting = True
                threading.Thread(target=self._reconnect, daemon=True).start()
        # 남은 메시지 전송 대기
        deadline = time.time() + 10
        while self.inflight and time.time() < deadline:
            time.sleep(0.2)
        self.c.disconnect()
        self.c.loop_stop()


def main():
    ap = argparse.ArgumentParser(description="vehicle telemetry simulator")
    ap.add_argument("--hosts", default=os.getenv("MQTT_HOSTS", "localhost"), help="쉼표로 구분한 브로커/LB 주소")
    ap.add_argument("--port", type=int, default=int(os.getenv("MQTT_PORT", "1883")))
    ap.add_argument("--user", default=os.getenv("MQTT_USER", "device"))
    ap.add_argument("--password", default="", help="가능하면 MQTT_PASS 환경 변수를 쓰세요")
    ap.add_argument("--vehicles", type=int, default=100)
    ap.add_argument("--connections", type=int, default=10)
    ap.add_argument("--rate", type=float, default=1.0, help="차량 1대가 초당 보내는 메시지 수")
    ap.add_argument("--duration", type=int, default=60, help="초. 0이면 Ctrl+C까지")
    ap.add_argument("--qos", type=int, default=1, choices=[0, 1])
    ap.add_argument("--keepalive", type=int, default=5, help="짧을수록 브로커 장애를 빨리 감지")
    ap.add_argument("--run-id", default=uuid.uuid4().hex[:8])
    ap.add_argument("--vehicle-prefix", default="car")
    ap.add_argument("--metrics-port", type=int, default=0)
    ap.add_argument("--out", default="results", help="결과 CSV를 저장할 폴더")
    args = ap.parse_args()

    if args.metrics_port:
        start_http_server(args.metrics_port)
    vehicles = [Vehicle(f"{args.vehicle_prefix}{i:05d}") for i in range(args.vehicles)]
    conns = max(1, min(args.connections, args.vehicles))
    stop = threading.Event()
    links = [Link(i, vehicles[i::conns], args, stop) for i in range(conns)]
    print(f"run_id={args.run_id} hosts={args.hosts} vehicles={args.vehicles} connections={conns} "
          f"target={args.vehicles * args.rate:.0f} msg/s qos={args.qos}", flush=True)
    for l in links:
        l.start()

    t0 = time.time()
    last = {"sent": 0, "acked": 0}
    rows = []
    try:
        while args.duration == 0 or time.time() - t0 < args.duration:
            time.sleep(5)
            with lock:
                s, a = totals["sent"], totals["acked"]
                lat = lat_samples[:]
                lat_samples.clear()
            up = sum(1 for l in links if l.connected.is_set())
            row = {"t": int(time.time() - t0), "sent_per_s": (s - last["sent"]) / 5, "acked_per_s": (a - last["acked"]) / 5,
                   "connected": up, "p50_ms": percentile(lat, 50) * 1000, "p95_ms": percentile(lat, 95) * 1000,
                   "unacked": s - a}
            rows.append(row)
            last = {"sent": s, "acked": a}
            print(f"[{row['t']:>4}s] sent {row['sent_per_s']:7.1f}/s  acked {row['acked_per_s']:7.1f}/s  "
                  f"conn {up}/{conns}  puback p50 {row['p50_ms']:6.1f}ms p95 {row['p95_ms']:6.1f}ms  "
                  f"unacked {row['unacked']}", flush=True)
    except KeyboardInterrupt:
        pass
    stop.set()
    for l in links:
        l.join(timeout=15)

    os.makedirs(args.out, exist_ok=True)
    base = os.path.join(args.out, f"run_{args.run_id}")
    with open(base + "_series.csv", "w", newline="") as f:
        w = csv.DictWriter(f, fieldnames=list(rows[0].keys()) if rows else ["t"])
        w.writeheader()
        w.writerows(rows)
    with open(base + "_events.csv", "w", newline="") as f:
        w = csv.DictWriter(f, fieldnames=["time", "epoch", "link", "host", "event", "detail", "gap_s"])
        w.writeheader()
        w.writerows(events)
    gaps = [e["gap_s"] for e in events if e["event"] == "reconnected"]
    sent, acked = totals["sent"], totals["acked"]
    print("\n=== 요약 ===")
    print(f"run_id            : {args.run_id}")
    print(f"보낸 메시지       : {sent}")
    print(f"PUBACK 받은 메시지: {acked} ({(acked / sent * 100 if sent else 0):.3f}%)")
    print(f"평균 처리량       : {sent / max(1, time.time() - t0):.1f} msg/s")
    if gaps:
        print(f"재접속            : {len(gaps)}회, 최대 {max(gaps):.2f}s, p95 {percentile(gaps, 95):.2f}s")
    print(f"결과 파일         : {base}_series.csv, {base}_events.csv")
    print("DB 유실 확인      : tests/load/check_loss.sql 에 run_id를 넣어 실행")


if __name__ == "__main__":
    main()
