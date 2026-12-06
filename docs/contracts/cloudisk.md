# Cloudisk & Cloud Backup Interface Contract (`/api/study/cloudisk/*`, `/api/cloudisk/*`)

- **Core Mapping**: `CloudiskGateway`, `CloudiskBackupGateway`
- **Upstream Host**: `https://pan-yz.cldisk.com` (Chaoxing Cloudisk; requires Chaoxing Passport cookies + `puid` / `_token` / `cx_p_token` from `/pcuserpan/...`)
- **Fixtures & Schemas**: `test/fixtures/cloudisk-backup/` (`pan-home.html`, `listres-directory.json`, `listing-both-tracks.json`, `listing-modern-only.json`, `listing-legacy-only.json`, `listing-retention.json`, `modern-document.json`, `schema-document.json`, `schema-listing.json`)

---

## Cloudisk File Endpoints

Both `/api/study/cloudisk/*` and `/api/cloudisk/*` prefixes are supported:

### 1. `GET /api/study/cloudisk/files`
Lists files/folders inside `parentId`.
- **Query Params**: `parentId` (required `string`, root folder from `CloudiskSession`), `page` (`number`, default `1`), `size` (`number`, default `60`)
- **Response (`200 OK`)**: `CloudiskListResult`

### 2. `POST /api/study/cloudisk/upload`
Uploads bytes/JSON into `folderId`.
- **Body**: `{ folderId: string, filename: string, contentBase64: string }` (or JSON string)
- **Response (`200 OK`)**: upstream receipt metadata (`Record<string, unknown>`)

### 3. `GET /api/study/cloudisk/download`
Downloads file bytes for `resid`.
- **Query Params**: `resid`, `encryptedId`, `puid`, `folderId`
- **Response (`200 OK`)**: binary bytes (`application/octet-stream`) or base64 wrapper

### 4. `POST /api/study/cloudisk/delete`
Deletes a resource from Cloudisk.
- **Body**: `{ resid: string, encryptedId: string, puid: string }`
- **Response (`200 OK`)**: `{ deleted: true }`

---

## Dual-Track Cloud Backup Protocol (`CloudiskBackupGateway`)

Used by both `chilleast` (Flutter) and `chilleast-browser` (TS Worker) to keep user settings, timetable rules, and saved electricity rooms synchronized safely:

1. **Naming Tracks**:
   - Modern track: `chilleast-modern-<yyyyMMdd-HHmmss>.json` (`format: "modern"`)
   - Legacy/compat track: `chilleast-backup-b-<yyyyMMdd-HHmmss>.json` (fixed `b` slot)
2. **Read Arbitration (`readLatestBackup`)**:
   - List root directory -> pick branch (`modern` / `legacy-only` / `merged`) -> download and merge if needed.
   - If no matching backup exists, throws `CloudiskBackupNotFoundException` (`code: "backup_not_found"`) containing `listedNames` for diagnostics.
3. **Write & Retention (`writeBackup`)**:
   - Preserve all existing `settings` and unrelated `localData` keys when updating a single field.
   - After upload, **verify the new file appears in root listing** before pruning strictly older files on the same track.
