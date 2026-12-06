import '../models/cloudisk_backup_models.dart';

/// 备份文件命名、挑选与三分支仲裁的**纯函数**集合（零 I/O）。
///
/// 逐条移植自 `chilleast-browser/worker/src/school/hunau/cloudisk.ts` 与
/// `backup.ts`。之所以把这些逻辑单独拎出来，是因为它们几乎每一条都踩过坑：
///
/// 1. **按 stamp 比较，不能按整个文件名比较。** 兼容轨文件名是
///    `chilleast-backup-{slot}-{stamp}.json`，整串比较会先比槽位字母，于是
///    `-a-` 永远排在 `-b-` 前面、与时间无关。反例：
///    `-a-20261014-124754` < `-b-20261014-120000`，可前者其实更新。
/// 2. **stamp 必须用北京时间。** 文件名设计成字典序即时间序，而 App 用设备
///    本地时间（国内 UTC+8），Worker 跑在 UTC。若用 UTC 生成 stamp，会比 App
///    早 8 小时，「取最新」就会把 server 写的那份判成更旧，App 清理时还会当成
///    过期文件删掉。
/// 3. **收敛清理只在本轨内做。** 两轨各有各的 3 份配额，跨轨删除会让另一条
///    轨道的备份凭空消失，两轨仲裁就永远走不到合并分支。
class CloudiskBackupRules {
  CloudiskBackupRules._();

  static final RegExp _legacyName = RegExp(
    r'^chilleast-backup-([ab])-(\d{8}-\d{6})\.json$',
  );
  static final RegExp _modernName = RegExp(
    r'^chilleast-modern-(\d{8}-\d{6})\.json$',
  );

  /// 解析备份文件名；不是备份文件名时返回 `null`。
  ///
  /// 现代轨没有槽位字母，沿用历史上的 `slot: 'b'`。
  static CloudiskBackupFileInfo? parseFileName(String name) {
    final legacy = _legacyName.firstMatch(name);
    if (legacy != null) {
      return CloudiskBackupFileInfo(
        slot: legacy.group(1)!,
        stamp: legacy.group(2)!,
        track: CloudiskBackupTrack.legacy,
      );
    }
    final modern = _modernName.firstMatch(name);
    if (modern != null) {
      return CloudiskBackupFileInfo(
        slot: 'b',
        stamp: modern.group(1)!,
        track: CloudiskBackupTrack.modern,
      );
    }
    return null;
  }

  static String _two(int value) => value.toString().padLeft(2, '0');

  /// 生成北京时间的 `yyyyMMdd-HHmmss` 时间戳（字典序即时间序）。
  ///
  /// 显式换算到 UTC+8，而不是依赖运行环境的本地时区 —— server 可能跑在任何
  /// 时区，显式换算才是确定的。
  static String buildStamp(DateTime time) {
    final beijing = time.toUtc().add(const Duration(hours: 8));
    return '${beijing.year}'
        '${_two(beijing.month)}${_two(beijing.day)}'
        '-${_two(beijing.hour)}${_two(beijing.minute)}${_two(beijing.second)}';
  }

  /// 按轨生成备份文件名。
  ///
  /// 兼容轨**固定 `b` 槽**（不跟 App 做 A/B 轮换）：手机端旧版本「取最新」比的是
  /// 整个文件名，`-a-` 恒排在 `-b-` 前，若写 `-a-` App 会永远选它自己那份旧的。
  /// 固定写 `b` 对 `-a-` 恒胜，对另一个 `-b-` 则退回比 stamp、新的胜 ——
  /// 无论清理是否成功，server 的写入都能被 App 正确选中。
  static String buildFileName(CloudiskBackupTrack track, DateTime time) {
    final stamp = buildStamp(time);
    return track == CloudiskBackupTrack.modern
        ? '${CloudiskBackupFormat.modernFilePrefix}$stamp.json'
        : '${CloudiskBackupFormat.legacyFilePrefix}b-$stamp.json';
  }

