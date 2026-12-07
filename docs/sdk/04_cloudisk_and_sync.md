# 04. 云盘与数据同步（Cloudisk & Sync）

本章涵盖超星云盘基础网关（`CloudiskGateway`）、双轨云备份仲裁网关（`CloudiskBackupGateway`）以及课表调整规则网关（`TimetableRulesGateway`）。

---

## 1. 超星云盘：`CloudiskGateway` (`api.cloudisk`)

### 1.1 方法总览

| 方法 | 签名 | 说明 |
| --- | --- | --- |
| `invalidateSession` | `void invalidateSession()` | 清空内存中的云盘会话参数 |
| `ensureSession` | `Future<CloudiskSession> ensureSession({bool forceRefresh = false})` | 确保获取有效的云盘会话（`puid`、`rootDirId`、`enc`、`token`） |
| `listRes` | `Future<CloudiskListResult> listRes({required String parentId, int page = 1, int size = 60})` | 列出指定文件夹下的条目（根目录传 `'-1'`） |
| `uploadJson` | `Future<Map<String, dynamic>> uploadJson({required String folderId, required String filename, required List<int> bytes})` | 上传 JSON/字节文件并返回服务端回执 |
| `downloadBytes` | `Future<List<int>> downloadBytes({required String resid, required String encryptedId, required String puid, required String folderId})` | 下载指定资源字节内容 |
| `deleteRes` | `Future<void> deleteRes({required String resid, required String encryptedId, required String puid})` | 删除云盘资源 |

### 1.2 调用样例

```dart
import 'dart:convert';

final session = await api.cloudisk.ensureSession();

// 列出根目录
final list = await api.cloudisk.listRes(parentId: '-1', page: 1, size: 60);
for (final entry in list.entries) {
  print('${entry['name']} (resid=${entry['resid']})');
}

// 上传文件
final bytes = utf8.encode(jsonEncode({'updatedAt': DateTime.now().toIso8601String()}));
final receipt = await api.cloudisk.uploadJson(
  folderId: '-1',
  filename: 'sample.json',
  bytes: bytes,
);
print('上传回执: $receipt');

// 下载并删除第一个文件
if (list.entries.isNotEmpty) {
  final target = list.entries.first;
  final resid = target['resid'].toString();
  final encryptedId = target['encryptedId'].toString();

  final content = await api.cloudisk.downloadBytes(
    resid: resid,
    encryptedId: encryptedId,
    puid: session.puid,
    folderId: '-1',
  );
  print('下载字节数: ${content.length}');

  await api.cloudisk.deleteRes(
    resid: resid,
    encryptedId: encryptedId,
    puid: session.puid,
  );
}
```

---

## 2. 双轨云备份：`CloudiskBackupGateway` (`api.cloudiskBackup`)

实现了与移动端及网页端完全对齐的 **双轨命名**（旧轨 `chilleast-backup-*.json` / 新轨 `chilleast-modern-*.json`）与 **SYNC-ALIGN 4.2 三分支仲裁**（`modern` / `legacyOnly` / `merged`）。

> **写回重要约定**：写回云盘时必须完整保留 `settings` 与其他 `localData` 字段，仅修改调用方负责的字段，避免覆盖用户手机端配置。

### 2.1 `peekLatestBackup`

仅查看云盘根目录最新备份的仲裁元数据（不下载文件内容），用于轻量级更新检查与乐观冲突检测；云端无备份时返回 `null`。

```dart
Future<CloudiskBackupArbitration?> peekLatestBackup()
```

### 2.2 `readLatestBackup`

拉取云端最新备份并按三分支仲裁返回结果（`merged` 分支下会自动下载两轨并合并）。

```dart
Future<LoadedCloudiskBackup> readLatestBackup()
```

- **返回值 `LoadedCloudiskBackup`**：
  - `backup` (`Map<String, dynamic>`)：完整备份文档
  - `entry` (`CloudiskEntry`)：主选云盘条目
  - `track` (`CloudiskBackupTrack`)：所属轨道
  - `branch` (`CloudiskBackupBranch`)：命中的仲裁分支
  - `stamp` / `slot` / `sources` / `retained`
- **异常**：云端没有任何备份时抛出 `CloudiskBackupNotFoundException`（携带 `listedNames`）。

### 2.3 `writeBackup`

将 `backup` 写回云盘根目录，确认新文件出现在列表后自动收敛清理同轨更旧的备份。

```dart
Future<WrittenCloudiskBackup> writeBackup(
  Map<String, dynamic> backup, {
  String? previousSlot,
  DateTime? timestamp,
})
```

- **返回值 `WrittenCloudiskBackup`**：包含 `filename`、`resid`、`encryptedId`、`track`、`pruned`（已清理旧文件列表）、`pruneSkippedReason`、`bytes`。

### 2.4 调用样例

```dart
final meta = await api.cloudiskBackup.peekLatestBackup();
print('最新仲裁分支: ${meta?.branch}');

try {
  final loaded = await api.cloudiskBackup.readLatestBackup();
  final doc = Map<String, dynamic>.from(loaded.backup);

  final localData = Map<String, dynamic>.from(doc['localData'] as Map? ?? {});
  localData['lastSyncNote'] = 'from_sdk';
  doc['localData'] = localData;

  final written = await api.cloudiskBackup.writeBackup(doc);
  print('写回成功: ${written.filename} (${written.bytes} bytes), 清理旧备份: ${written.pruned}');
} on CloudiskBackupNotFoundException catch (e) {
  print('云端尚无备份，根目录文件: ${e.listedNames}');
}
```

---

## 3. 课表调整规则：`TimetableRulesGateway` (`api.timetableRules`)

完全基于 `CloudiskBackupGateway` 组合实现，读写云盘备份文档中的 `localData.timetableRules`，不持有任何设备本地存储。

### 3.1 `fetchRules`

```dart
Future<List<TimetableRule>> fetchRules()
```

- **行为**：读取当前云端规则列表；若云端无备份则返回空列表 `[]`（自动兜底 `CloudiskBackupNotFoundException`）。

### 3.2 `saveRules`

```dart
Future<TimetableRulesSaveResult> saveRules(List<TimetableRule> rules)
```

- **行为**：读取最新云盘备份 -> 仅替换 `localData.timetableRules` -> 写回云盘；若云端无备份则使用空文档兜底创建。
- **返回值 `TimetableRulesSaveResult`**：包含 `rulesCount`、`fileName`、`usedFallbackDocument`、`pruned`。

### 3.3 调用样例

```dart
final rules = await api.timetableRules.fetchRules();

final updated = [
  ...rules,
  TimetableRule(
    id: 'rule-${DateTime.now().millisecondsSinceEpoch}',
    type: 'suspension', // 支持: 'reschedule' | 'suspension' | 'customCourse'
    description: '国庆放假停课',
    createdAt: DateTime.now().toIso8601String(),
    data: {'courseName': '高等数学', 'week': 5},
    enabled: true,
  ),
];

final result = await api.timetableRules.saveRules(updated);
print('已保存 ${result.rulesCount} 条规则到 ${result.fileName} (兜底新建: ${result.usedFallbackDocument})');
```
