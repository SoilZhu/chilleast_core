import 'package:chilleast_core/chilleast_core.dart';
import 'package:test/test.dart';

CloudiskEntry _entry(String name, {String id = '', String encryptedId = ''}) {
  return CloudiskEntry(
    raw: <String, dynamic>{'name': name},
    name: name,
    id: id.isEmpty ? 'id-$name' : id,
    encryptedId: encryptedId.isEmpty ? 'enc-$name' : encryptedId,
    puid: 'p1',
  );
}

void main() {
  group('CloudiskBackupRules.parseFileName', () {
    test('parses legacy track with slot letter', () {
      final info = CloudiskBackupRules.parseFileName(
        'chilleast-backup-b-20261014-120000.json',
      );
      expect(info, isNotNull);
      expect(info!.slot, 'b');
      expect(info.stamp, '20261014-120000');
      expect(info.track, CloudiskBackupTrack.legacy);
    });

    test('parses modern track and reports slot b', () {
      final info = CloudiskBackupRules.parseFileName(
        'chilleast-modern-20261014-124754.json',
      );
      expect(info, isNotNull);
      // 现代轨没有槽位字母，沿用历史上的 slot: 'b'
      expect(info!.slot, 'b');
      expect(info.stamp, '20261014-124754');
      expect(info.track, CloudiskBackupTrack.modern);
    });

    test('rejects non-backup names', () {
      for (final name in <String>[
        'README.md',
        'chilleast-backup-c-20261014-120000.json',
        'chilleast-backup-b-2026101-120000.json',
        'chilleast-modern-20261014-120000.JSON',
        'xchilleast-backup-b-20261014-120000.json',
      ]) {
        expect(
          CloudiskBackupRules.parseFileName(name),
          isNull,
          reason: '$name 不应被识别为备份文件',
        );
      }
    });
  });

  group('CloudiskBackupRules.buildStamp', () {
    test('uses Beijing time, not UTC', () {
      // 2026-10-14T04:47:54Z == 2026-10-14 12:47:54 +08:00
      final stamp = CloudiskBackupRules.buildStamp(
        DateTime.utc(2026, 10, 14, 4, 47, 54),
      );
      expect(stamp, '20261014-124754');
    });

    test('stamp is lexicographically ordered by time', () {
      final earlier = CloudiskBackupRules.buildStamp(
        DateTime.utc(2026, 10, 14, 4, 0, 0),
      );
      final later = CloudiskBackupRules.buildStamp(
        DateTime.utc(2026, 10, 14, 5, 0, 0),
      );
      expect(earlier.compareTo(later), lessThan(0));
    });
  });

  group('CloudiskBackupRules.buildFileName', () {
    final time = DateTime.utc(2026, 10, 14, 4, 47, 54);

    test('legacy track always uses slot b', () {
      // 手机端按整串文件名取最新，-a- 恒排在 -b- 前；server 必须固定写 b，
      // 否则 App 永远选它自己那份旧的。
      expect(
        CloudiskBackupRules.buildFileName(CloudiskBackupTrack.legacy, time),
        'chilleast-backup-b-20261014-124754.json',
      );
    });

    test('modern track omits slot letter', () {
      expect(
        CloudiskBackupRules.buildFileName(CloudiskBackupTrack.modern, time),
        'chilleast-modern-20261014-124754.json',
      );
    });

    test('round-trips through parseFileName', () {
      for (final track in CloudiskBackupTrack.values) {
        final name = CloudiskBackupRules.buildFileName(track, time);
        final parsed = CloudiskBackupRules.parseFileName(name);
        expect(parsed, isNotNull, reason: name);
        expect(parsed!.track, track, reason: name);
        expect(parsed.stamp, '20261014-124754', reason: name);
      }
    });
  });

  group('CloudiskBackupRules.buildUniqueFileName', () {
    final time = DateTime.utc(2026, 10, 14, 4, 47, 54);

    test('returns the plain name when nothing collides', () {
      expect(
        CloudiskBackupRules.buildUniqueFileName(
          CloudiskBackupTrack.legacy,
          time,
          <String>{'chilleast-backup-a-20261014-120000.json'},
        ),
        'chilleast-backup-b-20261014-124754.json',
      );
    });

    test('shifts the stamp forward until the name is unique', () {
      // 同一秒内连写两次的实测场景：第二次会撞名，若直接上传同名文件，
      // 服务端覆盖第一份 → 收敛清理永远只看得到 1 份，用户失去回滚点。
      final existing = <String>{
        'chilleast-backup-b-20261014-124754.json',
        'chilleast-backup-b-20261014-124755.json',
      };
      final name = CloudiskBackupRules.buildUniqueFileName(
        CloudiskBackupTrack.legacy,
        time,
        existing,
      );
      expect(name, 'chilleast-backup-b-20261014-124756.json');
      expect(existing.contains(name), isFalse);
      // 新名字在字典序上恒大于已有一批
      expect(
        name.compareTo('chilleast-backup-b-20261014-124755.json'),
        greaterThan(0),
      );
    });

    test('stays within the same track and keeps slot b', () {
      final name = CloudiskBackupRules.buildUniqueFileName(
        CloudiskBackupTrack.legacy,
        time,
        <String>{'chilleast-backup-b-20261014-124754.json'},
      );
      final parsed = CloudiskBackupRules.parseFileName(name);
      expect(parsed?.track, CloudiskBackupTrack.legacy);
      expect(parsed?.slot, 'b');
    });
  });

  group('CloudiskBackupRules.pickLatest', () {
    test('compares by stamp, not by whole filename', () {
      // 关键回归：整串比较会先比槽位字母，-a- 永远排在 -b- 前。
      // '-a-20261014-124754' < '-b-20261014-120000' 字面上成立，
      // 但前者其实更新 —— 必须选 -a- 那份。
      final entries = <CloudiskEntry>[
        _entry('chilleast-backup-b-20261014-120000.json'),
        _entry('chilleast-backup-a-20261014-124754.json'),
      ];
      final latest =
          CloudiskBackupRules.pickLatest(entries, CloudiskBackupTrack.legacy);
      expect(latest?.name, 'chilleast-backup-a-20261014-124754.json');
    });

    test('ignores entries without id or encryptedId', () {
      final entries = <CloudiskEntry>[
        _entry(
          'chilleast-backup-b-20261014-120000.json',
          id: 'ok-id',
          encryptedId: 'ok-enc',
        ),
        // 更新的文件但 encryptedId 缺失 → 下载不了，不能选它
        const CloudiskEntry(
          raw: <String, dynamic>{'name': 'chilleast-backup-b-20261014-130000.json'},
          name: 'chilleast-backup-b-20261014-130000.json',
          id: 'id2',
          encryptedId: '',
          puid: 'p1',
        ),
      ];
      final latest =
          CloudiskBackupRules.pickLatest(entries, CloudiskBackupTrack.legacy);
      expect(latest?.name, 'chilleast-backup-b-20261014-120000.json');
    });

    test('returns null when track is absent', () {
      final entries = <CloudiskEntry>[
        _entry('chilleast-modern-20261014-120000.json'),
      ];
      expect(
        CloudiskBackupRules.pickLatest(entries, CloudiskBackupTrack.legacy),
        isNull,
      );
    });
  });

  group('CloudiskBackupRules.decide', () {
    test('returns null when both tracks are empty', () {
      expect(CloudiskBackupRules.decide(null, null), isNull);
    });

    test('modern only -> modern branch', () {
      final modern = _entry('chilleast-modern-20261014-120000.json');
      final decision = CloudiskBackupRules.decide(modern, null);
      expect(decision?.branch, CloudiskBackupBranch.modern);
      expect(decision?.modernStamp, '20261014-120000');
      expect(decision?.legacyStamp, '');
    });

    test('legacy only -> legacy-only branch (老用户升级)', () {
      final legacy = _entry('chilleast-backup-b-20261014-120000.json');
      final decision = CloudiskBackupRules.decide(null, legacy);
      expect(decision?.branch, CloudiskBackupBranch.legacyOnly);
    });

    test('modern newer or equal -> modern branch', () {
      final modern = _entry('chilleast-modern-20261014-130000.json');
      final legacy = _entry('chilleast-backup-b-20261014-120000.json');
      expect(
        CloudiskBackupRules.decide(modern, legacy)?.branch,
        CloudiskBackupBranch.modern,
      );

      final same = _entry('chilleast-backup-a-20261014-130000.json');
      expect(
        CloudiskBackupRules.decide(modern, same)?.branch,
        CloudiskBackupBranch.modern,
      );
    });

    test('legacy strictly newer -> merged branch', () {
      final modern = _entry('chilleast-modern-20261014-120000.json');
      final legacy = _entry('chilleast-backup-a-20261014-130000.json');
      final decision = CloudiskBackupRules.decide(modern, legacy);
      expect(decision?.branch, CloudiskBackupBranch.merged);
      expect(decision?.modernStamp, '20261014-120000');
      expect(decision?.legacyStamp, '20261014-130000');
    });
  });

  group('CloudiskBackupRules.pickStale', () {
    test('keeps newest keepCount within its own track only', () {
      final entries = <CloudiskEntry>[
        _entry('chilleast-backup-b-20261014-100000.json'),
        _entry('chilleast-backup-b-20261014-110000.json'),
        _entry('chilleast-backup-b-20261014-120000.json'),
        _entry('chilleast-backup-b-20261014-130000.json'),
        // 另一条轨：绝不能被本次清理碰到
        _entry('chilleast-modern-20261014-090000.json'),
      ];

      final stale = CloudiskBackupRules.pickStale(
        entries,
        keepResid: 'id-chilleast-backup-b-20261014-130000.json',
        track: CloudiskBackupTrack.legacy,
      );
      expect(
        stale.map((e) => e.name),
        <String>['chilleast-backup-b-20261014-100000.json'],
      );
    });

    test('never deletes a newer file when keepResid looks older', () {
      // 时钟回拨 / 补传旧备份：保留集合里出现比 keepResid 更新的文件，
      // 此时宁可多留也不删新的。
      final entries = <CloudiskEntry>[
        _entry('chilleast-backup-b-20261014-100000.json'),
        _entry('chilleast-backup-b-20261014-110000.json'),
        _entry('chilleast-backup-b-20261014-120000.json'),
        _entry('chilleast-backup-b-20261014-130000.json'),
      ];
      final stale = CloudiskBackupRules.pickStale(
        entries,
        // 刚上传的是最旧的那份
        keepResid: 'id-chilleast-backup-b-20261014-100000.json',
        track: CloudiskBackupTrack.legacy,
      );
      // 保留集合 = {100000, 130000, 120000}（最旧保留 stamp = 100000），
      // 剩下的 110000 比 100000 新 → 不删，返回空。
      expect(stale, isEmpty);
    });

    test('returns empty when track has no entries', () {
      final entries = <CloudiskEntry>[
        _entry('chilleast-modern-20261014-100000.json'),
      ];
      expect(
        CloudiskBackupRules.pickStale(
          entries,
          keepResid: 'whatever',
          track: CloudiskBackupTrack.legacy,
        ),
        isEmpty,
      );
    });
  });

  group('CloudiskBackupRules.countByTrack', () {
    test('counts each track separately and skips unusable entries', () {
      final entries = <CloudiskEntry>[
        _entry('chilleast-modern-20261014-100000.json'),
        _entry('chilleast-modern-20261014-110000.json'),
        _entry('chilleast-backup-a-20261014-100000.json'),
        _entry('README.md'),
        const CloudiskEntry(
          raw: <String, dynamic>{'name': 'chilleast-backup-b-20261014-120000.json'},
          name: 'chilleast-backup-b-20261014-120000.json',
          id: 'id-x',
          encryptedId: '',
          puid: 'p1',
        ),
      ];
      final counts = CloudiskBackupRules.countByTrack(entries);
      expect(counts.modern, 2);
      // 兼容轨共有 2 个文件名匹配，但其中一条 encryptedId 为空（不可用）→ 只计 1
      expect(counts.legacy, 1);
    });
  });

  group('CloudiskBackupRules.merge', () {
    test('legacy settings override modern, but modern-only keys survive', () {
      final modern = <String, dynamic>{
        'format': 'chilleast-modern',
        'version': 1,
        'settings': <String, dynamic>{
          'languageCode': 'zh_CN',
          'courseReminderMinutes': 15,
          'themeMode': 'dark',
        },
        'localData': <String, dynamic>{'courses': <dynamic>[]},
      };
      final legacy = <String, dynamic>{
        'format': 'chilleast-backup',
        'settings': <String, dynamic>{'languageCode': 'en_US'},
        'localData': <String, dynamic>{},
      };

      final merged = CloudiskBackupRules.merge(modern, legacy);
      final settings = merged['settings'] as Map<String, dynamic>;
      expect(settings['languageCode'], 'en_US'); // 兼容轨覆盖
      expect(settings['courseReminderMinutes'], 15); // 现代轨保留
      expect(settings['themeMode'], 'dark'); // 兼容轨没有 → 保留
      expect(merged['format'], 'chilleast-modern'); // 结果强制现代轨
    });

    test('appearance merges at key granularity', () {
      final merged = CloudiskBackupRules.merge(
        <String, dynamic>{
          'settings': <String, dynamic>{
            'appearance': <String, dynamic>{
              'homeItems': <dynamic>['a'],
              'themeSeed': 'blue',
            },
          },
        },
        <String, dynamic>{
          'settings': <String, dynamic>{
            'appearance': <String, dynamic>{
              'homeItems': <dynamic>['b'],
            },
          },
        },
      );
      final appearance =
          (merged['settings'] as Map<String, dynamic>)['appearance']
              as Map<String, dynamic>;
      expect(appearance['homeItems'], <dynamic>['b']);
      expect(appearance['themeSeed'], 'blue');
    });

    test('localData keys only override when legacy value is non-null', () {
      final merged = CloudiskBackupRules.merge(
        <String, dynamic>{
          'localData': <String, dynamic>{
            'timetableRules': <dynamic>['modern-rule'],
            'courses': <dynamic>['modern-course'],
            'homeworkList': <dynamic>['modern-hw'],
          },
        },
        <String, dynamic>{
          'localData': <String, dynamic>{
            'timetableRules': <dynamic>['legacy-rule'],
            'courses': null,
            // homeworkList 缺失 → 不覆盖
          },
        },
      );
      final localData = merged['localData'] as Map<String, dynamic>;
      expect(localData['timetableRules'], <dynamic>['legacy-rule']);
      expect(localData['courses'], <dynamic>['modern-course']);
      expect(localData['homeworkList'], <dynamic>['modern-hw']);
    });

    test('manualExamList maps to examList only when examList is absent', () {
      final mapped = CloudiskBackupRules.merge(
        <String, dynamic>{},
        <String, dynamic>{
          'localData': <String, dynamic>{
            'manualExamList': <dynamic>['manual-exam'],
          },
        },
      );
      expect(
        (mapped['localData'] as Map<String, dynamic>)['examList'],
        <dynamic>['manual-exam'],
      );

      final notMapped = CloudiskBackupRules.merge(
        <String, dynamic>{},
        <String, dynamic>{
          'localData': <String, dynamic>{
            'examList': <dynamic>['legacy-exam'],
            'manualExamList': <dynamic>['manual-exam'],
          },
        },
      );
      expect(
        (notMapped['localData'] as Map<String, dynamic>)['examList'],
        <dynamic>['legacy-exam'],
      );
    });

    test('does not mutate inputs', () {
      final modern = <String, dynamic>{
        'settings': <String, dynamic>{'languageCode': 'zh_CN'},
      };
      final legacy = <String, dynamic>{
        'settings': <String, dynamic>{'languageCode': 'en_US'},
      };
      CloudiskBackupRules.merge(modern, legacy);
      expect(
        (modern['settings'] as Map<String, dynamic>)['languageCode'],
        'zh_CN',
      );
    });
  });

  group('CloudiskBackupRules timetableRules 读写', () {
    test('read returns empty list for non-array values', () {
      expect(
        CloudiskBackupRules.readTimetableRules(<String, dynamic>{}),
        isEmpty,
      );
      expect(
        CloudiskBackupRules.readTimetableRules(<String, dynamic>{
          'localData': <String, dynamic>{'timetableRules': 'oops'},
        }),
        isEmpty,
      );
    });

    test('withTimetableRules preserves settings and sibling localData', () {
      final original = <String, dynamic>{
        'format': 'chilleast-modern',
        'version': 1,
        'settings': <String, dynamic>{'languageCode': 'zh_CN'},
        'localData': <String, dynamic>{
          'courses': <dynamic>['c1'],
          'timetableRules': <dynamic>['old'],
        },
      };

      final updated = CloudiskBackupRules.withTimetableRules(
        original,
        <dynamic>['new'],
      );

      expect(
        (updated['settings'] as Map<String, dynamic>)['languageCode'],
        'zh_CN',
      );
      final localData = updated['localData'] as Map<String, dynamic>;
      expect(localData['courses'], <dynamic>['c1']);
      expect(localData['timetableRules'], <dynamic>['new']);
      expect(updated['format'], 'chilleast-modern');

      // 原文档不被就地修改
      expect(
        (original['localData'] as Map<String, dynamic>)['timetableRules'],
        <dynamic>['old'],
      );
    });

    test('emptyDocument is a valid legacy document', () {
      final doc = CloudiskBackupRules.emptyDocument();
      expect(doc['format'], CloudiskBackupFormat.legacy);
      expect(doc['version'], CloudiskBackupFormat.version);
      expect(doc['settings'], isEmpty);
      expect(doc['localData'], isEmpty);
      expect(CloudiskBackupFormat.isSupported(doc['format']), isTrue);
    });
  });

  group('CloudiskBackupFormat', () {
    test('only the two documented formats are supported', () {
      expect(CloudiskBackupFormat.isSupported('chilleast-backup'), isTrue);
      expect(CloudiskBackupFormat.isSupported('chilleast-modern'), isTrue);
      expect(CloudiskBackupFormat.isSupported('chilleast'), isFalse);
      expect(CloudiskBackupFormat.isSupported(null), isFalse);
    });
  });

  group('CloudiskBackupRules.computeContentHash', () {
    test('ignores volatile metadata and map key insertion order', () {
      final a = <String, dynamic>{
        'format': 'chilleast-modern',
        'version': 1,
        'exportedAt': '2026-12-07T00:00:00.000Z',
        'appVersion': '1.1.2+16',
        'settings': <String, dynamic>{
          'b': 2,
          'a': <String, dynamic>{'y': 1, 'x': 2},
        },
        'localData': <String, dynamic>{'courses': <dynamic>[]},
      };
      final b = <String, dynamic>{
        'format': 'chilleast-backup',
        'version': 1,
        'exportedAt': '2026-12-08T08:00:00.000Z',
        'appVersion': '1.1.3+17',
        'localData': <String, dynamic>{'courses': <dynamic>[]},
        'settings': <String, dynamic>{
          'a': <String, dynamic>{'x': 2, 'y': 1},
          'b': 2,
        },
      };
      expect(
        CloudiskBackupRules.computeContentHash(a),
        CloudiskBackupRules.computeContentHash(b),
      );
    });

    test('changes when payload changes', () {
      final a = <String, dynamic>{
        'settings': <String, dynamic>{'courseReminderMinutes': 15},
      };
      final b = <String, dynamic>{
        'settings': <String, dynamic>{'courseReminderMinutes': 30},
      };
      expect(
        CloudiskBackupRules.computeContentHash(a),
        isNot(CloudiskBackupRules.computeContentHash(b)),
      );
    });
  });

  group('CloudiskBackupRules.threeWayMerge', () {
    test('merges non-conflicting scalar and nested settings changes', () {
      final base = <String, dynamic>{
        'exportedAt': '2026-12-07T00:00:00.000Z',
        'settings': <String, dynamic>{
          'languageCode': 'zh',
          'courseReminderMinutes': 15,
          'appearance': <String, dynamic>{
            'homeItems': <String>['a'],
            'widgetItems': <String>['w1'],
          },
        },
        'localData': <String, dynamic>{},
      };
      final local = <String, dynamic>{
        'exportedAt': '2026-12-07T01:00:00.000Z',
        'settings': <String, dynamic>{
          'languageCode': 'en', // local 改了
          'courseReminderMinutes': 15,
          'appearance': <String, dynamic>{
            'homeItems': <String>['a', 'b'], // local 改了
            'widgetItems': <String>['w1'],
          },
        },
        'localData': <String, dynamic>{},
      };
      final remote = <String, dynamic>{
        'exportedAt': '2026-12-07T02:00:00.000Z',
        'settings': <String, dynamic>{
          'languageCode': 'zh',
          'courseReminderMinutes': 30, // remote 改了
          'appearance': <String, dynamic>{
            'homeItems': <String>['a'],
            'widgetItems': <String>['w1', 'w2'], // remote 改了
          },
        },
        'localData': <String, dynamic>{},
      };

      final merged = CloudiskBackupRules.threeWayMerge(
        base: base,
        local: local,
        remote: remote,
        now: DateTime.utc(2026, 12, 7, 3),
      );

      final settings = merged['settings'] as Map<String, dynamic>;
      expect(settings['languageCode'], 'en');
      expect(settings['courseReminderMinutes'], 30);
      final appearance = settings['appearance'] as Map<String, dynamic>;
      expect(appearance['homeItems'], <String>['a', 'b']);
      expect(appearance['widgetItems'], <String>['w1', 'w2']);
    });

    test('infers local deletion against base and emits tombstone without resurrecting', () {
      final now = DateTime.utc(2026, 12, 7, 4);
      final base = <String, dynamic>{
        'exportedAt': '2026-12-07T00:00:00.000Z',
        'settings': <String, dynamic>{},
        'localData': <String, dynamic>{
          'homeworkList': <dynamic>[
            <String, dynamic>{'id': 'hw-1', 'title': 'A'},
            <String, dynamic>{'id': 'hw-2', 'title': 'B'},
          ],
        },
      };
      final local = <String, dynamic>{
        'exportedAt': '2026-12-07T01:00:00.000Z',
        'settings': <String, dynamic>{},
        'localData': <String, dynamic>{
          // hw-2 被本地删除，同时新增 hw-3
          'homeworkList': <dynamic>[
            <String, dynamic>{'id': 'hw-1', 'title': 'A'},
            <String, dynamic>{'id': 'hw-3', 'title': 'C'},
          ],
        },
      };
      final remote = <String, dynamic>{
        'exportedAt': '2026-12-07T02:00:00.000Z',
        'settings': <String, dynamic>{},
        'localData': <String, dynamic>{
          // 远端还留着 hw-2，且新增 hw-4
          'homeworkList': <dynamic>[
            <String, dynamic>{'id': 'hw-1', 'title': 'A'},
            <String, dynamic>{'id': 'hw-2', 'title': 'B'},
            <String, dynamic>{'id': 'hw-4', 'title': 'D'},
          ],
        },
      };

      final merged = CloudiskBackupRules.threeWayMerge(
        base: base,
        local: local,
        remote: remote,
        now: now,
      );
      final localData = merged['localData'] as Map<String, dynamic>;
      final hwIds = (localData['homeworkList'] as List)
          .map((e) => (e as Map)['id'])
          .toSet();
      expect(hwIds, <String>{'hw-1', 'hw-3', 'hw-4'});

      final deleted =
          (localData['deletedRecords'] as Map<String, dynamic>)['homeworkList']
              as List;
      expect(deleted.map((e) => (e as Map)['id']), contains('hw-2'));
    });

    test('falls back safely when hasBase is false (legacy upgrade with dirty local)', () {
      final local = <String, dynamic>{
        'settings': <String, dynamic>{'languageCode': 'en'},
        'localData': <String, dynamic>{
          'homeworkList': <dynamic>[
            <String, dynamic>{'id': 'hw-local', 'title': 'L'},
          ],
        },
      };
      final remote = <String, dynamic>{
        'settings': <String, dynamic>{
          'languageCode': 'zh',
          'courseReminderMinutes': 20,
        },
        'localData': <String, dynamic>{
          'homeworkList': <dynamic>[
            <String, dynamic>{'id': 'hw-remote', 'title': 'R'},
          ],
        },
      };

      final merged = CloudiskBackupRules.threeWayMerge(
        base: const <String, dynamic>{},
        local: local,
        remote: remote,
        hasBase: false,
      );
      final settings = merged['settings'] as Map<String, dynamic>;
      expect(settings['languageCode'], 'en'); // 本地保留
      expect(settings['courseReminderMinutes'], 20); // 远端补齐
      final hwIds = ((merged['localData'] as Map)['homeworkList'] as List)
          .map((e) => (e as Map)['id'])
          .toSet();
      expect(hwIds, <String>{'hw-local', 'hw-remote'});
    });
  });
}
