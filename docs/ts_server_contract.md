# ChillEast TS Server / Cloudflare Workers Interface Contract

This document defines the HTTP API contract and core SDK mapping for implementing a **stateless TypeScript server** (e.g. on Cloudflare Workers for `chilleast_browser`) aligned with `chilleast_core`.

---

## 1. Response & Error Envelope

All endpoints return `Content-Type: application/json; charset=utf-8` (except binary file downloads).

### Success
```json
{
  "ok": true,
  "data": {}
}
```
*(Optional top-level fields such as `"message"` may be included alongside `"ok"` and `"data"`.)*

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

Standard error codes:
- `400` — `bad_request`, `invalid_json`, `missing_credentials`
- `401` — `unauthorized` (session expired / missing auth)
- `404` — `not_found`
- `405` — `method_not_allowed`
- `413` — `payload_too_large`

---

## 2. Stateless Session / Cookie Transport (Cloudflare Workers)

In `chilleast_core`, `CampusSessionManager` and `CampusCookieJar` maintain cookies in memory/local storage.
For a **stateless Cloudflare Worker**:
1. `POST /api/auth/login` authenticates against HUNAU CAS (`HunauAuthGateway` equivalent), serializes the resulting `CampusCookieJar` + identity, encrypts/signs it (e.g. AES-GCM), and returns it as a session token (e.g. in `X-Client-Session` header or response payload).
2. Subsequent requests pass the token via `X-Client-Session` (or `Authorization: Bearer <token>`).
3. The Worker reconstructs the cookie jar per request, performs upstream calls, and returns an updated `X-Client-Session` if cookies were refreshed.

*(Alternatively, store the serialized `CampusCookieJar` in Cloudflare KV or Durable Objects keyed by session ID.)*

---

## 3. HTTP Endpoints

### Health
| Method | Path | Description |
| --- | --- | --- |
| `GET` | `/health` | Basic liveness check |
| `GET` | `/api/health`, `/api`, `/api/` | API health & capability status |

### Auth (`/api/auth/*`)
| Method | Path | Core Mapping | Notes |
| --- | --- | --- | --- |
| `POST` | `/api/auth/login` | `CampusSessionManager.loginWithCredentials` | Body: `{ oaId \| username, oaKey \| password }` |
| `GET` | `/api/auth/profile` | `CampusSessionManager.ensureAuthenticated` | Returns `{ username, realName, userId? }` |
| `POST` | `/api/auth/logout` | `CampusSessionManager.logout` | Clears session |

### Academic (`/api/academic/*`)
| Method | Path | Core Gateway |
| --- | --- | --- |
| `GET` | `/api/academic/timetable` | `TimetableGateway` |
| `GET` | `/api/academic/scores` | `ScoreGateway` |
| `GET` | `/api/academic/semesters` | `ScoreGateway` |
| `GET` | `/api/academic/exams` | `ExamGateway` |
| `GET` | `/api/academic/classrooms` | `ClassroomGateway` |

### Study & Notices
| Method | Path | Core Gateway |
| --- | --- | --- |
| `GET` | `/api/study/homework` | `HomeworkGateway` |
| `GET` | `/api/campus/notices` | `NoticeGateway` |
| `GET` | `/api/campus/notices/detail` | `NoticeGateway` |
| `POST` | `/api/campus/notices/read` | `NoticeGateway` |

### Library (`/api/library/*`)
| Method | Path | Core Gateway |
| --- | --- | --- |
| `GET` | `/api/library/seats` | `LibraryGateway` |
| `POST` | `/api/library/seats/reserve` | `LibraryGateway` |
| `GET` | `/api/library/rooms` | `LibraryGateway` |
| `GET` | `/api/library/seats/grid` | `LibraryGateway` |
| `GET` | `/api/library/seats/used` | `LibraryGateway` |
| `GET` | `/api/library/levels` | `LibraryGateway` |
| `GET` | `/api/library/seats/start-end-time` | `LibraryGateway` |
| `POST` | `/api/library/seats/match` | `LibraryGateway` |
| `POST` | `/api/library/seats/sign` | `LibraryGateway` |
| `POST` | `/api/library/seats/sign-back` | `LibraryGateway` |
| `POST` | `/api/library/seats/cancel` | `LibraryGateway` |
| `GET` | `/api/library/books` | `LibraryBookGateway` |
| `GET` | `/api/library/books/detail` | `LibraryBookGateway` |

