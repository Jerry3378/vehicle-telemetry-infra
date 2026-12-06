// 조회 API 부하 테스트 (k6). 목표: 50 RPS에서 p95 ≤ 300ms, 에러율 < 1%
//   docker run --rm -i --network host -e BASE=http://<LB_IP>:8080 grafana/k6:0.54.0 run - < tests/load/api_load.js
import http from 'k6/http';
import { check } from 'k6';

const BASE = __ENV.BASE || 'http://localhost:8081';
const VEHICLES = Number(__ENV.VEHICLES || 1000);

export const options = {
  scenarios: {
    api: { executor: 'constant-arrival-rate', rate: Number(__ENV.RPS || 50), timeUnit: '1s',
           duration: __ENV.DURATION || '3m', preAllocatedVUs: 50, maxVUs: 200 },
  },
  thresholds: {
    http_req_duration: ['p(95)<300'],
    http_req_failed: ['rate<0.01'],
  },
};

export default function () {
  const id = `car${String(Math.floor(Math.random() * VEHICLES)).padStart(5, '0')}`;
  const r = http.get(`${BASE}/api/vehicles/${id}/latest`, { tags: { name: 'latest' } });
  check(r, { 'status 200/404': (x) => x.status === 200 || x.status === 404 });
}
