# 02. 教务与学习（Academic）

本章详细说明 6 个教务与学习网关的接口签名、参数、返回值与调用样例：
- `TimetableGateway`（`api.timetable`）
- `ScoreGateway`（`api.scores`）
- `StudentProfileGateway`（`api.studentProfile`）
- `ExamGateway`（`api.exams`）
- `ClassroomGateway`（`api.classrooms`）
- `HomeworkGateway`（`api.homework`）
- `NoticeGateway`（`api.notices`）

---

## 1. 课表：`TimetableGateway` (`api.timetable`)

依赖移动教务系统（YDJWXT）Token，网关内部通过 `YdjwxtTokenDelegate` 自动获取并在过期时刷新。

### 1.1 `fetchRawWeekJson`

获取指定单周的原始 JSON 数据。

```dart
Future<Map<String, dynamic>> fetchRawWeekJson(int week)
```

| 参数 | 类型 | 必填 | 说明 |
| --- | --- | --- | --- |
| `week` | `int` | 是 | 周次，通常为 `1..20` |

- **返回值**：`Map<String, dynamic>`，上游返回的原始周课表 JSON。

### 1.2 `fetchSemesterTimetable`

并发拉取 `1..maxWeeks` 周课表并自动去重合并为整学期课表。

```dart
Future<TimetableFetchResult> fetchSemesterTimetable({
  int maxWeeks = 20,
  DateTime? firstWeekMonday,
  void Function(String progress)? onProgress,
})
```

| 参数 | 类型 | 必填 | 默认值 | 说明 |
| --- | --- | --- | --- | --- |
| `maxWeeks` | `int` | 否 | `20` | 最大拉取周数 |
| `firstWeekMonday` | `DateTime?` | 否 | `null` | 第一周周一日期，用于辅助推算周次日期 |
| `onProgress` | `void Function(String)?` | 否 | `null` | 进度文本回调 |

- **返回值 `TimetableFetchResult`**：
  - `courses` (`List<CourseModel>`)：合并后的课程列表；每门课程包含 `id`、`name`、`teacher`、`classroom`、`weeks`、`periods`、`dayOfWeek`（1-7）、`startPeriod`、`endPeriod`。

```dart
final raw = await api.timetable.fetchRawWeekJson(1);
print('第1周原始字段: ${raw.keys}');

final result = await api.timetable.fetchSemesterTimetable(
  maxWeeks: 20,
  firstWeekMonday: DateTime(2026, 9, 7),
  onProgress: (msg) => print('同步进度: $msg'),
);
for (final c in result.courses) {
  print('${c.name} | 周${c.dayOfWeek} ${c.startPeriod}-${c.endPeriod}节 | ${c.classroom} | ${c.teacher}');
}
```

---

## 2. 成绩与学期：`ScoreGateway` (`api.scores`)

### 2.1 `fetchSemesterList`

```dart
Future<List<SemesterModel>> fetchSemesterList()
```

- **返回值 `List<SemesterModel>`**：每项包含 `id`（如 `'2025-2026-2'`）、`name`、`isActive`（是否当前学期）。

### 2.2 `fetchScores`

```dart
Future<List<ScoreModel>> fetchScores({required String semester})
```

| 参数 | 类型 | 必填 | 说明 |
| --- | --- | --- | --- |
| `semester` | `String` | 是 | 学期 ID，由 `fetchSemesterList()` 返回的 `SemesterModel.id` 获取 |

- **返回值 `List<ScoreModel>`**：每项包含 `courseName`、`score`、`credit`、`dailyScore`、`examType`、`curriculumAttributes`、`courseNature`、`courseCode`、`id`。

```dart
final semesters = await api.scores.fetchSemesterList();
final current = semesters.firstWhere((s) => s.isActive, orElse: () => semesters.first);

final scores = await api.scores.fetchScores(semester: current.id);
for (final s in scores) {
  print('${s.courseName} | 成绩: ${s.score} | 学分: ${s.credit ?? "-"} | 性质: ${s.courseNature ?? "-"}');
}
```

---

## 2.1 学生个人信息：`StudentProfileGateway` (`api.studentProfile`)

