# Performance & Soak Testing Suite

These scripts validate **Omega School ERP** LAN responsiveness and long-running stability using [k6](https://k6.io/).

## Prerequisites
- Install `k6` locally (or run via Docker `grafana/k6`).
- Run a bootstrapped Omega School ERP instance with synthetic demo data (`database/test_fixtures/synthetic_manipur_school.json`).

## Commands

### 1. 50-VU LAN Load Test
```bash
k6 run \
  -e BASE_URL=http://127.0.0.1:54800 \
  -e USERNAME=admin@kvps.test \
  -e PASSWORD=Password123 \
  tests/performance/k6-lan-load.js
```
Pass `-e SECTION_ID=<guid>` to include idempotent attendance session POST traffic, and `-e TOTP_CODE=123456` if MFA is enabled on the test account.

### 2. Multi-Hour Soak Test
```bash
k6 run \
  -e BASE_URL=http://127.0.0.1:54800 \
  -e USERNAME=admin@kvps.test \
  -e PASSWORD=Password123 \
  -e VUS=25 \
  -e DURATION=4h \
  tests/performance/k6-soak.js
```

## SLA Thresholds (Section 14)
| Metric | Target |
| --- | --- |
| Simple API latency (`health`, `me`, mutations) | p95 < 500 ms |
| Paginated list / sync delta latency | p95 < 1,000 ms |
| Unexpected HTTP error rate | < 1.0% (< 0.5% on soak) |
| Check pass rate | > 99% |

## Benchmark Report Template
| Field | Value |
| --- | --- |
| Date / Commit SHA | `YYYY-MM-DD` / `<sha>` |
| Host CPU / RAM / Disk | e.g., Core i5 / 16 GB RAM / NVMe SSD |
| OS & PostgreSQL Version | e.g., Windows 11 Pro / PG 16 |
| Synthetic Dataset Size | e.g., 1,500 students, 12,000 invoices |
| Simple p95 / p99 | `<ms>` / `<ms>` |
| List p95 / p99 | `<ms>` / `<ms>` |
| Error Rate | `<%>` |
| Peak API Memory (Start -> End) | `<MB>` -> `<MB>` |
| Notes / Regressions | None |