  /// 生成**不与 [existingNames] 冲突**的备份文件名。
  ///
  /// 为什么需要这一步：stamp 只精确到秒，而 `saveRules` 这类「读一次改一次
  /// 写一次」的动作在同一秒内连做两次完全可能（冒烟测试里就出现了）。两次写入
  /// 生成同一个文件名时，第二次会上传一个同名文件 —— 服务端可能覆盖第一个，
  /// 于是「保留 3 份」的收敛清理永远只能看到 1 份，用户也就失去了回滚点。
  ///
  /// 处理方式是保持「文件名唯一 + stamp 单调递增」两个不变量：冲突时把时间戳
  /// 依次后移一秒，直到文件名未出现。这样新文件在字典序上恒大于已有的同名
  /// 批次，手机端「取最新」仍能正确选中它。
  static String buildUniqueFileName(
    CloudiskBackupTrack track,
    DateTime time,
    Set<String> existingNames,
  ) {
    var shifted = time;
    var name = buildFileName(track, shifted);
    // 上限只是防御：正常最多后移几次；设 3600 是为避免时区/时钟异常下死循环。
    for (var i = 0; i < 3600 && existingNames.contains(name); i++) {
      shifted = shifted.add(const Duration(seconds: 1));
      name = buildFileName(track, shifted);
    }
    return name;
  }

  /// 目录条目里可用的（有 id 与 encryptedId）该轨备份，按 stamp 降序。
  static List<({CloudiskEntry entry, String stamp})> _usableOfTrack(
    List<CloudiskEntry> entries,
    CloudiskBackupTrack track,
  ) {
    final usable = <({CloudiskEntry entry, String stamp})>[];
    for (final entry in entries) {
      final parsed = parseFileName(entry.name);
      if (parsed == null || parsed.track != track) continue;
      if (entry.id.isEmpty || entry.encryptedId.isEmpty) continue;
      usable.add((entry: entry, stamp: parsed.stamp));
    }
    // stamp 降序（最新在前）；同 stamp 用 id 兜底，保证结果确定。
    usable.sort((a, b) {
      if (a.stamp != b.stamp) return a.stamp.compareTo(b.stamp) < 0 ? 1 : -1;
      return a.entry.id.compareTo(b.entry.id);
    });
    return usable;
  }

  /// 某轨最新的备份条目；没有时返回 `null`。
  static CloudiskEntry? pickLatest(
    List<CloudiskEntry> entries,
    CloudiskBackupTrack track,
  ) {
    final usable = _usableOfTrack(entries, track);
    return usable.isEmpty ? null : usable.first.entry;
  }

  /// 统计目录里每条轨道的备份份数。
  static ({int modern, int legacy}) countByTrack(
    List<CloudiskEntry> entries,
  ) {
    var modern = 0;
    var legacy = 0;
    for (final entry in entries) {
      final parsed = parseFileName(entry.name);
      if (parsed == null) continue;
      if (entry.id.isEmpty || entry.encryptedId.isEmpty) continue;
      if (parsed.track == CloudiskBackupTrack.modern) {
        modern += 1;
      } else {
        legacy += 1;
      }
    }
    return (modern: modern, legacy: legacy);
  }

  /// 某一轨需要清理的旧备份。
  ///
  /// 规则（对齐原版 `pickStaleModernEntries` / `pickStaleEntries`，但更保守）：
  /// - **只在本轨内**挑选，跨轨删除会让另一条轨道的备份凭空消失；
  /// - 含 [keepResid]（刚上传的那份）在内保留最新 [keepCount] 份；
  /// - 只返回**严格更旧**的，与手机端并发写入时不会互删对方刚写的更新备份。
  ///
  /// 若 [keepResid] 的时间戳反常地比云端已有的还旧（时钟回拨 / 补传旧备份），
  /// 保留集合里会出现比它更新的文件 —— 此时宁可多留也不删新的，等下一次正常
  /// 写入时自然收敛到 [keepCount] 份。
  static List<CloudiskEntry> pickStale(
    List<CloudiskEntry> entries, {
    required String keepResid,
    required CloudiskBackupTrack track,
    int keepCount = CloudiskBackupFormat.defaultKeepCount,
  }) {
    final usable = _usableOfTrack(entries, track);
    if (usable.isEmpty) return const <CloudiskEntry>[];

    final kept = <String>{};
    if (keepResid.isNotEmpty &&
        usable.any((item) => item.entry.id == keepResid)) {
      kept.add(keepResid);
    }
    for (final item in usable) {
      if (kept.length >= keepCount) break;
      kept.add(item.entry.id);
    }

    String? oldestKeptStamp;
    for (final item in usable) {
      if (!kept.contains(item.entry.id)) continue;
      if (oldestKeptStamp == null || item.stamp.compareTo(oldestKeptStamp) < 0) {
        oldestKeptStamp = item.stamp;
      }
    }
    if (oldestKeptStamp == null) return const <CloudiskEntry>[];

    return usable
        .where(
          (item) =>
              !kept.contains(item.entry.id) &&
              item.stamp.compareTo(oldestKeptStamp!) < 0,
        )
        .map((item) => item.entry)
        .toList();
  }