通过移动教务 `/njwhd/student/my` 获取当前学生的非敏感基础信息（自动过滤身份证号、手机号、考生号、民族、政治面貌等敏感字段）。

### `fetchStudentProfile`

```dart
Future<StudentProfile> fetchStudentProfile()
```

- **返回值 `StudentProfile`**：仅包含 9 个公开字段：`studentId`（学号）、`name`（姓名）、`gender`（性别）、`dateBirth`（生日）、`className`（班级）、`majorName`（专业）、`academy`（学院）、`trainingLevel`（学历层次）、`inGrade`（年级）。

```dart
final profile = await api.studentProfile.fetchStudentProfile();
print('${profile.name} (${profile.studentId}) | ${profile.academy} ${profile.majorName}');
```

---

## 3. 考试安排：`ExamGateway` (`api.exams`)

基于超星学习通考试任务列表及详情页解析。

### 3.1 `fetchExams`

推荐直接调用此方法，自动并发拉取待考列表并解析每场考试的精确起止时间与考场信息。

```dart
Future<List<ExamScheduleModel>> fetchExams({DateTime? now})
```

- **参数**：`now` (`DateTime?`) 可选，用于过滤当前时间基准。
- **返回值 `List<ExamScheduleModel>`**：包含 `id`、`title`、`courseName`、`time`、`endTime`、`allTimes`、`rawTimeStrs`、`detailUrl`、`status`、`location`、`remarks`、`studentName`、`studentId`。

### 3.2 `fetchExamListItems` 与 `fetchExamDetail`

底层分步接口，用于自定义过滤或按需加载单场详情：

```dart
Future<List<Map<String, String>>> fetchExamListItems()
Future<ExamDetailInfo?> fetchExamDetail(String taskUrl)
```

- **`ExamDetailInfo` 字段**：`startTime`、`endTime`、`allTimes`、`rawTimeStrs`、`studentName`、`studentId`。

```dart
// 方式一：一站式获取已解析考试安排
final exams = await api.exams.fetchExams();
for (final e in exams) {
  print('${e.courseName} | ${e.time} ~ ${e.endTime} | ${e.location ?? "待定"}');
}

// 方式二：分步拉取
final items = await api.exams.fetchExamListItems();
if (items.isNotEmpty && items.first['taskUrl'] != null) {
  final detail = await api.exams.fetchExamDetail(items.first['taskUrl']!);
  print('考场时间: ${detail?.startTime} - ${detail?.endTime}');
}
```

---

## 4. 空教室与教室借用：`ClassroomGateway` (`api.classrooms`)

### 4.1 查询接口

| 方法 | 签名 | 说明 |
| --- | --- | --- |
| `fetchOptions` | `Future<ClassroomInquiryOptions> fetchOptions({String campusId = ''})` | 获取校区、教学楼、节次、教室类型及可查询日期范围 |
| `fetchBuildings` | `Future<List<ClassroomBuilding>> fetchBuildings({String campusId = ''})` | 获取指定校区下的教学楼列表 |
| `queryClassrooms` | `Future<List<ClassroomModel>> queryClassrooms({required String date, required String nodeId, String buildingId = '', String roomTypeCode = ''})` | 按日期（`yyyy-MM-dd`）和节次 ID 查询空教室 |

### 4.2 教室借用接口

| 方法 | 签名 | 说明 |
| --- | --- | --- |
| `fetchBorrowConfig` | `Future<ClassroomBorrowConfig> fetchBorrowConfig()` | 获取借用规则（最小字数、是否必填电话、是否跳过审批人等） |
| `fetchBorrowReviewers` | `Future<List<ClassroomReviewer>> fetchBorrowReviewers({required String classroomId, String ywcode = '007'})` | 获取指定教室的可选审批人 |
| `uploadBorrowAttachment` | `Future<void> uploadBorrowAttachment({required List<int> bytes, required String filename})` | 上传借用申请附件 |
| `submitBorrowApplication` | `Future<void> submitBorrowApplication(ClassroomBorrowRequest request)` | 提交借用申请 |
| `fetchBorrowRecords` | `Future<List<ClassroomBorrowRecord>> fetchBorrowRecords()` | 查询个人借用记录 |
| `revokeBorrowApplication` | `Future<void> revokeBorrowApplication({required String shid, required String jyid})` | 撤销待审核申请（参数取自 `ClassroomBorrowRecord.ywInstanceId` 与 `jsjyId`） |

