import 'package:chilleast_core/chilleast_core.dart';
import 'package:test/test.dart';

/// 可编排的假云盘：按预设的目录内容 / 下载内容响应。
class _FakeCloudisk implements CloudiskGateway {
  _FakeCloudisk({
    List<Map<String, dynamic>>? entries,
    Map<String, String>? files,
  })  : entries = entries ?? <Map<String, dynamic>>[],
        files = files ?? <String, String>{};

  /// 目录条目（`listRes` 返回的 `entries`）。
  List<Map<String, dynamic>> entries;

  /// resid -> 文件内容。
  Map<String, String> files;

  /// uploadJson 之后是否把新文件加进 [entries]。
  ///
  /// 设为 `false` 可模拟「上传成功但列表里看不到」（索引延迟），
  /// 这是清理逻辑最危险的场景。
  bool exposeUploadedFile = true;

  /// 下一次 upload 的回执 resid（默认自动生成）。
  String? nextUploadedResid;

  /// 调用记录，便于断言顺序。
  final List<String> calls = <String>[];
  final List<String> uploadedNames = <String>[];
  final List<String> deletedNames = <String>[];

  @override
  void invalidateSession() {}

  @override
  Future<CloudiskSession> ensureSession({bool forceRefresh = false}) async {
    return const CloudiskSession(
      puid: 'p1',
      rootDirId: 'root',
      enc: 'enc',
      token: 'tok',
    );
  }

  @override
  Future<CloudiskListResult> listRes({
    required String parentId,
    int page = 1,
    int size = 60,
  }) async {
    calls.add('list:$page');
    // 单页返回全部，模拟 totalCount == entries.length
    return CloudiskListResult(
      totalCount: entries.length,
      entries: entries,
    );
  }

  @override
  Future<Map<String, dynamic>> uploadJson({
    required String folderId,
    required String filename,
    required List<int> bytes,
  }) async {
    calls.add('upload:$filename');
    uploadedNames.add(filename);
    final resid = nextUploadedResid ?? 'resid-$filename';
    files[resid] = String.fromCharCodes(bytes);
    if (exposeUploadedFile) {
      entries = <Map<String, dynamic>>[
        ...entries,
        <String, dynamic>{
          'name': filename,
          'id': resid,
          'encryptedId': 'enc-$resid',
          'puid': 'p1',
        },
      ];
    }
    return <String, dynamic>{
      'resid': resid,
      'encryptedId': 'enc-$resid',
      'size': '${bytes.length}',
    };
  }

  @override
  Future<void> deleteRes({
    required String resid,
    required String encryptedId,
    required String puid,
  }) async {
    final target = entries.where((e) => e['id'] == resid).firstOrNull;
    calls.add('delete:${target?['name']}');
    if (target != null) deletedNames.add('${target['name']}');
    entries = entries.where((e) => e['id'] != resid).toList();
  }

  @override
  Future<List<int>> downloadBytes({
    required String resid,
    required String encryptedId,
    required String puid,
    required String folderId,
  }) async {
    calls.add('download:$resid');
    final content = files[resid];
    if (content == null) {
      throw CampusException('no such file: $resid');
    }
    return content.codeUnits;
  }
}

Map<String, dynamic> _entry(
  String name, {
  String? id,
  String? encryptedId,
}) {
  return <String, dynamic>{
    'name': name,
    'id': id ?? 'id-$name',
    'encryptedId': encryptedId ?? 'enc-$name',
    'puid': 'p1',
  };
}

String _docJson({
  String format = 'chilleast-modern',
  Map<String, dynamic>? settings,
  Map<String, dynamic>? localData,
}) {
  return '{"format":"$format","version":1,"exportedAt":"2026-10-14T00:00:00.000Z",'
      '"settings":${_mapJson(settings ?? <String, dynamic>{})},'
      '"localData":${_mapJson(localData ?? <String, dynamic>{})}}';
}

String _mapJson(Map<String, dynamic> map) {
  final parts = map.entries.map((e) {
    final value = e.value;
    if (value is String) return '"${e.key}":"$value"';
    if (value is num) return '"${e.key}":$value';
    if (value is List) {
      final items = value.map((v) => v is String ? '"$v"' : '$v').join(',');
      return '"${e.key}":[$items]';
    }
    return '"${e.key}":"$value"';
  });
  return '{${parts.join(',')}}';
}

