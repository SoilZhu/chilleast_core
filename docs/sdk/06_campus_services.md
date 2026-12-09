# 06. 校务服务（Campus Services）

本章涵盖阳光服务（`SunshineGateway`）、后勤报修（`RepairGateway`）、学工请假（`LeaveGateway`）与学工问卷（`QuestionnaireGateway`）。

> **幂等提示**：`SunshineGateway.submit` 与 `QuestionnaireGateway.submit` 属于写操作，遇到超时或异常时**不会自动重试**，避免重复提交工单或问卷。

---

## 1. 阳光服务：`SunshineGateway` (`api.sunshine`)

数据源为 `sun.hunau.edu.cn`。

### 1.1 方法总览

| 方法 | 签名 | 说明 |
| --- | --- | --- |
| `fetchStatistics` | `Future<SunshineStatistics> fetchStatistics()` | 获取平台总件数、办理中、已办结统计 |
| `fetchLetters` | `Future<List<SunshineLetter>> fetchLetters()` | 获取公开信件列表 |
| `fetchCompletedLetters` | `Future<SunshineLetterPage> fetchCompletedLetters({int pageIndex = 1, int pageSize = 20})` | 分页获取已办结公开信件列表（需登录态） |
| `fetchMyTickets` | `Future<List<SunshineTicketDetail>> fetchMyTickets()` | 获取当前用户提交的个人工单列表（直接包含完整正文与处理备注） |
| `fetchTicketDetail` | `Future<SunshineTicketDetail> fetchTicketDetail(String id)` | 获取指定工单 `id` 的详细信息与处理备注 |
| `fetchForm` | `Future<SunshineFormData> fetchForm()` | 获取提交诉求所需的当前用户身份（`identity`）与受理部门列表（`departments`） |
| `submit` | `Future<String> submit({required SunshineIdentity identity, required SunshineDepartment department, required String type, required String title, required String content, required String phone, required String email, required String finishTime})` | 提交新诉求，返回工单号/结果标识 |

### 1.2 调用样例

```dart
final stats = await api.sunshine.fetchStatistics();
print('总计: ${stats.total}, 办理中: ${stats.processing}, 已办结: ${stats.completed}');

final letters = await api.sunshine.fetchLetters();
if (letters.isNotEmpty) {
  final detail = await api.sunshine.fetchTicketDetail(letters.first.id);
  print('受理部门: ${detail.handlingDepartment}, 备注: ${detail.remark}');
}

final completedPage = await api.sunshine.fetchCompletedLetters(pageIndex: 1, pageSize: 20);
print('已办结总数: ${completedPage.total}, 是否有下一页: ${completedPage.hasMore}');

final myTickets = await api.sunshine.fetchMyTickets();
for (final ticket in myTickets) {
  print('${ticket.title} [${ticket.statusLabel}] -> ${ticket.remark}');
}

final form = await api.sunshine.fetchForm();
final ticketId = await api.sunshine.submit(
  identity: form.identity,
  department: form.departments.first,
  type: '咨询',
  title: '关于体育馆开放时间的咨询',
  content: '请问周末羽毛球馆开放时间是否有调整？',
  phone: '13800138000',
  email: 'student@hunau.edu.cn',
  finishTime: '2026-10-20',
);
print('提交成功，工单 ID: $ticketId');
```

---

## 2. 后勤报修：`RepairGateway` (`api.repair`)

数据源为 `bxpt.hunau.edu.cn`。内置 4 个标准报修目录常量 `RepairCatalogs.catalogs`（后勤报修、校园网络报修、一校通报修、业务系统报修）。

### 2.1 方法总览

| 分类 | 方法 | 签名 | 说明 |
| --- | --- | --- | --- |
| 会话 | `bxptUserId` | `String? get bxptUserId` | 当前已认证的报修平台用户 ID |
| 会话 | `invalidateSession` | `void invalidateSession()` | 重置报修平台会话缓存 |
| 工单查询 | `fetchOrders` | `Future<List<RepairOrder>> fetchOrders({required bool ongoing, bool isDraft = false, int pageIndex = 1, int pageSize = 10})` | 分页查询进行中、已完成或草稿箱工单 |
| 工单详情 | `fetchOrderDetail` | `Future<RepairOrder> fetchOrderDetail(RepairOrder order)` | 拉取完整详情、流转日志、附件与可执行动作 |
| 工单详情 | `fetchOrderDetailById` | `Future<RepairOrder> fetchOrderDetailById(String orderId)` | 按工单 ID 拉取完整详情 |
| 表单加载 | `loadForm` | `Future<RepairFormSession> loadForm(RepairCatalog catalog)` | 为指定报修目录初始化新表单会话 |
| 表单加载 | `loadDraftForm` | `Future<RepairFormSession> loadDraftForm(RepairOrder order)` | 加载已有草稿工单的表单会话 |
| 选项查询 | `references` | `Future<List<RepairChoice>> references(String type, {String query = ''})` | 搜索 CMDB 引用型字段选项 |
| 选项查询 | `lookup` | `Future<List<RepairChoice>> lookup(String lookupType, {List<String>? notInNames})` | 获取字典下拉选项 |
| 附件 | `uploadAttachment` | `Future<RepairAttachment> uploadAttachment(RepairFormSession session, RepairField field, {required List<int> bytes, required String fileName})` | 为指定字段上传图片/文件附件 |
| 附件 | `deleteAttachment` | `Future<void> deleteAttachment(String fileId)` | 删除已上传附件 |
| 附件 | `fetchDraftAttachments` | `Future<List<RepairAttachment>> fetchDraftAttachments(String instanceId, String fieldName)` | 获取草稿工单的已有附件 |
| 附件 | `fetchAuthenticatedImageBytes` | `Future<Uint8List?> fetchAuthenticatedImageBytes(String url)` | 下载工单内需要报修平台鉴权的图片字节 |
| 提交与流转 | `submit` | `Future<String> submit(RepairFormSession session, Map<String, dynamic> values, {bool isDraft = false})` | 提交工单或保存为草稿 |
| 提交与流转 | `executeAction` | `Future<bool> executeAction(RepairOrder order, RepairAction action, {Map<String, dynamic>? extraValues})` | 执行工单流转动作（如评价、确认等） |
| 提交与流转 | `cancelOrder` | `Future<bool> cancelOrder(RepairOrder order, {RepairAction? action})` | 撤销工单 |

