import http from 'k6/http';
import { check, group, sleep } from 'k6';

// Omega School ERP — 50-VU LAN Load Test (Section 14 SLA Gate)
// Usage:
//   k6 run -e BASE_URL=http://127.0.0.1:54800 -e USERNAME=admin@kvps.test -e PASSWORD=Password123 tests/performance/k6-lan-load.js
// Optional:
//   -e TOTP_CODE=123456 (if MFA is enabled)
//   -e ATTENDANCE_JSON='<synthetic batch JSON>' (enables idempotent attendance submission stress)

const BASE_URL = (__ENV.BASE_URL || 'http://127.0.0.1:54800').replace(/\/$/, '');
const USERNAME = __ENV.USERNAME || 'admin@kvps.test';
const PASSWORD = __ENV.PASSWORD || 'Password123';
const TOTP_CODE = __ENV.TOTP_CODE || '';
const batch = __ENV.ATTENDANCE_JSON && JSON.parse(__ENV.ATTENDANCE_JSON);
if (batch && !batch.items?.length) throw new Error('Supply synthetic attendance items');

export const options = {
  stages: [
    { duration: '30s', target: 15 },
    { duration: '2m', target: 50 },
    { duration: '30s', target: 0 },
  ],
  thresholds: {
    checks: ['rate==1'],
    'http_req_duration{endpoint:simple}': ['p(95)<500'],
    'http_req_duration{endpoint:list}': ['p(95)<1000'],
    http_req_failed: ['rate<0.01'],
    checks: ['rate>0.99'],
  },
};

export function setup() {
  const health = http.get(`${BASE_URL}/api/v1/health/live`, { tags: { endpoint: 'simple' } });
  check(health, { 'health live 200': (r) => r.status === 200 });

  const loginPayload = JSON.stringify({
    userNameOrEmail: USERNAME,
    password: PASSWORD,
    ...(TOTP_CODE ? { totpCode: TOTP_CODE } : {}),
  });

  const loginRes = http.post(`${BASE_URL}/api/v1/auth/login`, loginPayload, {
    headers: { 'Content-Type': 'application/json' },
    tags: { endpoint: 'simple' },
  });

  if (loginRes.status !== 200) {
    throw new Error(`Setup login failed (${loginRes.status}): ${loginRes.body}`);
  }

  return { token: loginRes.json('accessToken') };
}

export default function (data) {
  const authHeaders = {
    Authorization: `Bearer ${data.token}`,
    'Content-Type': 'application/json',
  };

  group('health-and-identity', () => {
    const ready = http.get(`${BASE_URL}/api/v1/health/ready`, {
      tags: { endpoint: 'simple' },
    });
    check(ready, { 'ready is 200': (r) => r.status === 200 });

    const me = http.get(`${BASE_URL}/api/v1/me`, {
      headers: authHeaders,
      tags: { endpoint: 'simple' },
    });
    check(me, { 'me is 200': (r) => r.status === 200 });
  });

  group('student-list', () => {
    const students = http.get(`${BASE_URL}/api/v1/students?page=1&pageSize=25`, {
      headers: authHeaders,
      tags: { endpoint: 'list' },
    });
    check(students, { 'students list 200': (r) => r.status === 200 });
  });

  group('sync-delta-pull', () => {
    const sync = http.get(`${BASE_URL}/api/v1/sync/changes?cursor=0`, {
      headers: authHeaders,
      tags: { endpoint: 'list' },
    });
    check(sync, { 'sync changes 200': (r) => r.status === 200 });
  });

  if (batch && __VU === 1 && __ITER === 0) {
    const headers = { ...authHeaders, 'Idempotency-Key': 'attendance-' + Date.now() };
    const submit = () => http.post(BASE_URL + '/api/v1/attendance/batch', JSON.stringify(batch), { headers });
    const initial = submit();
    const retry = submit();
    check(retry, { 'attendance persisted response replayed': r =>
      initial.status >= 200 && initial.status < 300 && r.status === initial.status && r.body === initial.body });
  }

  sleep(0.5);
}
