# Academic Interface Contract (`/api/academic/*`)

- **Core Mapping**: `TimetableGateway`, `ScoreGateway`, `ExamGateway`, `ClassroomGateway`
- **Upstream Hosts**:
  - `https://ydjwxt.hunau.edu.cn` (Timetable, Scores, Semesters — requires YDJWXT OAuth `token`)
  - Chaoxing Exam endpoints (Exams — requires Chaoxing Passport cookies)
  - `https://portal.hunau.edu.cn` (`/pc/view/kxClassRoomIndex`, `/pc/view/refreshKxClassRoom` — Classrooms)
- **Fixtures & Schemas**:
  - `test/fixtures/timetable/` (`week-json.json`, `legacy-timetable.html`, `schema-week.json`, `schema-html-courses.json`)
  - `test/fixtures/scores/` (`semester-list.json`, `term-gpa.json`, `token-expired.json`, `schema-semesters.json`, `schema-scores.json`)
  - `test/fixtures/exams/` (`exam-list.html`, `schema-exam-detail.json`)
  - `test/fixtures/classrooms/` (`inquiry-options.html`, `rooms.json`, `schema-rooms.json`)

---

## Endpoints

### 1. `GET /api/academic/timetable`
Fetches semester timetable across weeks (`1..maxWeeks`, default `20`).

**Query Params**:
- `week` (optional `number`, `1..20`): fetch single week raw/parsed if specified
- `firstWeekMonday` (optional ISO date `yyyy-MM-dd`)

**Response (`200 OK`)**
```ts
interface CourseModel {
  courseName: string;
  teacher: string;
  location: string;
  weekday: number;      // 1..7
  startSection: number; // 1-based
  endSection: number;
  weeks: number[];      // e.g. [1, 2, 3, ...]
  rawTime?: string;
}

interface TimetableResponse {
  ok: true;
  data: {
    courses: CourseModel[];
    firstWeekMonday?: string;
  };
}
```

---

### 2. `GET /api/academic/semesters`
Fetches available semester list from YDJWXT.

**Response (`200 OK`)**
```ts
interface SemesterModel {
  id: string;    // e.g. "2025-2026-1"
  name: string;  // display label
}

interface SemestersResponse {
  ok: true;
  data: SemesterModel[];
}
```

---

### 3. `GET /api/academic/scores`
Fetches course scores for a semester.

**Query Params**:
- `semester` (required `string`): semester ID from `/api/academic/semesters`

**Response (`200 OK`)**
```ts
interface ScoreModel {
  courseName: string;
  score: string;
  credit: string;
  gpa?: string;
  courseType?: string;
  semester?: string;
}

interface ScoresResponse {
  ok: true;
  data: ScoreModel[];
}
```

---

### 4. `GET /api/academic/exams`
Fetches pending/upcoming exams with resolved timing details.

**Response (`200 OK`)**
```ts
interface ExamScheduleModel {
  courseName: string;
  examTime: string;
  location: string;
  seat?: string;
  status?: string;
  taskUrl?: string;
}

interface ExamsResponse {
  ok: true;
  data: ExamScheduleModel[];
}
```

---

### 5. `GET /api/academic/classrooms`
Queries empty classrooms (or returns filter options when `options=true` / params omitted).

**Query Params**:
- `options` (optional `boolean`): if `true`, returns filter options parsed from `/pc/view/kxClassRoomIndex`
- `building` (`jxl`, required for query)
- `week` (`zc`, required for query — week number)
- `jc` (required for query — section slot)
- `day` (`week`, required for query — weekday value)

*(Note: Upstream `/pc/view/refreshKxClassRoom` maps `building -> jxl`, `day -> week`, `week -> zc`, `jc -> jc`.)*

**Response (`200 OK`)**
```ts
interface ClassroomInquiryOptions {
  buildings: string[];
  sections: string[];
  weeks: string[];
  days: Array<{ label: string; value: string }>;
}

interface ClassroomModel {
  JSMC: string; // room name
  ZWS: string;  // seat capacity
}
```