### 2.2 完整调用样例

```dart
// 1. 查询进行中工单与详情
final orders = await api.repair.fetchOrders(ongoing: true, pageIndex: 1, pageSize: 10);
if (orders.isNotEmpty) {
  final detail = await api.repair.fetchOrderDetail(orders.first);
  if (detail.attachments.isNotEmpty) {
    final img = await api.repair.fetchAuthenticatedImageBytes(detail.attachments.first.url);
    print('附件图片大小: ${img?.length ?? 0} bytes');
  }
  if (detail.actions.isNotEmpty) {
    await api.repair.executeAction(detail, detail.actions.first);
  }
}

// 2. 发起新报修
final catalog = RepairCatalogs.catalogs.first; // 后勤报修
final session = await api.repair.loadForm(catalog);

final buildings = await api.repair.references('Building', query: '金岸');
final priorities = await api.repair.lookup('Priority');

final uploadField = session.fields.firstWhere((f) => f.isUpload);
final attachment = await api.repair.uploadAttachment(
  session,
  uploadField,
  bytes: [0xFF, 0xD8, 0xFF],
  fileName: 'fault.jpg',
);

final newOrderId = await api.repair.submit(
  session,
  {
    'title': '宿舍空调漏水',
    'description': '制冷时室内机持续滴水',
    uploadField.name: [attachment.id],
  },
  isDraft: false,
);
print('报修已提交: $newOrderId');
```

---

## 3. 学工请假：`LeaveGateway` (`api.leave`)

数据源为学工系统 `xgxt.hunau.edu.cn`，内部自动处理 CAS 换票与会话恢复。

### 3.1 方法总览

| 方法 | 签名 | 说明 |
| --- | --- | --- |
| `fetchTypes` | `Future<List<LeaveDictItem>> fetchTypes()` | 获取请假类型字典（`id`、`name`） |
| `fetchRegions` | `Future<List<RegionNode>> fetchRegions()` | 获取省市区三级联动树（含 `children`） |
| `calculate` | `Future<LeaveDuration> calculate(String start, String end)` | 根据起止时间（`yyyy-MM-dd HH:mm`）计算请假天数与小时数 |
| `fetchList` | `Future<List<LeaveRecord>> fetchList()` | 获取个人请假申请列表 |
| `fetchRecord` | `Future<LeaveDetail> fetchRecord(String id)` | 获取单条请假记录详情（`raw`） |
| `submit` | `Future<void> submit({required Map<String, String> fields, List<int>? attachmentBytes, String? attachmentFilename})` | 提交请假申请及可选证明材料 |
| `delete` | `Future<void> delete(String id)` | 撤销/删除待审批请假记录 |

### 3.2 调用样例

```dart
final types = await api.leave.fetchTypes();
final regions = await api.leave.fetchRegions();
final duration = await api.leave.calculate('2026-10-15 08:00', '2026-10-16 18:00');
print('计算时长: ${duration.days}天 ${duration.hours}小时');

await api.leave.submit(
  fields: {
    'qjlx': types.first.id,
    'kssj': '2026-10-15 08:00',
    'jssj': '2026-10-16 18:00',
    'qjyy': '参加校外学科竞赛',
    'mdd': regions.first.id,
  },
  attachmentBytes: [0x25, 0x50, 0x44, 0x46],
  attachmentFilename: 'proof.pdf',
);

final records = await api.leave.fetchList();
if (records.isNotEmpty) {
  final detail = await api.leave.fetchRecord(records.first.id);
  print('详情字段: ${detail.raw.keys}');
  await api.leave.delete(records.first.id);
}
```

---

## 4. 学工问卷：`QuestionnaireGateway` (`api.questionnaire`)

数据源为学工系统 `xgxt.hunau.edu.cn`。

### 4.1 方法总览

| 方法 | 签名 | 说明 |
| --- | --- | --- |
| `fetchList` | `Future<List<QuestionnaireItem>> fetchList()` | 获取问卷任务列表（含 `dm`、`title`、`startTime`、`endTime`、`doneInd`） |
| `fetchDetail` | `Future<QuestionnaireDetail> fetchDetail(QuestionnaireItem item)` | 获取问卷题目与选项详情（`questions`、`canSubmit`） |
| `submit` | `Future<void> submit({required QuestionnaireDetail detail, required Map<String, dynamic> answers})` | 提交问卷作答（`answers` 键为题目 `dm`，值为选项 `dm` 或文本） |

### 4.2 调用样例

```dart
final list = await api.questionnaire.fetchList();
for (final item in list) {
  final detail = await api.questionnaire.fetchDetail(item);
  if (!detail.canSubmit) continue;

  final answers = <String, dynamic>{};
  for (final q in detail.questions) {
    if (q.options.isNotEmpty) {
      answers[q.dm] = q.options.first.dm;
    }
  }
  await api.questionnaire.submit(detail: detail, answers: answers);
}
```
