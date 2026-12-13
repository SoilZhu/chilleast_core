# Hot Water Interface Contract (`/api/campus/hot-water/*`)

- **Core Mapping**: `HotWaterGateway`, `HotWaterParser`
- **Upstream Host**: `https://fin-serv.hunau.edu.cn` (requires `openid` from campus card session; form-urlencoded plaintext POSTs with `Referer: https://fin-serv.hunau.edu.cn/waterpage/waterHomePage?openid=<openid>`)
- **Fixtures & Schemas**:
  - `test/fixtures/hot-water/` (`open-valve-ok.json`, `open-valve-busy.json`, `open-valve-offline.json`, `records.json`, `schema-valve-ok.json`, `schema-records.json`)
- **Tests**: `test/hot_water_gateway_test.dart`, `test/golden_test.dart`

---

## Endpoints

### 1. `POST /api/campus/hot-water/start`
Opens the hot water valve for a 6-digit device code (`POST /boiling/termcodeOpenValve`).
- **Request Body**:
```ts
interface HotWaterStartRequest {
  poscode: string; // 6-digit device code
}
```
- **Response (`200 OK`)**:
```ts
interface HotWaterValveResult {
  poscode: string;
  posname: string;
}
```
- **Error Mapping**:
  - Upstream `cmdrecno == "9"` (or busy hints) -> `busy`
  - Upstream `cmdrecno == "-1"` (or offline hints) -> `offline`
  - Other failures -> `unknown`

### 2. `POST /api/campus/hot-water/stop`
Ends hot water usage and triggers settlement (`POST /boiling/endUse`).
- **Request Body**:
```ts
interface HotWaterStopRequest {
  poscode: string;
}
```
- **Response (`200 OK`)**: `{ success: boolean }`

### 3. `GET /api/campus/hot-water/records`
Fetches hot water consumption records in upstream order (`POST /bathroom/getUseWaterRecord`).
- **Response (`200 OK`)**: `HotWaterRecord[]` (or `{ records: HotWaterRecord[] }`)
```ts
interface HotWaterRecord {
  poscode: string;
  beginTime: string;
  duration: string;
  amount: string;
}
```