  static String _stampOf(CloudiskEntry? entry) {
    if (entry == null) return '';
    return parseFileName(entry.name)?.stamp ?? '';
  }

  /// SYNC-ALIGN 4.2 的仲裁规则（纯函数，不做任何 I/O）：
  ///
  /// ```
  /// 现代轨存在 且 (兼容轨不存在 或 现代stamp >= 兼容stamp)  -> modern      只拉现代轨
  /// 仅兼容轨存在                                            -> legacy-only 拉兼容轨（老用户升级）
  /// 两者都在 且 兼容轨更新                                   -> merged      两者都拉再合并
  /// ```
  ///
  /// 两条都没有时返回 `null`（调用方负责抛「云端没有找到备份」）。
  static CloudiskBackupArbitration? decide(
    CloudiskEntry? modernEntry,
    CloudiskEntry? legacyEntry,
  ) {
    if (modernEntry == null && legacyEntry == null) return null;
    final modernStamp = _stampOf(modernEntry);
    final legacyStamp = _stampOf(legacyEntry);

    final branch = modernEntry != null &&
            (legacyEntry == null || modernStamp.compareTo(legacyStamp) >= 0)
        ? CloudiskBackupBranch.modern
        : legacyEntry != null && modernEntry == null
            ? CloudiskBackupBranch.legacyOnly
            : CloudiskBackupBranch.merged;

    return CloudiskBackupArbitration(
      branch: branch,
      modern: modernEntry,
      legacy: legacyEntry,
      modernStamp: modernStamp,
      legacyStamp: legacyStamp,
    );
  }

  // ---------------------------------------------------------------------------
  // 现代轨 + 兼容轨合并
  // ---------------------------------------------------------------------------

  /// 基础设置项：以兼容轨（老设备刚改过）覆盖。
  static const List<String> baseSettingsKeys = <String>[
    'languageCode',
    'courseReminderMinutes',
    'homeworkReminderHours',
    'libraryReminderMinutes',
    'courseLiveEnabled',
    'flymeLiveEnabled',
    'timetableAutoSyncEnabled',
    'timetableShowEndTime',
    'manualFirstWeekMonday',
    'electricityRoom',
  ];

  /// `settings.appearance` 下以兼容轨覆盖的键。
  static const List<String> appearanceKeys = <String>[
    'homeItems',
    'functionItems',
    'feedItems',
    'widgetItems',
    'functionGroupOrder',
    'hiddenFunctionGroups',
  ];

  /// `localData` 下在兼容轨有值（非 null）时覆盖的键。
  static const List<String> localDataKeys = <String>[
    'timetableIcs',
    'timetableMeta',
    'courses',
    'rawCourses',
    'timetableRules',
    'homeworkList',
    'examList',
  ];

  static Map<String, dynamic> _asRecord(Object? value) {
    if (value is Map<String, dynamic>) return Map<String, dynamic>.from(value);
    if (value is Map) {
      return value.map((k, v) => MapEntry<String, dynamic>('$k', v));
    }
    return <String, dynamic>{};
  }

