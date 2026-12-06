# Campus Card, Transactions & Dormitory Contract (`/api/campus/card*`, `/api/campus/dormitory`)

- **Core Mapping**: `CampusCardGateway`, `TransactionGateway`, `DormitoryGateway`, `DkywCrypto`
- **Upstream Hosts**:
  - `https://fin-serv.hunau.edu.cn` (Campus card & encrypted `datajson` endpoints)
  - `https://gy.hunau.edu.cn` (Dormitory info)
- **Fixtures & Schemas**:
  - `test/fixtures/campus-card/` (`virtualcard.html`, `schema-home-scan.json`, `schema-payment-code.json`)
  - `test/fixtures/dormitory/` (`dorm-page.html`, `schema-dormitory.json`)

---

## Campus Card Endpoints

### 1. `GET /api/campus/card`
Fetches campus card account info (`name`, `idserial`, `balance`).
- **Query Params**: `forceRefresh` (optional `boolean`, default `false`)
- **Response (`200 OK`)**:
```ts
interface CampusCardInfo {
  name: string;
  idserial: string;
  balance: string; // e.g. "0.10"
}
```

### 2. `GET /api/campus/card/payment-code`
Fetches virtual campus card payment QR code & paycode (55s cache TTL in core).
- **Query Params**: `forceRefresh` (optional `boolean`, default `false`)
- **Response (`200 OK`)**:
```ts
interface CampusCardPaymentCode {
  qrCodeBase64: string;
  paycode: string;
  name?: string;
  idserial?: string;
  balance?: string;
}
```

### 3. `GET /api/campus/card/records`
Queries campus card transaction history.
- **Query Params**:
  - `beginDate` (required `yyyy-MM-dd`)
  - `endDate` (required `yyyy-MM-dd`)
  - `tradeType` (optional `string`, `TransactionType.value`)
- **Response (`200 OK`)**: `TransactionRecord[]`

*(Note: Core also supports `getAlipayForm(amount)`, `createWeChatOrder(amount)`, `getWeChatDeepLink(mwebUrl)`, `queryWeChatPayStatus`, `queryOrderStatus(paycode)` via encrypted `DkywCrypto` `datajson` payloads if exposed on server.)*

---

## Dormitory Endpoint

### 4. `GET /api/campus/dormitory`
Fetches student dormitory, building, room, bed, and term info from `gy.hunau.edu.cn`.
- **Query Params**: `forceRefresh` (optional `boolean`, default `false`)
- **Response (`200 OK`)**:
```ts
interface DormitoryInfo {
  campus?: string;
  building?: string;
  room?: string;
  bed?: string;
  term?: string;
  rawCode?: string;
}
```
