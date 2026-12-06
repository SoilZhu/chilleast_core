# Electricity Interface Contract (`/api/campus/electricity/*`, `/api/v1/electricity/*`)

- **Core Mapping**: `ElectricityGateway`, `DkywCrypto`
- **Upstream Host**: `https://fin-serv.hunau.edu.cn` (requires `openid` / `idserial` from campus card session; payloads use `DkywCrypto` encrypted `datajson`)
- **Tests**: `test/electricity_gateway_impl_test.dart`, `test/dkyw_crypto_test.dart`, `test/electricity_models_test.dart`

---

## Endpoints

Both `/api/campus/electricity/*` and `/api/v1/electricity/*` expose the same query semantics:

### 1. `GET /api/campus/electricity` (and `/api/v1/electricity`)
Returns saved/default room balance if configured, or queries by params.

### 2. `GET /api/campus/electricity/areas` (and `/api/v1/electricity/areas`)
Fetches available campus/apartment areas.
- **Response (`200 OK`)**: `ElectricityArea[]` (`{ areaName, ... }`)

### 3. `GET /api/campus/electricity/buildings` (and `/api/v1/electricity/buildings`)
Fetches buildings under an area.
- **Query Params**: `areaName` (required `string`)
- **Response (`200 OK`)**: `ElectricityBuilding[]`

### 4. `GET /api/campus/electricity/floors` (and `/api/v1/electricity/floors`)
Fetches floors under `areaName` and `buildingName` (if applicable).
- **Query Params**: `areaName`, `buildingName`

### 5. `GET /api/campus/electricity/rooms` (and `/api/v1/electricity/rooms`)
Fetches rooms under `areaName` and `buildingName`.
- **Query Params**: `areaName` (required), `buildingName` (required)
- **Response (`200 OK`)**: `ElectricityRoom[]` (`{ roomId, roomName, mertype, ... }`)

### 6. `GET /api/campus/electricity/balance` (and `/api/v1/electricity/balance`)
Queries current electricity balance for a room.
- **Query Params**: `areaName` (required), `buildingName` (required), `roomId` (required), `mertype` (required), `slot` (optional `number`)
- **Response (`200 OK`)**:
```ts
interface ElectricityBalance {
  balance: number;
  roomName: string;
  areaName: string;
  buildingName: string;
  roomId: string;
  mertype: string;
  updatedAt?: string;
}
```

### 7. `POST /api/campus/electricity/preorder`
Recharges electricity using campus card balance (`userlastbind` + `createPreThirdTrade`).
- **Request Body**:
```ts
interface ElectricityPreorderRequest {
  areaName: string;
  buildingName: string;
  roomId: string;
  roomName?: string;
  mertype: string;
  amount: number; // > 0 (RMB)
  slot?: number;
}
```
- **Response (`200 OK`)**: `{ success: boolean }`