  /// 现代轨与更新的兼容轨合并（对齐 `cloud_backup_manager.dart` 的
  /// `mergeModernWithLegacy`，语义逐条照抄；SYNC-ALIGN 4.2）：
  ///
  /// 1. 基础设置项以兼容轨覆盖（老设备刚改过这些）；
  /// 2. `settings.appearance` 的列表/分组以兼容轨覆盖；
  /// 3. `localData` 的课表与作业数据在兼容轨有值时覆盖；
  /// 4. `manualExamList` → `examList` 兼容（仅在兼容轨没有 `examList` 时）；
  /// 5. 结果 `format` 强制为 `chilleast-modern`（合并结果仍是现代全量文档）。
  static Map<String, dynamic> merge(
    Map<String, dynamic> modern,
    Map<String, dynamic> legacy,
  ) {
    final merged = Map<String, dynamic>.from(modern)
      ..['format'] = CloudiskBackupFormat.modern;

    final modernSettings = _asRecord(merged['settings']);
    final legacySettings = _asRecord(legacy['settings']);
    final modernLocalData = _asRecord(merged['localData']);
    final legacyLocalData = _asRecord(legacy['localData']);

    // 1. 基础设置项以老版较新的设置覆盖
    for (final key in baseSettingsKeys) {
      if (legacySettings.containsKey(key)) {
        modernSettings[key] = legacySettings[key];
      }
    }

    // 2. 外观设置
    if (legacySettings.containsKey('appearance')) {
      final legacyAppearance = _asRecord(legacySettings['appearance']);
      final modernAppearance = _asRecord(modernSettings['appearance']);
      for (final key in appearanceKeys) {
        if (legacyAppearance.containsKey(key)) {
          modernAppearance[key] = legacyAppearance[key];
        }
      }
      modernSettings['appearance'] = modernAppearance;
    }

    // 3. 课表、作业与考试数据：若老版有更新则覆盖（null/缺失都视为没有）
    for (final key in localDataKeys) {
      if (legacyLocalData.containsKey(key) && legacyLocalData[key] != null) {
        modernLocalData[key] = legacyLocalData[key];
      }
    }

    // 4. manualExamList → examList 兼容
    if (!legacyLocalData.containsKey('examList') &&
        legacyLocalData.containsKey('manualExamList') &&
        legacyLocalData['manualExamList'] != null) {
      modernLocalData['examList'] = legacyLocalData['manualExamList'];
    }

    merged['settings'] = modernSettings;
    merged['localData'] = modernLocalData;
    return merged;
  }

  // ---------------------------------------------------------------------------
  // localData.timetableRules
  // ---------------------------------------------------------------------------

  /// 读出 `localData.timetableRules`（不是数组就返回空）。
  static List<dynamic> readTimetableRules(Map<String, dynamic> backup) {
    final localData = _asRecord(backup['localData']);
    final rules = localData['timetableRules'];
    return rules is List ? List<dynamic>.from(rules) : <dynamic>[];
  }

  /// 写入 `localData.timetableRules`，其余字段（含 others in localData 与
  /// settings）原样保留。
  ///
  /// 这是本模块最重要的一条约束：**写回时必须完整保留 `settings` 与其它
  /// `localData` 字段**，只改我们关心的那一个，否则用户手机上的设置会被
  /// server 覆盖掉。
  static Map<String, dynamic> withTimetableRules(
    Map<String, dynamic> backup,
    List<dynamic> rules,
  ) {
    final localData = _asRecord(backup['localData'])
      ..['timetableRules'] = List<dynamic>.from(rules);
    return Map<String, dynamic>.from(backup)..['localData'] = localData;
  }

  /// 云端没有备份时的兜底文档：调课不能因为「还没同步过」就直接失败。
  static Map<String, dynamic> emptyDocument({DateTime? now}) {
    return <String, dynamic>{
      'format': CloudiskBackupFormat.legacy,
      'version': CloudiskBackupFormat.version,
      'exportedAt': (now ?? DateTime.now()).toUtc().toIso8601String(),
      'settings': <String, dynamic>{},
      'localData': <String, dynamic>{},
    };
  }
}