### 4.3 完整调用样例

```dart
final options = await api.classrooms.fetchOptions();
final campusId = options.campuses.firstOrNull?.campusId ?? '';
final buildings = await api.classrooms.fetchBuildings(campusId: campusId);

final emptyRooms = await api.classrooms.queryClassrooms(
  date: '2026-10-12',
  nodeId: options.nodes.firstOrNull?.nodeId ?? '0102',
  buildingId: buildings.firstOrNull?.buildingId ?? '',
);

if (emptyRooms.isNotEmpty) {
  final room = emptyRooms.first;
  final config = await api.classrooms.fetchBorrowConfig();
  final reviewers = await api.classrooms.fetchBorrowReviewers(classroomId: room.classroomId);

  if (!config.skipReviewer && reviewers.isNotEmpty) {
    await api.classrooms.submitBorrowApplication(
      ClassroomBorrowRequest(
        classroomId: room.classroomId,
        borrowDate: '2026-10-12',
        nodeNumber: '0102',
        applyReason: '学术交流讨论会',
        phone: '13800138000',
        userIds: reviewers.first.userId,
        attendeeCount: '25',
      ),
    );
  }
}

final records = await api.classrooms.fetchBorrowRecords();
if (records.isNotEmpty) {
  await api.classrooms.revokeBorrowApplication(
    shid: records.first.ywInstanceId,
    jyid: records.first.jsjyId,
  );
}
```

---

## 5. 课程作业：`HomeworkGateway` (`api.homework`)

```dart
Future<List<HomeworkModel>> fetchHomeworkList({
  required String studentId,
  DateTime? now,
})
```

| 参数 | 类型 | 必填 | 默认值 | 说明 |
| --- | --- | --- | --- | --- |
| `studentId` | `String` | 是 | - | 学号 |
| `now` | `DateTime?` | 否 | `null` | 参考时间，用于计算待交/逾期状态 |

- **返回值 `List<HomeworkModel>`**：包含 `id`、`courseName`、`title`、`endTime`、`status`（`HomeworkStatus` 枚举）、`studentId`、`rawTimeStr`、`dataUrl`、`remarks`。

```dart
final sid = api.sessionManager.identity?.username ?? '202300000000';
final homeworks = await api.homework.fetchHomeworkList(studentId: sid);
for (final hw in homeworks) {
  print('[${hw.status.name}] ${hw.courseName} - ${hw.title} (截止: ${hw.endTime})');
}
```

---

## 6. 校园通知：`NoticeGateway` (`api.notices`)

### 6.1 方法列表

| 方法 | 签名 | 说明 |
| --- | --- | --- |
| `fetchMessageList` | `Future<NoticeResult> fetchMessageList({String? lastValue, int? year})` | 分页拉取通知列表；首页不传 `lastValue`，翻页传入上一页的 `nextLastValue` |
| `fetchNoticeDetail` | `Future<Map<String, dynamic>> fetchNoticeDetail(String uuid)` | 按通知 `uuid` 获取详细正文与附件信息 |
| `setNoticeRead` | `Future<void> setNoticeRead(String noticeId)` | 将指定通知标记为已读（传 `MessageModel.idCode`） |

### 6.2 调用样例

```dart
final page1 = await api.notices.fetchMessageList(year: 2026);
for (final msg in page1.messages) {
  print('${msg.title} | 发布人: ${msg.createrName} | 时间: ${msg.sendTime} | 已读: ${msg.isRead}');
}

if (page1.hasMore && page1.nextLastValue != null) {
  final page2 = await api.notices.fetchMessageList(
    lastValue: page1.nextLastValue,
    year: 2026,
  );
  print('第二页条数: ${page2.messages.length}');
}

if (page1.messages.isNotEmpty) {
  final target = page1.messages.first;
  final detail = await api.notices.fetchNoticeDetail(target.uuid);
  print('通知详情键: ${detail.keys}');
  await api.notices.setNoticeRead(target.idCode);
}
```
