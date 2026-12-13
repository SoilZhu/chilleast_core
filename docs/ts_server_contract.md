# ChillEast TS Server / Cloudflare Workers Interface Contract

This document is the master index for implementing a **stateless TypeScript server** (e.g. on Cloudflare Workers for `chilleast_browser`) aligned with `chilleast_core`.

---

## 1. Per-Domain Interface Contracts

Each API group has a dedicated specification under `docs/contracts/`:

| API Group | Document | Core Gateways / Components |
| --- | --- | --- |
| **Auth & Session** | [contracts/auth.md](contracts/auth.md) | `CampusSessionManager`, `HunauAuthGateway`, `CampusCookieJar`, `PortalIdentity`, `CimsLogin` |
| **Academic** | [contracts/academic.md](contracts/academic.md) | `TimetableGateway`, `ScoreGateway`, `ExamGateway`, `ClassroomGateway` |
| **Study & Notices** | [contracts/study_and_notices.md](contracts/study_and_notices.md) | `HomeworkGateway`, `NoticeGateway` |
| **Library** | [contracts/library.md](contracts/library.md) | `LibraryGateway`, `LibraryBookGateway` |
| **Campus Card & Dormitory** | [contracts/campus_life.md](contracts/campus_life.md) | `CampusCardGateway`, `TransactionGateway`, `DormitoryGateway` |
| **Electricity** | [contracts/electricity.md](contracts/electricity.md) | `ElectricityGateway`, `DkywCrypto` |
| **Hot Water** | [contracts/hot_water.md](contracts/hot_water.md) | `HotWaterGateway`, `HotWaterParser` |
| **Sunshine & Repair** | [contracts/sunshine_and_repair.md](contracts/sunshine_and_repair.md) | `SunshineGateway`, `RepairGateway` |
| **XGXT (Leave & Questionnaires)** | [contracts/xgxt.md](contracts/xgxt.md) | `LeaveGateway`, `QuestionnaireGateway` |
| **Cloudisk & Cloud Backup** | [contracts/cloudisk.md](contracts/cloudisk.md) | `CloudiskGateway`, `CloudiskBackupGateway` |

---

## 2. Shared Response & Error Envelope

All JSON endpoints return `Content-Type: application/json; charset=utf-8` (except binary downloads).

### Success
```json
{
  "ok": true,
  "data": {}
}
```

### Error
```json
{
  "ok": false,
  "error": {
    "code": "bad_request",
    "message": "Human-readable error message"
  }
}
```

Standard HTTP status & error codes:
- `400` — `bad_request`, `invalid_json`, `missing_credentials`
- `401` — `unauthorized` (`SessionExpiredException` / `AuthorizationException` / `AuthException`)
- `404` — `not_found`, `backup_not_found`
- `405` — `method_not_allowed`
- `413` — `payload_too_large`
- `502` — `upstream_changed` (`UpstreamChangedException`), `network_failure` (`NetworkFailureException`)

---

## 3. Health Endpoints

- `GET /health` -> `{ ok: true, data: { status: "ok", service: "chilleast_server" } }`
- `GET /api/health`, `GET /api`, `GET /api/` -> `{ ok: true, data: { status: "ok", service: "chilleast_server", version: "1.0.0", ... } }`

---

## 4. Cloudflare Workers Porting Notes

- **Stateless Session**: Serialize & encrypt `CampusCookieJar` + `PortalIdentity` into `X-Client-Session` (or store in KV / Durable Objects). See [contracts/auth.md](contracts/auth.md).
- **Test Parity**: Reuse `test/fixtures/**` and `schema-*.json` in your TS test suite (e.g. Vitest) to verify parser parity with `chilleast_core`.
- **Runtime Equivalents**:
  - `fast_gbk` -> `TextDecoder('gbk')` + lightweight GBK form encoder for Sunshine
  - `package:html` -> `cheerio` / `node-html-parser`
  - `encrypt` / `pointycastle` / `crypto` -> Web Crypto (`crypto.subtle`) or pure-TS crypto without Node built-ins
