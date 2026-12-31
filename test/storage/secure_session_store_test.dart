import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:mg_go/services/mg/mg_session.dart';
import 'package:mg_go/services/storage/secure_session_store.dart';
import 'package:mg_go/services/storage/storage_keys.dart';

import 'support/fake_secure_storage.dart';

const String kSessionKey = 'mg_go_session_v1';

MgSession buildSession() => MgSession(
      loginToken: 'demo-login-token',
      userId: 'user-1001',
      phoneMasked: '138****0707',
      swapToken: 'demo-swap-token',
      saicUserId: 'saic-user-1',
      zoneAccessToken: 'demo-zone-access-token',
      zoneUserId: 'zone-user-1',
      nickname: '演示车主',
      expiresAt: DateTime.utc(2026, 12, 31, 12),
    );

void main() {
  late FakeFlutterSecureStorage fake;
  late SecureSessionStore store;

  setUp(() {
    fake = FakeFlutterSecureStorage();
    store = SecureSessionStore(storage: fake);
  });

  test('会话键常量与文档一致：mg_go_session_v1', () {
    expect(StorageKeys.session, kSessionKey);
  });

  test('未保存时 read 返回 null，不删除任何键', () async {
    expect(await store.read(), isNull);
    expect(fake.values, isEmpty);
    expect(fake.readCalls, 1);
    expect(fake.deleteCalls, 0);
  });

  test('write 仅写入 mg_go_session_v1，值为 jsonEncode(session.toJson())', () async {
    final session = buildSession();
    await store.write(session);

    expect(fake.values.keys.toList(), <String>[kSessionKey]);
    final raw = fake.values[kSessionKey]!;
    expect(raw, jsonEncode(session.toJson()));
    final decoded = jsonDecode(raw) as Map<String, dynamic>;
    expect(decoded, equals(session.toJson()));
    expect(decoded['loginToken'], 'demo-login-token');
    expect(decoded['zoneAccessToken'], 'demo-zone-access-token');
    expect(decoded['expiresAt'], '2026-12-31T12:00:00.000Z');
    // 安全存储中不应出现密码字段。
    expect(decoded.containsKey('password'), isFalse);
    expect(decoded.keys.toSet(), <String>{
      'loginToken',
      'userId',
      'phoneMasked',
      'swapToken',
      'saicUserId',
      'zoneAccessToken',
      'zoneUserId',
      'nickname',
      'expiresAt',
    });
    expect(fake.writeCalls, 1);
  });

  test('write → read 完整往返（含全部可选字段与 UTC 过期时间）', () async {
    final session = buildSession();
    await store.write(session);

    final loaded = await store.read();
    expect(loaded, isNotNull);
    expect(loaded!.toJson(), equals(session.toJson()));
    expect(loaded.loginToken, 'demo-login-token');
    expect(loaded.userId, 'user-1001');
    expect(loaded.phoneMasked, '138****0707');
    expect(loaded.swapToken, 'demo-swap-token');
    expect(loaded.saicUserId, 'saic-user-1');
    expect(loaded.zoneAccessToken, 'demo-zone-access-token');
    expect(loaded.zoneUserId, 'zone-user-1');
    expect(loaded.nickname, '演示车主');
    expect(loaded.expiresAt, DateTime.utc(2026, 12, 31, 12));
    expect(loaded.expiresAt!.isUtc, isTrue);
    expect(loaded.hasLoginToken, isTrue);
    expect(loaded.hasZoneToken, isTrue);
    expect(loaded.hasLegacyToken, isTrue);
  });

  test('仅必填字段的会话可往返，可选字段保持 null', () async {
    const session = MgSession(
      loginToken: 'demo-login-token',
      userId: 'user-1001',
      phoneMasked: '138****0707',
    );
    await store.write(session);
    final loaded = await store.read();
    expect(loaded, isNotNull);
    expect(loaded!.toJson(), equals(session.toJson()));
    expect(loaded.swapToken, isNull);
    expect(loaded.saicUserId, isNull);
    expect(loaded.zoneAccessToken, isNull);
    expect(loaded.zoneUserId, isNull);
    expect(loaded.nickname, isNull);
    expect(loaded.expiresAt, isNull);
    expect(loaded.hasZoneToken, isFalse);
  });

  test('再次 write 覆盖同一键，不产生多份会话', () async {
    final first = buildSession();
    final second = MgSession(
      loginToken: 'demo-login-token-2',
      userId: 'user-2002',
      phoneMasked: '139****0808',
      zoneAccessToken: 'demo-zone-token-2',
      expiresAt: DateTime.utc(2027, 1, 1),
    );
    await store.write(first);
    await store.write(second);

    expect(fake.values.keys.toList(), <String>[kSessionKey]);
    expect(fake.writeCalls, 2);
    final loaded = await store.read();
    expect(loaded, isNotNull);
    expect(loaded!.toJson(), equals(second.toJson()));
    expect(loaded.loginToken, 'demo-login-token-2');
    expect(loaded.userId, 'user-2002');
    expect(loaded.swapToken, isNull);
    expect(loaded.nickname, isNull);
    expect(loaded.expiresAt, DateTime.utc(2027, 1, 1));
  });

  test('clear 删除会话；可重复调用且不影响其他键', () async {
    fake.values['unrelated_key'] = 'keep-me';
    await store.write(buildSession());
    expect(await store.read(), isNotNull);

    await store.clear();
    expect(fake.values.containsKey(kSessionKey), isFalse);
    expect(fake.values['unrelated_key'], 'keep-me');
    expect(await store.read(), isNull);

    // 重复 clear 不抛错。
    await store.clear();
    expect(fake.values['unrelated_key'], 'keep-me');
    expect(await store.read(), isNull);
  });

  test('只读写 mg_go_session_v1，不读取或清除其他键', () async {
    fake.values['other_session'] = jsonEncode(buildSession().toJson());
    expect(await store.read(), isNull);
    expect(fake.values['other_session'], isNotNull);
    expect(fake.deleteCalls, 0);

    await store.write(buildSession());
    expect(fake.values.keys.toSet(), <String>{'other_session', kSessionKey});
    final loaded = await store.read();
    expect(loaded, isNotNull);

    await store.clear();
    expect(fake.values.keys.toList(), <String>['other_session']);
  });

  test('损坏 JSON / 非对象内容：read 返回 null 并清除损坏数据', () async {
    for (final bad in <String>[
      '{broken',
      '[]',
      '"just a string"',
      '123',
      'null',
      'true',
    ]) {
      final localFake = FakeFlutterSecureStorage();
      localFake.values[kSessionKey] = bad;
      final localStore = SecureSessionStore(storage: localFake);

      expect(
        await localStore.read(),
        isNull,
        reason: 'payload=$bad 应被视为损坏会话',
      );
      expect(
        localFake.values.containsKey(kSessionKey),
        isFalse,
        reason: 'payload=$bad 的损坏数据应被清除',
      );
      expect(localFake.deleteCalls, 1);
    }
  });

  test('缺少必要字段（loginToken / userId）的会话视为损坏并清除', () async {
    final badSessions = <String>[
      '{}',
      jsonEncode(<String, dynamic>{
        'loginToken': '',
        'userId': 'user-1001',
        'phoneMasked': '138****0707',
      }),
      jsonEncode(<String, dynamic>{
        'loginToken': '   ',
        'userId': 'user-1001',
        'phoneMasked': '138****0707',
      }),
      jsonEncode(<String, dynamic>{
        'loginToken': 'demo-login-token',
        'userId': '',
        'phoneMasked': '138****0707',
      }),
      jsonEncode(<String, dynamic>{
        'loginToken': 'demo-login-token',
        'userId': '   ',
        'phoneMasked': '138****0707',
      }),
    ];
    for (final bad in badSessions) {
      final localFake = FakeFlutterSecureStorage();
      localFake.values[kSessionKey] = bad;
      final localStore = SecureSessionStore(storage: localFake);

      expect(await localStore.read(), isNull, reason: 'payload=$bad');
      expect(
        localFake.values.containsKey(kSessionKey),
        isFalse,
        reason: 'payload=$bad 的不完整会话应被清除',
      );
      expect(localFake.deleteCalls, 1);
    }
  });

  test('安全存储读取抛异常：按未登录返回 null，不删除现有数据', () async {
    fake.values[kSessionKey] = jsonEncode(buildSession().toJson());
    fake.failReads = true;

    expect(await store.read(), isNull);
    expect(fake.values[kSessionKey], isNotNull);
    expect(fake.deleteCalls, 0);

    // 读取恢复后，原会话仍可正常读取。
    fake.failReads = false;
    final loaded = await store.read();
    expect(loaded, isNotNull);
    expect(loaded!.loginToken, 'demo-login-token');
  });

  test('损坏数据清理失败时 read 仍返回 null（不抛异常）', () async {
    fake.values[kSessionKey] = '{broken';
    fake.failDeletes = true;

    expect(await store.read(), isNull);
    expect(fake.deleteCalls, 1);
    // 清理失败时损坏数据仍在；下次 read 会再次尝试清理并返回 null。
    expect(fake.values[kSessionKey], '{broken');
    expect(await store.read(), isNull);
    expect(fake.deleteCalls, 2);
  });

  test('write 失败向上抛出，不写入半截数据', () async {
    fake.failWrites = true;
    await expectLater(
      store.write(buildSession()),
      throwsA(isA<StateError>()),
    );
    expect(fake.values, isEmpty);
    expect(await store.read(), isNull);
  });

  test('clear 失败向上抛出（由调用方决定是否继续内存登出）', () async {
    await store.write(buildSession());
    fake.failDeletes = true;
    await expectLater(store.clear(), throwsA(isA<StateError>()));
    expect(fake.values.containsKey(kSessionKey), isTrue);

    fake.failDeletes = false;
    await store.clear();
    expect(fake.values.containsKey(kSessionKey), isFalse);
    expect(await store.read(), isNull);
  });

  test('空字符串内容按未保存处理，返回 null', () async {
    fake.values[kSessionKey] = '';
    expect(await store.read(), isNull);
    fake.values[kSessionKey] = '   ';
    expect(await store.read(), isNull);
  });
}
