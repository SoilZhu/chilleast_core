# Study & Notices Interface Contract (`/api/study/*`, `/api/campus/notices/*`)

- **Core Mapping**: `HomeworkGateway`, `NoticeGateway`
- **Upstream Hosts**: Chaoxing Study / Notice APIs (requires Chaoxing Passport cookies)

---

## Endpoints

### 1. `GET /api/study/homework`
Fetches homework list for the authenticated student.

**Query Params**:
- `studentId` (optional `string`; falls back to authenticated `PortalIdentity.username`)

**Response (`200 OK`)**
```ts
interface HomeworkModel {
  id: string;
  title: string;
  courseName: string;
  deadline?: string;
  status: string;
  url?: string;
  isCompleted?: boolean;
}

interface HomeworkResponse {
  ok: true;
  data: HomeworkModel[];
}
```

---

### 2. `GET /api/campus/notices`
Fetches paginated campus notices.

**Query Params**:
- `lastValue` (optional `string`): pagination cursor from previous page
- `year` (optional `number`): filter by year

**Response (`200 OK`)**
```ts
interface NoticeItem {
  uuid: string;
  noticeId?: string;
  title: string;
  sender?: string;
  sendTime?: string;
  isRead?: boolean;
  summary?: string;
}

interface NoticesResponse {
  ok: true;
  data: {
    notices: NoticeItem[];
    lastValue?: string;
    hasMore: boolean;
  };
}
```

---

### 3. `GET /api/campus/notices/detail`
Fetches full detail payload for a notice.

**Query Params**:
- `uuid` (required `string`)

**Response (`200 OK`)**
```ts
interface NoticeDetailResponse {
  ok: true;
  data: Record<string, unknown>; // upstream notice detail JSON (`msg`)
  // Common rich fields parsed by `NoticeParser.parseNoticeDetail`:
  // - `rtf_content` (string, HTML), `isRtf` (0 | 1)
  // - `imgs` (array of { imgUrl, litimg?, width?, height?, litWidth?, litHeight? })
  // - `attachment` (JSON string array of { attachmentType, cid, att_clouddisk })
  // - `createrPic` (string, optional avatar URL), `createrPuid` (number, optional)
}
```

---

### 4. `POST /api/campus/notices/read`
Marks a notice as read.

**Request Body**
```ts
interface MarkNoticeReadRequest {
  noticeId: string;
}
```

**Response (`200 OK`)**
```ts
interface MarkNoticeReadResponse {
  ok: true;
  data: { read: true };
}
```
