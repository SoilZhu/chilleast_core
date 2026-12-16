# Academic Interface Contract (`/api/academic/*`)

- **Core Mapping**: `TimetableGateway`, `ScoreGateway`, `StudentProfileGateway`, `ExamGateway`, `ClassroomGateway`
- **Upstream Hosts**:
  - `https://ydjwxt.hunau.edu.cn` (Timetable, Scores, Semesters, Student Profile `/njwhd/student/my` — requires YDJWXT OAuth `token`)
  - Chaoxing Exam endpoints (Exams — requires Chaoxing Passport cookies)
  - `https://portal.hunau.edu.cn` (`/pc/view/kxClassRoomIndex`, `/pc/view/refreshKxClassRoom` — Classrooms)
- **Fixtures & Schemas**:
  - `test/fixtures/timetable/` (`week-json.json`, `legacy-timetable.html`, `schema-week.json`, `schema-html-courses.json`)
  - `test/fixtures/scores/` (`semester-list.json`, `term-gpa.json`, `token-expired.json`, `schema-semesters.json`, `schema-scores.json`)
  - `test/fixtures/student-profile/` (`my.json`, `expected-student-profile.json`, `schema-student-profile.json`)
  - `test/fixtures/exams/` (`exam-list.html`, `schema-exam-detail.json`)
  - `test/fixtures/classrooms/` (`inquiry-options.html`, `rooms.json`, `schema-rooms.json`)

---

## Endpoints

### 1. `GET /api/academic/timetable`
Fetches semester timetable across weeks (`1..maxWeeks`, default `20`).

- **Query Params**:
- `week` (optional `number`, `1..30`): fetch single week if specified
- `raw` (optional `boolean`, used with `week`): if `true`, returns the raw YDJWXT week JSON (`fetchRawWeekJson`)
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
Queries empty classrooms via YDJWXT (or returns filter options when `options=true` / query params omitted).

**Query Params**:
- `options` (optional `boolean`): if `true`, returns filter options (`dateRange`, `campuses`, `buildings`, `nodes`, `roomTypes`)
- `campusId` (optional `string`, used with `options=true`)
- `date` (required for query, `yyyy-MM-dd`)
- `nodeId` (required for query; alias `jc`)
- `buildingId` (optional `string`; alias `building`)
- `roomTypeCode` (optional `string`)

**Response (`200 OK`)**
```ts
interface ClassroomInquiryOptions {
  dateRange: Record<string, unknown> | null;
  campuses: Array<Record<string, unknown>>;
  buildings: Array<Record<string, unknown>>;
  nodes: Array<Record<string, unknown>>;
  roomTypes: Array<Record<string, unknown>>;
}

interface ClassroomModel {
  classroomId: string;
  classroomnumber: string;
  classroomname: string;
  seatnumber: string;
  xqmc: string;
  teachingBuildingName: string;
  idletime: string;
  time: string;
  sfzy: string;
  JSMC: string; // room name
  ZWS: string;  // seat capacity
}
```

---

### 6. `GET /api/academic/student-profile`
Fetches the current student's non-sensitive profile from YDJWXT (`POST /njwhd/student/my`). Sensitive upstream fields (`ksh`, `sfzjh`, `dh`, `idno`, `mz`, `zzmm`, `sfzczxkt`, `school`) are stripped and never exposed.

**Response (`200 OK`)**
```ts
interface StudentProfile {
  studentId: string;     // 学号 (studentID)
  name: string;          // 姓名
  gender: string;        // 性别
  dateBirth: string;     // 生日
  className: string;     // 班级
  majorName: string;     // 专业
  academy: string;       // 学院
  trainingLevel: string; // 学历层次
  inGrade: string;       // 年级
}

interface StudentProfileResponse {
  ok: true;
  data: StudentProfile;
}
```
