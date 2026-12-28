import http from 'k6/http';
import { check, sleep } from 'k6';

// Omega School ERP — Configurable Soak Test
// Default: 20 VUs for 5m (override for multi-hour soak: -e VUS=25 -e DURATION=4h)
// Usage:
//   k6 run -e BASE_URL=http://127.0.0.1:54800 -e USERNAME=admin@kvps.test -e PASSWORD=Password123 tests/performance/k6-soak.js

const BASE_URL = (__ENV.BASE_URL || 'http://127.0.0.1:54800').replace(/\/$/, '');
const USERNAME = __ENV.USERNAME || 'admin@kvps.test';
const PASSWORD = __ENV.PASSWORD || 'Password123';
const TOTP_CODE = __ENV.TOTP_CODE || '';
const VUS = Number(__ENV.VUS || 20);
const DURATION = __ENV.DURATION || '5m';

export const options = {
  setupTimeout: '10m',
  scenarios: {
    soak: {
      executor: 'constant-vus',
      vus: VUS,
      duration: DURATION,
    },
  },
  thresholds: {
    checks: ['rate==1'],
    http_req_duration: ['p(95)<750', 'p(99)<1500'],
    http_req_failed: ['rate<0.005'],
  },
};

function login(user) {
  const loginRes = http.post(
    `${BASE_URL}/api/v1/auth/login`,
    JSON.stringify({
      userNameOrEmail: user.username,
      password: user.password,
      ...(TOTP_CODE ? { totpCode: TOTP_CODE } : {}),
    }),
    { headers: { 'Content-Type': 'application/json' } }
  );

  if (loginRes.status !== 200) {
    throw new Error(`Soak setup login failed (${loginRes.status}): ${loginRes.body}`);
  }
  return { access: loginRes.json('accessToken'), refresh: loginRes.json('refreshToken'), next: Date.now()+1200000 };
}

export function setup() {
  const users = __ENV.USERS_JSON && JSON.parse(__ENV.USERS_JSON);
  if (users && users.length < VUS) throw new Error('Provide a synthetic account per VU');
  return Array.from({ length: VUS }, (_, i) => {
    if (i) sleep(3.2);
    return login(users ? users[i] : { username: USERNAME, password: PASSWORD });
  });
}

let session;
export default function (data) {
  if (!session) session = data[__VU - 1];
  if (Date.now() >= session.next) {
    const response = http.post(BASE_URL + '/api/v1/auth/refresh', JSON.stringify({ refreshToken: session.refresh }),
      { headers: { 'Content-Type': 'application/json' } });
    if (!check(response, { 'refresh successful': r => r.status === 200 })) { sleep(30); return; }
    session = { access: response.json('accessToken'), refresh: response.json('refreshToken'), next: Date.now()+1200000 };
  }
  const headers = { Authorization: `Bearer ${session.access}` };

  const live = http.get(`${BASE_URL}/api/v1/health/ready`);
  check(live, { 'ready 200': (r) => r.status === 200 });

  const notices = http.get(`${BASE_URL}/api/v1/notices`, { headers });
  check(notices, { 'notices 200': (r) => r.status === 200 });

  const sync = http.get(`${BASE_URL}/api/v1/sync/changes?cursor=0`, { headers });
  check(sync, { 'sync 200': (r) => r.status === 200 });

  if (__ENV.STAFF_CHAT) check(http.get(BASE_URL + '/api/v1/chat/rooms', { headers }), { 'rooms 200': r => r.status === 200 });
  sleep(1.0);
}
