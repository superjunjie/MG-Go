import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:mg_go/models/app_exception.dart';
import 'package:mg_go/services/mg/mg_exception.dart';
import 'package:mg_go/services/mg/mg_session.dart';

MgSession _fullSession() => MgSession(
      loginToken: 'login-token-demo',
      userId: '10000000000001',
      phoneMasked: '138****0707',
      swapToken: 'swap-token-demo',
      saicUserId: '20000000000002',
      zoneAccessToken: 'zone-token-demo',
      zoneUserId: '30000000000003',
      nickname: '演示车主',
      expiresAt: DateTime.utc(2027, 1, 8, 12, 30, 0),
    );

void main() {
  group('MgSession', () {
    test('toJson / fromJson 全字段往返（含 expiresAt UTC ISO8601）', () {
      final original = _fullSession();
      final json = original.toJson();
      expect(json['loginToken'], 'login-token-demo');
      expect(json['userId'], '10000000000001');
      expect(json['phoneMasked'], '138****0707');
      expect(json['swapToken'], 'swap-token-demo');
      expect(json['saicUserId'], '20000000000002');
      expect(json['zoneAccessToken'], 'zone-token-demo');
      expect(json['zoneUserId'], '30000000000003');
      expect(json['nickname'], '演示车主');
      expect(json['expiresAt'], '2027-01-08T12:30:00.000Z');

      final restored = MgSession.fromJson(json);
      expect(restored.loginToken, original.loginToken);
      expect(restored.userId, original.userId);
      expect(restored.phoneMasked, original.phoneMasked);
      expect(restored.swapToken, original.swapToken);
      expect(restored.saicUserId, original.saicUserId);
      expect(restored.zoneAccessToken, original.zoneAccessToken);
      expect(restored.zoneUserId, original.zoneUserId);
      expect(restored.nickname, original.nickname);
      expect(
        restored.expiresAt!.millisecondsSinceEpoch,
        original.expiresAt!.millisecondsSinceEpoch,
      );
      expect(jsonEncode(restored.toJson()), jsonEncode(json));
    });

    test('fromJson 缺失字段容错：仅必有键给空串，其余 null', () {
      final session = MgSession.fromJson(<String, dynamic>{
        'loginToken': 't',
      });
      expect(session.loginToken, 't');
      expect(session.userId, '');
      expect(session.phoneMasked, '');
      expect(session.swapToken, isNull);
      expect(session.saicUserId, isNull);
      expect(session.zoneAccessToken, isNull);
      expect(session.zoneUserId, isNull);
      expect(session.nickname, isNull);
      expect(session.expiresAt, isNull);
      expect(session.hasLoginToken, isTrue);
      expect(session.hasZoneToken, isFalse);
      expect(session.hasLegacyToken, isFalse);

      // 空 map 不抛异常。
      final empty = MgSession.fromJson(const <String, dynamic>{});
      expect(empty.loginToken, '');
      expect(empty.hasLoginToken, isFalse);
    });

    test('fromJson 宽容 snake_case / 数字 ID / 原始手机号 / 毫秒过期时间', () {
      final session = MgSession.fromJson(<String, dynamic>{
        'login_token': 'login-token-demo',
        'user_id': 10000000000001,
        'mobile': '13800000707',
        'swap_token': 'swap-token-demo',
        'saic_user_id': 20000000000002,
        'zone_access_token': 'zone-token-demo',
        'zone_user_id': 30000000000003,
        'nick_name': '演示车主',
        'expires_at': 1799999999000,
      });
      expect(session.loginToken, 'login-token-demo');
      expect(session.userId, '10000000000001');
      expect(session.phoneMasked, '138****0707');
      expect(session.swapToken, 'swap-token-demo');
      expect(session.saicUserId, '20000000000002');
      expect(session.zoneAccessToken, 'zone-token-demo');
      expect(session.zoneUserId, '30000000000003');
      expect(session.nickname, '演示车主');
      expect(session.expiresAt!.millisecondsSinceEpoch, 1799999999000);

      // 已脱敏的 phoneMasked 原样保留（不二次处理）。
      final stored = MgSession.fromJson(<String, dynamic>{
        'loginToken': 't',
        'userId': 'u',
        'phoneMasked': '138****0707',
      });
      expect(stored.phoneMasked, '138****0707');

      // ISO 字符串与秒级时间戳也接受。
      final iso = MgSession.fromJson(<String, dynamic>{
        'loginToken': 't',
        'expiresAt': '2027-01-08T12:30:00.000Z',
      });
      expect(iso.expiresAt!.toUtc(), DateTime.utc(2027, 1, 8, 12, 30, 0));
      final seconds = MgSession.fromJson(<String, dynamic>{
        'loginToken': 't',
        'expiresAt': '1799999999',
      });
      expect(seconds.expiresAt!.millisecondsSinceEpoch, 1799999999000);
    });

    test('maskPhone：手机号脱敏与边界', () {
      expect(MgSession.maskPhone('13800000707'), '138****0707');
      expect(MgSession.maskPhone(' 138 0000 0707 '), '138****0707');
      expect(MgSession.maskPhone('138****0707'), '138****0707');
      expect(MgSession.maskPhone(''), '');
      expect(MgSession.maskPhone(null), '');
      expect(MgSession.maskPhone('12345'), '1****5');
      expect(MgSession.maskPhone('123'), '1****');
      expect(MgSession.maskPhone('1'), '****');
    });

    test('toString / toRedactedJson / debugLabel 不包含任何令牌或完整手机号', () {
      final session = _fullSession();
      final text = session.toString();
      final redacted = session.toRedactedJson();
      final redactedJson = sessionRedactedJson(session);
      for (final secret in const <String>[
        'login-token-demo',
        'swap-token-demo',
        'zone-token-demo',
        '10000000000001',
        '20000000000002',
        '30000000000003',
        '13800000707',
        '演示车主',
      ]) {
        expect(text.contains(secret), isFalse, reason: 'toString leaked $secret');
        expect(redactedJson.contains(secret), isFalse,
            reason: 'redactedJson leaked $secret');
      }
      expect(redacted['loginToken'], '[已隐藏]');
      expect(redacted['swapToken'], '[已隐藏]');
      expect(redacted['zoneAccessToken'], '[已隐藏]');
      expect(redacted['saicUserId'], '[已隐藏]');
      expect(redacted['zoneUserId'], '[已隐藏]');
      expect(redacted['userId'], '[已隐藏]');
      expect(redacted['nickname'], '[已隐藏]');
      expect(redacted['phoneMasked'], '138****0707');
      expect(text, contains('phone=138****0707'));
      expect(redactedJson, contains('"[已隐藏]"'));
      // 未登录会话：redacted 中令牌为 null。
      final empty = MgSession.fromJson(const <String, dynamic>{});
      expect(empty.toRedactedJson()['loginToken'], isNull);
      expect(empty.toRedactedJson()['phoneMasked'], '');
      expect(sessionRedactedJson(null), '{}');
    });

    test('hasZoneToken / hasLegacyToken / isExpiredAt', () {
      final session = _fullSession();
      expect(session.hasLoginToken, isTrue);
      expect(session.hasZoneToken, isTrue);
      expect(session.hasLegacyToken, isTrue);
      expect(
        session.isExpiredAt(DateTime.utc(2027, 1, 8, 12, 29, 59)),
        isFalse,
      );
      expect(session.isExpiredAt(DateTime.utc(2027, 1, 8, 12, 30, 0)), isTrue);
      expect(session.isExpiredAt(DateTime.utc(2027, 2, 1)), isTrue);
      final noExpiry = MgSession.fromJson(const <String, dynamic>{
        'loginToken': 't',
      });
      expect(noExpiry.isExpiredAt(DateTime.utc(2030)), isFalse);
      expect(noExpiry.hasZoneToken, isFalse);
      expect(noExpiry.hasLegacyToken, isFalse);
    });
  });

  group('MgApiException', () {
    test('字段与 toString 不泄露 cause；可映射为 AppException', () {
      final cause = Exception('raw upstream detail token=secret');
      final e = MgApiException(
        kind: MgErrorKind.business,
        code: '14751',
        httpStatus: 200,
        userMessage: '你无权使用车辆，请咨询车主或联系客服',
        cause: cause,
      );
      expect(e.kind, MgErrorKind.business);
      expect(e.code, '14751');
      expect(e.httpStatus, 200);
      expect(e.userMessage, '你无权使用车辆，请咨询车主或联系客服');
      expect(e.isAuth, isFalse);
      expect(e.isNetwork, isFalse);
      expect(e.isBusiness, isTrue);
      expect(e.canRetry, isFalse);
      expect(e.toString(), contains('business'));
      expect(e.toString(), contains('14751'));
      expect(e.toString(), isNot(contains('raw upstream detail')));
      expect(e.toString(), isNot(contains('secret')));

      final app = e.toAppException();
      expect(app, isA<AppException>());
      expect(app.kind, AppErrorKind.business);
      expect(app.userMessage, e.userMessage);
      expect(app.code, '14751');
    });

    test('六种 kind 到 AppErrorKind 的映射与可重试性', () {
      const expected = <MgErrorKind, AppErrorKind>{
        MgErrorKind.network: AppErrorKind.network,
        MgErrorKind.timeout: AppErrorKind.timeout,
        MgErrorKind.auth: AppErrorKind.auth,
        MgErrorKind.business: AppErrorKind.business,
        MgErrorKind.protocol: AppErrorKind.protocol,
        MgErrorKind.unknown: AppErrorKind.unknown,
      };
      expected.forEach((mgKind, appKind) {
        final mg = MgApiException(kind: mgKind, userMessage: '提示');
        expect(mg.toAppException().kind, appKind, reason: mgKind.name);
        expect(mg.toAppException().userMessage, '提示');
        expect(mg.toAppException().code, isNull);
      });
      expect(
        const MgApiException(kind: MgErrorKind.network, userMessage: 'x')
            .isNetwork,
        isTrue,
      );
      expect(
        const MgApiException(kind: MgErrorKind.timeout, userMessage: 'x')
            .isNetwork,
        isTrue,
      );
      expect(
        const MgApiException(kind: MgErrorKind.timeout, userMessage: 'x')
            .canRetry,
        isTrue,
      );
      expect(
        const MgApiException(kind: MgErrorKind.protocol, userMessage: 'x')
            .canRetry,
        isTrue,
      );
      expect(
        const MgApiException(kind: MgErrorKind.auth, userMessage: 'x').isAuth,
        isTrue,
      );
      expect(
        const MgApiException(kind: MgErrorKind.auth, userMessage: 'x')
            .canRetry,
        isFalse,
      );
    });
  });
}
