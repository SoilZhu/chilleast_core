import 'dart:convert';
import 'dart:io';

import 'package:chilleast_core/chilleast_core.dart';
import 'package:test/test.dart';

void main() {
  late Directory tempDir;
  late File file;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('chilleast_kv_');
    file = File('${tempDir.path}/session.json');
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('FileKeyValueStore', () {
    test('persists values and reloads from disk', () async {
      final first = FileKeyValueStore(
        file: file,
        flushDebounce: Duration.zero,
      );
      await first.setString('chilleast_core.session_cookies', '{"a":1}');
      await first.flush();

      final second = FileKeyValueStore(file: file);
      expect(
        await second.getString('chilleast_core.session_cookies'),
        '{"a":1}',
      );
    });

    test('writes versioned envelope', () async {
      final store = FileKeyValueStore(file: file, flushDebounce: Duration.zero);
      await store.setString('k', 'v');
      await store.flush();

      final decoded = jsonDecode(await file.readAsString());
      expect(decoded, isA<Map<String, dynamic>>());
      expect((decoded as Map<String, dynamic>)['v'],
          FileKeyValueStore.formatVersion);
    });

    test('rejects credential-like keys', () async {
      final store = FileKeyValueStore(file: file, flushDebounce: Duration.zero);
      for (final key in <String>[
        'campus_password',
        'user_username',
        'credential',
        'accountInfo',
      ]) {
        expect(
          () => store.setString(key, 'secret'),
          throwsA(isA<ArgumentError>()),
          reason: 'key $key must be rejected',
        );
      }
      // 拒绝后不得产生任何落盘内容。
      await store.flush();
      if (await file.exists()) {
        expect(await file.readAsString(), isNot(contains('secret')));
      }
    });

    test('rejects empty and surviving writes atomically', () async {
      final store = FileKeyValueStore(file: file, flushDebounce: Duration.zero);
      await store.setString('a', '1');
      await store.setString('b', '2');
      await store.remove('a');

      final reloaded = FileKeyValueStore(file: file);
      expect(await reloaded.getString('a'), isNull);
      expect(await reloaded.getString('b'), '2');
    });

    test('recovers from corrupted file instead of crashing', () async {
      await file.writeAsString('{not-json');
      final store = FileKeyValueStore(file: file);
      expect(await store.getString('anything'), isNull);
      await store.setString('k', 'v');
      expect(await store.getString('k'), 'v');
    });

    test('clear removes file and in-memory entries', () async {
      final store = FileKeyValueStore(file: file, flushDebounce: Duration.zero);
      await store.setString('k', 'v');
      await store.flush();
      expect(await file.exists(), isTrue);

      await store.clear();
      expect(await file.exists(), isFalse);
      expect(await store.getString('k'), isNull);
    });

    test('debounced writes flush on explicit flush()', () async {
      final store = FileKeyValueStore(
        file: file,
        flushDebounce: const Duration(seconds: 30),
      );
      await store.setString('k', 'v');
      expect(await file.exists(), isFalse);

      await store.flush();
      expect(await file.exists(), isTrue);
      final reloaded = FileKeyValueStore(file: file);
      expect(await reloaded.getString('k'), 'v');
    });

    test('file permissions are tightened to 600 on POSIX', () async {
      if (Platform.isWindows) return;
      final store = FileKeyValueStore(file: file, flushDebounce: Duration.zero);
      await store.setString('k', 'v');
      await store.flush();

      final stat = await Process.run('stat', <String>['-c', '%a', file.path]);
      expect((stat.stdout as String).trim(), '600');
    });

    test('does not leave temp files behind', () async {
      final store = FileKeyValueStore(file: file, flushDebounce: Duration.zero);
      await store.setString('k', 'v');
      await store.flush();

      final leftovers = tempDir
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.tmp'))
          .toList();
      expect(leftovers, isEmpty);
    });
  });
}
