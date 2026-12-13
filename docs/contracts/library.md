# Library Interface Contract (`/api/library/*`)

- **Core Mapping**: `LibraryGateway`, `LibraryBookGateway`
- **Upstream Hosts**:
  - Chaoxing Seat Reservation (`https://office.chaoxing.com/data/apps/seat/...`, requires Chaoxing Passport cookies)
  - HUNAU OPAC Book Search (public / portal OPAC HTML endpoints)
- **Fixtures & Schemas**:
  - `test/fixtures/library/` (`seat-config.json`, `seat-info.json`, `seat-startend.json`, `search-list.html`, `book-detail.html`, `schema-seat-match.json`, `schema-book-search.json`, `schema-book-detail.json`)

---

## Seat Reservation Endpoints

### 1. `GET /api/library/seats`
Fetches library seat index data (active & recent reservations, config).

**Response (`200 OK`)**: `LibraryIndexData` (`currentReserves`, `historyReserves`, config).

### 2. `GET /api/library/rooms`
Fetches reading rooms for a date.
- **Query Params**: `day` (required `yyyy-MM-dd`)
- **Response (`200 OK`)**: `LibraryRoomModel[]`

### 2b. `GET /api/library/seats/reserve-window/check`
Checks whether a reading room's reservation window is open for `day`.
- **Query Params**: `roomId` (required `number`), `day` (required `yyyy-MM-dd`)
- **Response (`200 OK`)**: `Record<string, unknown>`

### 3. `GET /api/library/seats/grid`
Fetches seat grid coordinates and obstacles for a reading room.
- **Query Params**: `roomId` (required `number`)
- **Response (`200 OK`)**: `LibrarySeatGridData`

### 4. `GET /api/library/seats/used`
Fetches occupied seat numbers in `[startTime, endTime]`.
- **Query Params**: `roomId` (`number`), `day` (`yyyy-MM-dd`), `startTime` (`HH:mm`), `endTime` (`HH:mm`)
- **Response (`200 OK`)**: `{ usedSeats: string[] }`

### 5. `GET /api/library/levels`
Fetches building/floor/room hierarchy names.
- **Query Params**: `type` (`0`=building, `1`=floor, `2`=room), `firstLevelName` (optional), `secondLevelName` (optional)
- **Response (`200 OK`)**: `string[]`

### 6. `GET /api/library/seats/start-end-time`
Fetches live open/close times and current date for quick reservation.
- **Response (`200 OK`)**: `Record<string, unknown>`

### 7. `POST /api/library/seats/reserve`
Submits a standard seat reservation.
- **Body**: `{ roomId: number, seatNum: string, day: string, startTime: string, endTime: string }`
- **Response (`200 OK`)**: `LibraryReserveModel`

### 8. `POST /api/library/seats/match`
Matches an available seat for quick reservation (and optionally submits).
- **Body**: `{ startTime: string, endTime: string, firstLevelName?: string, secondLevelName?: string, thirdLevelName?: string }`
- **Response (`200 OK`)**: `LibraryMatchedSeatModel`

### 9. `POST /api/library/seats/sign`
Signs in to an active reservation.
- **Body**: `LibraryReserveModel` fields (e.g. `id`, `roomId`, `seatNum`, `day`, `startTime`, `endTime`)
- **Response (`200 OK`)**: `{ success: boolean }`

### 10. `POST /api/library/seats/sign-back`
Signs back (releases) a seated reservation.
- **Body**: `LibraryReserveModel` fields + optional `objectId`
- **Response (`200 OK`)**: `{ success: boolean }`

### 11. `POST /api/library/seats/cancel`
Cancels an active reservation.
- **Body**: `{ reserveId: number }`
- **Response (`200 OK`)**: `{ success: boolean }`

---

## OPAC Book Search Endpoints

### 12. `GET /api/library/books`
Searches library books across paginated OPAC results.
- **Query Params**: `keyword` (required `string`), `searchType` (optional `string`, default `'title'`)
- **Response (`200 OK`)**:
```ts
interface LibraryBook {
  title: string;
  author: string;
  isbn: string;
  callNumber: string;
  detailParam: string;
}

interface LibraryBookSearchResult {
  totalCount: number;
  books: LibraryBook[];
}
```

### 13. `GET /api/library/books/detail`
Fetches detailed bibliographic metadata and physical holdings.
- **Query Params**: `detailParam` (required `string`)
- **Response (`200 OK`)**: `LibraryBookDetail` (catalog metadata + `holdings[]` with barcode, location, status).

---

## Seat Reservation History Endpoint

### 14. `GET /api/library/reserve-history`
Fetches a cursor-paginated page of seat reservation history (backing Chaoxing `/data/apps/seat/reservelist`).
- **Query Params**:
  - `indexId` (optional `number`, default `0`; pass the previous page's last `id` for next page)
  - `pageSize` (optional `number`, default `20`)
  - `type` (optional `number`, default `-1`)
- **Response (`200 OK`)**:
```ts
interface LibraryReserveHistoryPage {
  reserveList: Array<{
    id: number;
    roomId: number;
    deptId: number;
    seatNum: string;
    startTime: number;
    endTime: number;
    signInTime?: number | null;
    signBackTime?: number | null;
    learnDuration: number; // milliseconds
    status: number; // 2=signedOut, 7=completed/expired
    firstLevelName: string;
    secondLevelName: string;
    thirdLevelName: string;
    today: string;
    type: number;
  }>;
  exitNextPage: boolean;
}
```