### Campus Life (`/api/campus/*` & `/api/v1/electricity/*`)
| Method | Path | Core Gateway |
| --- | --- | --- |
| `GET` | `/api/campus/card` | `CampusCardGateway` |
| `GET` | `/api/campus/card/payment-code` | `CampusCardGateway` |
| `GET` | `/api/campus/card/records` | `TransactionGateway` |
| `GET` | `/api/campus/dormitory` | `DormitoryGateway` |
| `GET` | `/api/campus/electricity` (and `/api/v1/electricity`) | `ElectricityGateway` |
| `GET` | `/api/campus/electricity/areas` (and `/api/v1/...`) | `ElectricityGateway` |
| `GET` | `/api/campus/electricity/buildings` (and `/api/v1/...`) | `ElectricityGateway` |
| `GET` | `/api/campus/electricity/floors` (and `/api/v1/...`) | `ElectricityGateway` |
| `GET` | `/api/campus/electricity/rooms` (and `/api/v1/...`) | `ElectricityGateway` |
| `GET` | `/api/campus/electricity/balance` (and `/api/v1/...`) | `ElectricityGateway` |
| `POST` | `/api/campus/electricity/preorder` | `ElectricityGateway` |

### Sunshine & Repair
| Method | Path | Core Gateway |
| --- | --- | --- |
| `GET` | `/api/campus/sunshine/departments` (alias `/api/sunshine/...`) | `SunshineGateway` |
| `GET` | `/api/campus/sunshine/letters` (alias `/api/sunshine/...`) | `SunshineGateway` |
| `GET` | `/api/campus/sunshine/detail` (alias `/api/sunshine/...`) | `SunshineGateway` |
| `POST` | `/api/campus/sunshine/submit` (alias `/api/sunshine/...`) | `SunshineGateway` |
| `GET` | `/api/campus/repair/catalogs` (alias `/api/repair/...`) | `RepairGateway` |
| `GET` | `/api/campus/repair/orders` (alias `/api/repair/...`) | `RepairGateway` |
| `GET` | `/api/campus/repair/orders/detail` (alias `/api/repair/...`) | `RepairGateway` |
| `POST` | `/api/campus/repair/cancel` (alias `/api/repair/...`) | `RepairGateway` |
| `POST` | `/api/campus/repair/submit` (alias `/api/repair/...`) | `RepairGateway` |

### XGXT (Leave & Questionnaires)
| Method | Path | Core Gateway |
| --- | --- | --- |
| `GET` | `/api/xgxt/leave` | `LeaveGateway` |
| `POST` | `/api/xgxt/leave` | `LeaveGateway` |
| `GET` | `/api/xgxt/leave/types` | `LeaveGateway` |
| `GET` | `/api/xgxt/leave/duration` | `LeaveGateway` |
| `POST` | `/api/xgxt/leave/delete` | `LeaveGateway` |
| `GET` | `/api/xgxt/questionnaires` | `QuestionnaireGateway` |
| `GET` | `/api/xgxt/questionnaires/detail` | `QuestionnaireGateway` |
| `POST` | `/api/xgxt/questionnaires/submit` | `QuestionnaireGateway` |

### Cloudisk
| Method | Path | Core Gateway |
| --- | --- | --- |
| `GET` | `/api/study/cloudisk/files` (alias `/api/cloudisk/...`) | `CloudiskGateway` |
| `POST` | `/api/study/cloudisk/upload` (alias `/api/cloudisk/...`) | `CloudiskGateway` |
| `GET` | `/api/study/cloudisk/download` (alias `/api/cloudisk/...`) | `CloudiskGateway` |
| `POST` | `/api/study/cloudisk/delete` (alias `/api/cloudisk/...`) | `CloudiskGateway` |

---

## 4. Porting Notes for Cloudflare Workers (TypeScript)

- **Source of Truth**: Refer to `lib/src/auth/`, `lib/src/crypto/dkyw_crypto.dart`, `lib/src/parsers/`, and `lib/src/services/` in `chilleast_core` for exact upstream URLs, form parameters, headers, and HTML/JSON parsing rules.
- **Test Parity**: Reuse the HTML/JSON fixtures in `test/` of `chilleast_core` inside your TS test suite (e.g. Vitest) to guarantee parser parity across Dart and TypeScript.
- **Runtime Equivalents**:
  - `fast_gbk` -> `TextDecoder('gbk')`
  - `package:html` -> `cheerio` / `node-html-parser`
  - `encrypt` / `pointycastle` / `crypto` -> Web Crypto (`crypto.subtle`) or pure-TS crypto primitives without Node built-ins.
