# XGXT (Leave & Questionnaires) Interface Contract (`/api/xgxt/*`)

- **Core Mapping**: `LeaveGateway`, `QuestionnaireGateway`
- **Upstream Host**: `https://xgxt.hunau.edu.cn` (`/cas`, `/wap/main/welcome`)
- **Auth Note**: Uses CAS ticket exchange (`HunauAuthGateway.exchangeCasTicket`). Reads retry once on `302` redirect to CAS; writes do **not** auto-retry.
- **Fixtures & Schemas**: `test/fixtures/xgxt-leave/` (`apply-stu-list.json`, `apply-stu-detail.json`, `calculate.json`, `types.json`, `regions.json`, `schema-records.json`)

---

## Student Leave Endpoints (`/api/xgxt/leave*`)

### 1. `GET /api/xgxt/leave`
Lists student leave records (or single record detail if `id` is provided).
- **Query Params**: `id` (optional `string`)
- **Response (`200 OK`)**: `LeaveRecord[]` (or `LeaveDetail`)

### 2. `GET /api/xgxt/leave/types`
Fetches leave type dictionary items (`LeaveDictItem[]`) and/or 3-level region tree (`RegionNode[]`).

### 3. `GET /api/xgxt/leave/duration`
Calculates leave duration between two timestamps.
- **Query Params**: `start` (required `yyyy-MM-dd HH:mm`), `end` (required `yyyy-MM-dd HH:mm`)
- **Response (`200 OK`)**: `LeaveDuration`

### 4. `POST /api/xgxt/leave`
Submits a leave application (with optional attachment).
- **Body**: `{ fields: Record<string, string>, attachmentBase64?: string, attachmentFilename?: string }`

### 5. `POST /api/xgxt/leave/delete`
Cancels/deletes a pending leave record.
- **Body**: `{ id: string }`

---

## Questionnaire Endpoints (`/api/xgxt/questionnaires*`)

### 6. `GET /api/xgxt/questionnaires`
Lists available questionnaires (`QuestionnaireItem[]`).

### 7. `GET /api/xgxt/questionnaires/detail`
Fetches full questions for a questionnaire (`QuestionnaireDetail`).

### 8. `POST /api/xgxt/questionnaires/submit`
Submits questionnaire answers (note: multi-choice answers serialize as repeated form keys).
- **Body**: `{ detail: QuestionnaireDetail, answers: Record<string, unknown> }`
