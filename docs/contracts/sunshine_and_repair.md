# Sunshine & Repair Interface Contract (`/api/campus/sunshine/*`, `/api/campus/repair/*`)

---

## Part A: Sunshine Service (`/api/campus/sunshine/*`, alias `/api/sunshine/*`)

- **Core Mapping**: `SunshineGateway`
- **Upstream Host**: `https://sun.hunau.edu.cn`
- **Encoding Note**: Upstream pages & form submissions use **GBK** encoding (`encodeGbkForm`, and some HTML pages declare UTF-8 while serving GBK — handle via `TextDecoder('gbk')` / GBK encoder in Workers).
- **Fixtures & Schemas**: `test/fixtures/sunshine/` (`departments-gbk.json`, `letters-gbk.json`, `ticket-detail-gbk.json`, `form-gbk.html`, `form-lying-utf8.html`, `schema-letters.json`, `schema-ticket-detail.json`)

### Endpoints
1. `GET /api/campus/sunshine/departments` — Fetches `SunshineIdentity` (`{ cardCode, name, phone, email }`) + available departments (`fetchForm()`).
2. `GET /api/campus/sunshine/statistics` — Fetches ticket counts (`{ total, processing, completed }`, `fetchStatistics()`).
3. `GET /api/campus/sunshine/letters` — Fetches public letter list (`fetchLetters()`).
4. `GET /api/campus/sunshine/completed-letters?pageIndex=1&pageSize=20` — Fetches paginated completed public letters (`fetchCompletedLetters()`, returns `SunshineLetterPage`).
5. `GET /api/campus/sunshine/my-tickets` — Fetches the current user's submitted tickets (`fetchMyTickets()`, returns `SunshineTicketDetail[]`).
6. `GET /api/campus/sunshine/detail?id=<id>` — Fetches `SunshineTicketDetail`.
7. `POST /api/campus/sunshine/submit` — Submits a new appeal (does **not** auto-retry writes).
   - **Body**: `{ deptId, deptName, type, title, content, username, phone, email, finishTime, cardCode }` (also accepts raw upstream keys)
   - **Response (`200 OK`)**: `{ result: '1' | '2' | 'errer' | 'unknown', success: boolean }`

---

## Part B: Campus Repair Platform (`/api/campus/repair/*`, alias `/api/repair/*`)

- **Core Mapping**: `RepairGateway`
- **Upstream Host**: `https://bxpt.hunau.edu.cn` (`/relax/sso/cas/login`, `/relax/mobile/index.html`, JSON-RPC endpoints)
- **Auth Stamp**: `RepairGatewayImpl.computeStamp` uses `MD5("jsonrpc: ...")` + hex timestamp.
- **Fixtures & Schemas**: `test/fixtures/repair-orders/` (`order-list.json`, `order-detail.json`, `lookup-choices.json`, `schema-order-list.json`)

### Endpoints
1. `GET /api/campus/repair/catalogs` — Returns repair catalogs (`RepairCatalogs`) & form/lookup choices.
2. `GET /api/campus/repair/orders`
   - **Query Params**: `ongoing` (`boolean`, default `true`), `isDraft` (`boolean`, default `false`), `pageIndex` (`number`, default `1`), `pageSize` (`number`, default `10`)
   - **Response (`200 OK`)**: `RepairOrder[]`
3. `GET /api/campus/repair/orders/detail?id=<orderId>` — Fetches full `RepairOrder` with activity logs, attachments, and workflow actions.
4. `POST /api/campus/repair/submit` — Submits a repair order or saves a draft (`isDraft?: boolean`).
5. `POST /api/campus/repair/cancel` — Cancels a repair order (`orderId` / `order` + optional `action`).
