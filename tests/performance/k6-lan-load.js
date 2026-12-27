import http from 'k6/http';
import { check, group, sleep } from 'k6';

// Omega School ERP — 50-VU LAN Load Test (Section 14 SLA Gate)
// Usage:
//   k6 run -e BASE_URL=http://127.0.0.1:54800 -e USERNAME=admin@kvps.test -e PASSWORD=Password123 tests/performance/k6-lan-load.js
// Optional:
//   -e TOTP_CODE=123456 (if MFA is enabled)
//   -e SECTION_ID=<guid> (enables idempotent attendance submission stress)

const BASE_URL = (__ENV.BASE_URL || 'http://127.0.0.1:54800').replace(/\/$/, '');
const USERNAME = __ENV.USERNAME || 'admin@kvps.test';
const PASSWORD = __ENV.PASSWORD || 'Password123';
const TOTP_CODE = __ENV.TOTP_CODE || '';
const SECTION_ID = __ENV.SECTION_ID || '';

export const options = {
  stages: [
    { duration: '30s', target: 15 },
    { duration: '2m', target: 50 },
    { duration: '30s', target: 0 },
  ],
  thresholds: {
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
    const sync = http.get(`${BASE_URL}/api/v1/sync/changes?since=0&limit=50`, {
      headers: authHeaders,
      tags: { endpoint: 'list' },
    });
    check(sync, { 'sync changes 200': (r) => r.status === 200 });
  });

  if (SECTION_ID) {
    group('idempotent-attendance-submit', () => {
      const idemKey = `k6-att-${__VU}-${__ITER}`;
      const payload = JSON.stringify({
        sectionId: SECTION_ID,
        date: new Date().toISOString().slice(0, 10),
        period: 'Morning',
        entries: [],
      });
      const res = http.post(`${BASE_URL}/api/v1/attendance/sessions`, payload, {
        headers: { ...authHeaders, 'Idempotency-Key': idemKey },
        tags: { endpoint: 'simple' },
      });
      check(res, { 'attendance status ok/validation': (r) => r.status >= 200 && r.status < 500 });
    });
  }

  sleep(0.5);
}