void main() {
  group('CloudiskBackupGatewayImpl.readLatestBackup', () {
    test('modern-only -> downloads just the modern file', () async {
      final name = 'chilleast-modern-20261014-120000.json';
      final fake = _FakeCloudisk(
        entries: <Map<String, dynamic>>[_entry(name)],
        files: <String, String>{
          'id-$name': _docJson(localData: <String, dynamic>{'courses': 'c1'}),
        },
      );
      final gateway = CloudiskBackupGatewayImpl(cloudisk: fake);

      final loaded = await gateway.readLatestBackup();

      expect(loaded.branch, CloudiskBackupBranch.modern);
      expect(loaded.track, CloudiskBackupTrack.modern);
      expect(loaded.entry.name, name);
      expect(loaded.slot, 'b');
      expect(loaded.sources, <String>[name]);
      expect(loaded.backup['format'], 'chilleast-modern');
      expect(loaded.retained.keepCount, 3);
      expect(loaded.retained.modern, 1);
      expect(loaded.retained.legacy, 0);
      expect(loaded.modernStamp, '20261014-120000');
      expect(loaded.legacyStamp, isNull);
    });

    test('legacy-only -> legacy-only branch with slot from filename', () async {
      final name = 'chilleast-backup-a-20261014-120000.json';
      final fake = _FakeCloudisk(
        entries: <Map<String, dynamic>>[_entry(name)],
        files: <String, String>{
          'id-$name': _docJson(format: 'chilleast-backup'),
        },
      );
      final gateway = CloudiskBackupGatewayImpl(cloudisk: fake);

      final loaded = await gateway.readLatestBackup();

      expect(loaded.branch, CloudiskBackupBranch.legacyOnly);
      expect(loaded.track, CloudiskBackupTrack.legacy);
      expect(loaded.slot, 'a');
      expect(loaded.sources, <String>[name]);
    });

    test('legacy newer -> merged, downloads both and merges', () async {
      final modernName = 'chilleast-modern-20261014-120000.json';
      final legacyName = 'chilleast-backup-a-20261014-130000.json';
      final fake = _FakeCloudisk(
        entries: <Map<String, dynamic>>[
          _entry(modernName),
          _entry(legacyName),
        ],
        files: <String, String>{
          'id-$modernName': _docJson(
            settings: <String, dynamic>{'languageCode': 'zh_CN'},
            localData: <String, dynamic>{'timetableRules': <dynamic>['m']},
          ),
          'id-$legacyName': _docJson(
            format: 'chilleast-backup',
            settings: <String, dynamic>{'languageCode': 'en_US'},
            localData: <String, dynamic>{'timetableRules': <dynamic>['l']},
          ),
        },
      );
      final gateway = CloudiskBackupGatewayImpl(cloudisk: fake);

      final loaded = await gateway.readLatestBackup();

      expect(loaded.branch, CloudiskBackupBranch.merged);
      // 合并分支以现代轨为主体：track/stamp/entry 都对准现代轨
      expect(loaded.track, CloudiskBackupTrack.modern);
      expect(loaded.stamp, '20261014-120000');
      expect(loaded.entry.name, modernName);
      expect(loaded.sources, <String>[modernName, legacyName]);
      // 合并结果：兼容轨的基础设置覆盖现代轨
      final settings = loaded.backup['settings'] as Map<String, dynamic>;
      expect(settings['languageCode'], 'en_US');
      final localData = loaded.backup['localData'] as Map<String, dynamic>;
      expect(localData['timetableRules'], <dynamic>['l']);
      // 两轨各自的最新 stamp 都能看到
      expect(loaded.modernStamp, '20261014-120000');
      expect(loaded.legacyStamp, '20261014-130000');
    });

    test('throws CloudiskBackupNotFoundException with listed names', () async {
      final fake = _FakeCloudisk(
        entries: <Map<String, dynamic>>[
          _entry('README.md'),
          _entry('notes.txt'),
        ],
      );
      final gateway = CloudiskBackupGatewayImpl(cloudisk: fake);

      await expectLater(
        gateway.readLatestBackup,
        throwsA(
          isA<CloudiskBackupNotFoundException>()
              .having((e) => e.listedNames, 'listedNames',
                  <String>['README.md', 'notes.txt'])
              .having((e) => e.message, 'message', contains('README.md')),
        ),
      );
    });

    test('rejects a backup file whose format is unsupported', () async {
      final name = 'chilleast-modern-20261014-120000.json';
      final fake = _FakeCloudisk(
        entries: <Map<String, dynamic>>[_entry(name)],
        files: <String, String>{
          'id-$name': '{"format":"something-else","version":1}',
        },
      );
      final gateway = CloudiskBackupGatewayImpl(cloudisk: fake);

      await expectLater(
        gateway.readLatestBackup,
        throwsA(
          isA<CampusException>().having(
            (e) => e.message,
            'message',
            contains('不是支持的备份格式'),
          ),
        ),
      );
    });

    test('rejects a file that is not valid JSON', () async {
      final name = 'chilleast-modern-20261014-120000.json';
      final fake = _FakeCloudisk(
        entries: <Map<String, dynamic>>[_entry(name)],
        files: <String, String>{'id-$name': '<html>oops</html>'},
      );
      final gateway = CloudiskBackupGatewayImpl(cloudisk: fake);

      await expectLater(
        gateway.readLatestBackup,
        throwsA(
          isA<CampusException>().having(
            (e) => e.message,
            'message',
            contains('不是合法 JSON'),
          ),
        ),
      );
    });
  });

  group('CloudiskBackupGatewayImpl.writeBackup', () {
    test('legacy write always uses slot b even when slot a exists', () async {
      final fake = _FakeCloudisk(
        entries: <Map<String, dynamic>>[
          _entry('chilleast-backup-a-20261014-120000.json'),
        ],
      );
      final gateway = CloudiskBackupGatewayImpl(cloudisk: fake);

      final written = await gateway.writeBackup(<String, dynamic>{
        'format': 'chilleast-backup',
        'settings': <String, dynamic>{'languageCode': 'zh_CN'},
      });

      expect(written.track, CloudiskBackupTrack.legacy);
      expect(written.filename, startsWith('chilleast-backup-b-'));
      expect(written.filename, endsWith('.json'));
      expect(written.bytes, greaterThan(0));
    });

    test('preserves caller-declared modern format', () async {
      final fake = _FakeCloudisk();
      final gateway = CloudiskBackupGatewayImpl(cloudisk: fake);

      final written = await gateway.writeBackup(<String, dynamic>{
        'format': 'chilleast-modern',
        'settings': <String, dynamic>{'languageCode': 'zh_CN'},
      });

      expect(written.track, CloudiskBackupTrack.modern);
      expect(written.filename, startsWith('chilleast-modern-'));

      // 落盘内容里 format/version/exportedAt 被规范化
      final stored = fake.files[written.resid]!;
      expect(stored, contains('"format":"chilleast-modern"'));
      expect(stored, contains('"version":1'));
      expect(stored, contains('"languageCode":"zh_CN"'));
    });

    test('back-to-back writes never collide on the same filename', () async {
      // 实测发现：stamp 只精确到秒，同一秒内读改写两次会生成同名文件，
      // 服务端覆盖后「保留 3 份」只能看到 1 份，用户失去回滚点。
      final fake = _FakeCloudisk();
      final gateway = CloudiskBackupGatewayImpl(cloudisk: fake);

      final first = await gateway.writeBackup(<String, dynamic>{
        'format': 'chilleast-backup',
      });
      final second = await gateway.writeBackup(<String, dynamic>{
        'format': 'chilleast-backup',
      });

      expect(first.filename, isNot(second.filename));
      expect(fake.uploadedNames, <String>[first.filename, second.filename]);
      // 两份都应该还留在云端
      expect(fake.entries, hasLength(2));
      // 后写的在字典序上更大 → 手机端「取最新」会选中它
      expect(
        second.filename.compareTo(first.filename),
        greaterThan(0),
      );
    });

    test('prunes only strictly older files of the same track', () async {
      final fake = _FakeCloudisk(
        entries: <Map<String, dynamic>>[
          _entry('chilleast-backup-b-20200101-000000.json'),
          _entry('chilleast-backup-b-20200102-000000.json'),
          _entry('chilleast-backup-b-20200103-000000.json'),
          // 另一条轨：绝不能被碰
          _entry('chilleast-modern-20200101-000000.json'),
        ],
      );
      final gateway = CloudiskBackupGatewayImpl(cloudisk: fake);

      final written = await gateway.writeBackup(<String, dynamic>{
        'format': 'chilleast-backup',
      });

      // 新文件是今天写的（最新），保留 3 份 → 最旧的 20200101 被删
      expect(written.pruned, <String>[
        'chilleast-backup-b-20200101-000000.json',
      ]);
      expect(fake.deletedNames, isNot(contains(
        'chilleast-modern-20200101-000000.json',
      )));
    });

    test('skips pruning when uploaded file is not visible in listing',
        () async {
      // 这是清理逻辑最危险的场景：上传成功但列表里看不到刚传的文件。
      // 此时若照常清理，可能把仅存的备份全删光。
      final fake = _FakeCloudisk(
        entries: <Map<String, dynamic>>[
          _entry('chilleast-backup-b-20200101-000000.json'),
          _entry('chilleast-backup-b-20200102-000000.json'),
          _entry('chilleast-backup-b-20200103-000000.json'),
          _entry('chilleast-backup-b-20200104-000000.json'),
        ],
      )..exposeUploadedFile = false;
      final gateway = CloudiskBackupGatewayImpl(cloudisk: fake);

      final written = await gateway.writeBackup(<String, dynamic>{
        'format': 'chilleast-backup',
      });

      expect(written.pruned, isEmpty);
      expect(written.pruneSkippedReason, 'new_file_not_visible');
      expect(fake.deletedNames, isEmpty, reason: '看不到新文件就一份都不能删');
    });

    test('handles upload receipt without resid', () async {
      final fake = _FakeCloudisk()..nextUploadedResid = '';
      final gateway = CloudiskBackupGatewayImpl(cloudisk: fake);

      await expectLater(
        gateway.writeBackup(<String, dynamic>{'format': 'chilleast-backup'}),
        throwsA(
          isA<CampusException>().having(
            (e) => e.message,
            'message',
            contains('缺少 resid'),
          ),
        ),
      );
    });
  });

  group('TimetableRulesGatewayImpl', () {
    TimetableRule rule(String id, {String type = 'reschedule'}) {
      return TimetableRule(
        id: id,
        type: type,
        description: 'rule $id',
        createdAt: '2026-10-14T00:00:00.000Z',
        data: <String, dynamic>{'courseName': '高等数学'},
      );
    }

    test('no cloud backup -> empty rules and empty-document fallback',
        () async {
      final fake = _FakeCloudisk(entries: <Map<String, dynamic>>[]);
      final backup = CloudiskBackupGatewayImpl(cloudisk: fake);
      final gateway = TimetableRulesGatewayImpl(backup: backup);

      expect(await gateway.fetchRules(), isEmpty);

      final result = await gateway.saveRules(<TimetableRule>[rule('r1')]);
      expect(result.usedFallbackDocument, isTrue);
      expect(result.rulesCount, 1);
      // 兜底文档是兼容轨 → 文件名 chilleast-backup-b-*
      expect(result.fileName, startsWith('chilleast-backup-b-'));

      // 写进去的文档必须是一条合法的兼容轨文档
      final stored = fake.files['resid-${result.fileName}']!;
      expect(stored, contains('"format":"chilleast-backup"'));
      expect(stored, contains('"timetableRules"'));
    });

    test('existing backup: replaces rules but keeps settings and siblings',
        () async {
      final name = 'chilleast-modern-20261014-120000.json';
      final fake = _FakeCloudisk(
        entries: <Map<String, dynamic>>[_entry(name)],
        files: <String, String>{
          'id-$name': _docJson(
            settings: <String, dynamic>{'languageCode': 'zh_CN'},
            localData: <String, dynamic>{
              'courses': <dynamic>['c1', 'c2'],
              'timetableRules': <dynamic>[],
            },
          ),
        },
      );
      final backup = CloudiskBackupGatewayImpl(cloudisk: fake);
      final gateway = TimetableRulesGatewayImpl(backup: backup);

      final result = await gateway.saveRules(<TimetableRule>[
        rule('r1'),
        rule('r2', type: 'suspension'),
      ]);

      expect(result.usedFallbackDocument, isFalse);
      // 沿用原文件的轨道（现代轨）
      expect(result.fileName, startsWith('chilleast-modern-'));

      final stored = fake.files['resid-${result.fileName}']!;
      // settings 与其它 localData 字段必须原样保留
      expect(stored, contains('"languageCode":"zh_CN"'));
      expect(stored, contains('"courses":["c1","c2"]'));
      expect(stored, contains('"id":"r1"'));
      expect(stored, contains('"id":"r2"'));
      expect(stored, contains('"suspension"'));
    });

    test('fetchRules decodes stored rules and drops malformed entries',
        () async {
      final name = 'chilleast-modern-20261014-120000.json';
      final fake = _FakeCloudisk(
        entries: <Map<String, dynamic>>[_entry(name)],
        files: <String, String>{
          'id-$name': '{"format":"chilleast-modern","version":1,'
              '"localData":{"timetableRules":['
              '{"id":"ok","type":"reschedule","description":"d",'
              '"createdAt":"2026-10-14T00:00:00.000Z","data":{}},'
              '{"id":"bad","type":"unknown-type","description":"d",'
              '"createdAt":"2026-10-14T00:00:00.000Z","data":{}}'
              ']}}',
        },
      );
      final backup = CloudiskBackupGatewayImpl(cloudisk: fake);
      final gateway = TimetableRulesGatewayImpl(backup: backup);

      final rules = await gateway.fetchRules();
      expect(rules, hasLength(1));
      expect(rules.single.id, 'ok');
      expect(rules.single.type, 'reschedule');
    });
  });

  group('TimetableRule', () {
    test('rejects invalid shapes', () {
      expect(
        () => TimetableRule.fromJson(<String, dynamic>{}),
        throwsA(isA<FormatException>()),
      );
      expect(
        () => TimetableRule.fromJson(<String, dynamic>{
          'id': 'a',
          'type': 'reschedule',
          'description': 'd',
          'createdAt': 't',
          // data 缺失
        }),
        throwsA(isA<FormatException>()),
      );
      expect(
        () => TimetableRule.fromJson(<String, dynamic>{
          'id': '  ',
          'type': 'reschedule',
          'description': 'd',
          'createdAt': 't',
          'data': <String, dynamic>{},
        }),
        throwsA(isA<FormatException>()),
      );
    });

    test('round-trips through toJson', () {
      final json = <String, dynamic>{
        'id': 'r1',
        'type': 'customCourse',
        'description': '自定义',
        'createdAt': '2026-10-14T00:00:00.000Z',
        'data': <String, dynamic>{'name': '高数'},
        'enabled': false,
      };
      final rule = TimetableRule.fromJson(json);
      expect(rule.toJson(), json);
    });

    test('defaults enabled to true when absent', () {
      final rule = TimetableRule.fromJson(<String, dynamic>{
        'id': 'r1',
        'type': 'suspension',
        'description': 'd',
        'createdAt': 't',
        'data': <String, dynamic>{},
      });
      expect(rule.enabled, isTrue);
      expect(rule.toJson()['enabled'], isTrue);
    });
  });

  group('CloudiskBackupGatewayImpl.peekLatestBackup & shared timestamp', () {
    test('peekLatestBackup returns arbitration without downloading any file',
        () async {
      final modern = 'chilleast-modern-20261014-120000.json';
      final fake = _FakeCloudisk(
        entries: <Map<String, dynamic>>[_entry(modern)],
      );
      final gateway = CloudiskBackupGatewayImpl(cloudisk: fake);

      final arb = await gateway.peekLatestBackup();
      expect(arb, isNotNull);
      expect(arb!.branch, CloudiskBackupBranch.modern);
      expect(arb.latestStamp, '20261014-120000');
      expect(fake.calls.where((c) => c.startsWith('download')), isEmpty);
    });

    test('writeBackup uses caller-provided timestamp so dual tracks align',
        () async {
      final fake = _FakeCloudisk();
      final gateway = CloudiskBackupGatewayImpl(cloudisk: fake);
      final ts = DateTime.utc(2026, 12, 7, 4, 0, 5); // 北京时间 12:00:05

      final modernRes = await gateway.writeBackup(
        <String, dynamic>{'format': CloudiskBackupFormat.modern},
        timestamp: ts,
      );
      final legacyRes = await gateway.writeBackup(
        <String, dynamic>{'format': CloudiskBackupFormat.legacy},
        timestamp: ts,
      );

      expect(modernRes.filename, 'chilleast-modern-20261207-120005.json');
      expect(legacyRes.filename, 'chilleast-backup-b-20261207-120005.json');
    });
  });
}
