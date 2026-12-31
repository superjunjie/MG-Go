import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mg_go/services/mg/mg_exception.dart';
import 'package:mg_go/services/mg/zone_config.dart';

import 'mg_test_support.dart';

/// 默认登录/令牌交换成功响应（演示数据）。
Map<String, dynamic> loginOkBody({
  String token = kLoginToken,
  String userId = kUserId,
  String phone = kPhone,
  String nickname = kNickname,
  Object? expiry = 1799999999000,
}) =>
    <String, dynamic>{
      'req_id': 'req-login',
      'data': <String, dynamic>{
        'loginData': <String, dynamic>{
          'token': token,
          'user_id': userId,
          'mobile': phone,
          'nick_name': nickname,
          'expiry_time': expiry,
        },
      },
    };

Map<String, dynamic> exchangeOkBody({
  String swapToken = kSwapToken,
  String saicUserId = kSaicUserId,
  String zoneAccessToken = kZoneToken,
  String zoneUserId = kZoneUserId,
}) =>
    <String, dynamic>{
      'req_id': 'req-exchange',
      'data': <String, dynamic>{
        'swapToken': swapToken,
        'saicUserId': saicUserId,
        'zoneAccessToken': zoneAccessToken,
        'zoneUserId': zoneUserId,
      },
    };

void main() {
  group('MgClient.login 登录 + 令牌交换', () {
    test('完整流程：路径/方法/表单/签名/头/字段，返回含 zoneAccessToken 的会话', () async {
      final requests = <http.Request>[];
      final logs = <String>[];
      final mock = MockClient((request) async {
        requests.add(request);
        if (request.url.path == '/app-mp/user/1.0/loginV2') {
          return jsonResponse(loginOkBody());
        }
        if (request.url.path == '/app-mp/user/1.1/getOutSideServiceToken') {
          return jsonResponse(exchangeOkBody());
        }
        fail('unexpected request: ${request.method} ${request.url}');
      });
      final client = makeClient(mock, logger: logs.add);

      final session = await client.login(phone: kPhone, password: kPassword);

      expect(requests, hasLength(2));

      // ---- 1) loginV2 ----
      final loginReq = requests[0];
      expect(
        loginReq.url.toString(),
        'https://capi-pv.saicmotor.com/app-mp/user/1.0/loginV2',
      );
      expectBanmaSigned(loginReq, 'user/1.0/loginV2');
      expect(loginReq.url.host, 'capi-pv.saicmotor.com');

      // 表单体：只有 data 字段，值为紧凑 JSON 字符串。
      final form = Uri.splitQueryString(loginReq.body);
      expect(form.keys.toList(), <String>['data']);
      expect(loginReq.body.startsWith('data='), isTrue);
      final payload = decodeFormPayload(loginReq);
      expect(payload['mobile'], kPhone);
      expect(payload['mobilePhone'], isNull,
          reason: 'loginV2 账号字段是 mobile，不是 mobilePhone');
      expect(payload['password'], kPassword);
      expect(payload['brandCode'], '2');
      expect(payload['appType'], 'MG');
      expect(payload['deviceId'], kDeviceId);
      expect(payload['platformType'], 'android');
      expect(payload['appVersion'], '2.3.1');
      expect(payload['nonce'], startsWith(BanmaConfig.privateKey));
      expect(
        RegExp(
          r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
        ).hasMatch(
          (payload['nonce'] as String).substring(BanmaConfig.privateKey.length),
        ),
        isTrue,
      );
      // 登录请求头：Banma 公共头 + 风控/客户端标识头；不带 token 头。
      expect(header(loginReq, 'timestamp'), testNow().millisecondsSinceEpoch.toString());
      expect(header(loginReq, 'app-type'), 'mgapp');
      expect(header(loginReq, 'sign'), isNotNull);
      expect(header(loginReq, 'brandCode'), '2');
      expect(header(loginReq, 'appId'), 'MG');
      expect(header(loginReq, 'content-type'), contains('application/x-www-form-urlencoded'));
      expect(header(loginReq, 'X-client-id'), 'App');
      expect(header(loginReq, 'versionCode'), '2.3.1');
      expect(header(loginReq, 'channelID'), 'MG');
      expect(header(loginReq, 'os'), 'Android');
      expect(header(loginReq, 'Uuid'), kDeviceId);
      expect(header(loginReq, 'token'), isNull);

      // ---- 2) getOutSideServiceToken ----
      final exchangeReq = requests[1];
      expect(
        exchangeReq.url.toString(),
        'https://capi-pv.saicmotor.com/app-mp/user/1.1/getOutSideServiceToken',
      );
      expectBanmaSigned(exchangeReq, 'user/1.1/getOutSideServiceToken');
      expect(header(exchangeReq, 'token'), isNull);
      final exchangePayload = decodeFormPayload(exchangeReq);
      expect(exchangePayload['types'], <dynamic>[1, 2]);
      expect(exchangePayload['deviceId'], kDeviceId);
      expect(exchangePayload['token'], kLoginToken);
      expect(exchangePayload['brandCode'], '2');
      expect(exchangePayload['nonce'], startsWith(BanmaConfig.privateKey));
      expect(exchangePayload.keys, containsAll(<String>['nonce']));

      // ---- 会话 ----
      expect(session.loginToken, kLoginToken);
      expect(session.userId, kUserId);
      expect(session.phoneMasked, '138****0707');
      expect(session.swapToken, kSwapToken);
      expect(session.saicUserId, kSaicUserId);
      expect(session.zoneAccessToken, kZoneToken);
      expect(session.zoneUserId, kZoneUserId);
      expect(session.nickname, kNickname);
      expect(session.expiresAt, isNotNull);
      expect(session.expiresAt!.millisecondsSinceEpoch, 1799999999000);
      expect(session.hasZoneToken, isTrue);
      expect(client.currentSession?.zoneAccessToken, kZoneToken);
      expect(client.currentSession?.loginToken, kLoginToken);

      // ---- 日志脱敏：不含密码/手机号/令牌/sign ----
      final logText = logs.join('\n');
      expect(logs, isNotEmpty);
      for (final secret in <String>[
        kPassword,
        kPhone,
        kLoginToken,
        kSwapToken,
        kZoneToken,
        header(loginReq, 'sign')!,
        header(exchangeReq, 'sign')!,
        kDeviceId,
      ]) {
        expect(logText.contains(secret), isFalse,
            reason: 'log leaked sensitive value: $secret');
      }
      expect(logText, contains('POST /app-mp/user/1.0/loginV2 -> HTTP 200'));
      client.close();
    });

    test('默认登录体账号字段为 mobile，且可用 loginPayloadBuilder 覆盖', () async {
      final requests = <http.Request>[];
      final mock = MockClient((request) async {
        requests.add(request);
        if (request.url.path.endsWith('/loginV2')) {
          return jsonResponse(loginOkBody(token: 't-custom'));
        }
        return jsonResponse(exchangeOkBody(zoneAccessToken: 'z-custom'));
      });
      final client = makeClient(
        mock,
        loginPayloadBuilder: (phone, password, deviceId) => <String, dynamic>{
          'phone': phone,
          'pwd': password,
          'deviceId': deviceId,
          'extra': 'x',
        },
      );
      final session =
          await client.login(phone: ' 13800000707 ', password: kPassword);
      final payload = decodeFormPayload(requests.first);
      expect(payload.keys.toSet(), <String>{'phone', 'pwd', 'deviceId', 'extra', 'nonce'});
      expect(payload['phone'], kPhone, reason: 'phone should be trimmed');
      expect(payload['pwd'], kPassword);
      expect(payload['mobile'], isNull);
      expect(session.loginToken, 't-custom');
      expect(session.zoneAccessToken, 'z-custom');
      expect(session.phoneMasked, '138****0707');
    });

    test('登录响应多形态容错：data.token / data.result.token / data.loginData.token', () async {
      final shapes = <Map<String, dynamic>>[
        <String, dynamic>{
          'data': <String, dynamic>{'token': 'T', 'userId': 'U'},
        },
        <String, dynamic>{
          'data': <String, dynamic>{
            'result': <String, dynamic>{'token': 'T', 'userId': 'U'},
          },
        },
        <String, dynamic>{
          'data': <String, dynamic>{
            'loginData': <String, dynamic>{'token': 'T', 'user_id': 'U'},
          },
        },
        <String, dynamic>{
          'data': <String, dynamic>{
            'loginData': <String, dynamic>{'token': 'T'},
            'userId': 'U',
          },
        },
      ];
      for (final body in shapes) {
        final mock = MockClient((request) async {
          if (request.url.path.endsWith('/loginV2')) {
            return jsonResponse(body);
          }
          return jsonResponse(exchangeOkBody());
        });
        final client = makeClient(mock);
        final session = await client.login(phone: kPhone, password: kPassword);
        expect(session.loginToken, 'T', reason: '$body');
        expect(session.userId, 'U', reason: '$body');
        expect(session.phoneMasked, '138****0707', reason: 'fallback to input phone');
        client.close();
      }
    });

    test('令牌交换响应嵌套容错 + login 缺 userId 时回退 + JWT exp 解析', () async {
      final tokenJwt = fakeJwt(<String, dynamic>{'exp': 1799999999, 'uid': kUserId});
      final requests = <http.Request>[];
      final mock = MockClient((request) async {
        requests.add(request);
        if (request.url.path.endsWith('/loginV2')) {
          return jsonResponse(<String, dynamic>{
            'data': <String, dynamic>{
              'token': tokenJwt,
              'mobile': kPhone,
            },
          });
        }
        return jsonResponse(<String, dynamic>{
          'data': <String, dynamic>{
            'result': <String, dynamic>{
              'swap_token': 'swap-2',
              'saic_user_id': 20002,
              'zone_access_token': 'zone-2',
              'zone_user_id': 30003,
            },
            'user_id': '999',
          },
        });
      });
      final client = makeClient(mock);
      final session = await client.login(phone: kPhone, password: kPassword);
      expect(session.loginToken, tokenJwt);
      // login 无 userId → 回退交换响应里的 user_id。
      expect(session.userId, '999');
      expect(session.swapToken, 'swap-2');
      expect(session.saicUserId, '20002');
      expect(session.zoneAccessToken, 'zone-2');
      expect(session.zoneUserId, '30003');
      // login 无 expiresAt → 由本地假 JWT 的 exp（秒）解析。
      expect(session.expiresAt!.millisecondsSinceEpoch, 1799999999000);
      expect(requests, hasLength(2));
    });

    test('zone 令牌位于 data.zone.accessToken 嵌套结构时也能解析', () async {
      final mock = MockClient((request) async {
        if (request.url.path.endsWith('/loginV2')) {
          return jsonResponse(loginOkBody());
        }
        return jsonResponse(<String, dynamic>{
          'data': <String, dynamic>{
            'swapToken': 's',
            'saicUserId': 'saic',
            'zone': <String, dynamic>{'accessToken': 'zone-nested'},
          },
        });
      });
      final client = makeClient(mock);
      final session = await client.login(phone: kPhone, password: kPassword);
      expect(session.zoneAccessToken, 'zone-nested');
      expect(session.swapToken, 's');
      expect(session.saicUserId, 'saic');
      expect(session.zoneUserId, isNull);
    });

    test('登录失败（业务码 21102）：抛 business，只请求一次、不重试', () async {
      var calls = 0;
      final mock = MockClient((request) async {
        calls++;
        return jsonResponse(<String, dynamic>{
          'err_resp': <String, dynamic>{'code': '21102', 'msg': '账号或密码错误'},
        });
      });
      final client = makeClient(mock);
      await expectLater(
        client.login(phone: kPhone, password: 'wrong-password'),
        throwsA(
          isA<MgApiException>()
              .having((e) => e.kind, 'kind', MgErrorKind.business)
              .having((e) => e.code, 'code', '21102')
              .having((e) => e.httpStatus, 'httpStatus', 200)
              .having((e) => e.userMessage, 'userMessage', '账号或密码错误'),
        ),
      );
      expect(calls, 1, reason: 'login must not retry');
      expect(client.currentSession, isNull);
    });

    test('登录 HTTP 401：抛 auth，只请求一次、不重试', () async {
      var calls = 0;
      final mock = MockClient((request) async {
        calls++;
        return jsonResponse(<String, dynamic>{'msg': '未授权'}, status: 401);
      });
      final client = makeClient(mock);
      await expectLater(
        client.login(phone: kPhone, password: kPassword),
        throwsA(
          isA<MgApiException>()
              .having((e) => e.kind, 'kind', MgErrorKind.auth)
              .having((e) => e.code, 'code', '401')
              .having((e) => e.httpStatus, 'httpStatus', 401)
              .having((e) => e.userMessage, 'userMessage', '登录已失效，请重新登录'),
        ),
      );
      expect(calls, 1);
      expect(client.currentSession, isNull);
    });

    test('loginV2 缺令牌：抛 protocol，且不发起令牌交换', () async {
      final requests = <http.Request>[];
      final mock = MockClient((request) async {
        requests.add(request);
        return jsonResponse(<String, dynamic>{
          'data': <String, dynamic>{'userId': '1'},
        });
      });
      final client = makeClient(mock);
      await expectLater(
        client.login(phone: kPhone, password: kPassword),
        throwsA(
          isA<MgApiException>()
              .having((e) => e.kind, 'kind', MgErrorKind.protocol)
              .having((e) => e.code, 'code', 'login_token_missing'),
        ),
      );
      expect(requests, hasLength(1));
      expect(requests.single.url.path, '/app-mp/user/1.0/loginV2');
      expect(client.currentSession, isNull);
    });

    test('令牌交换失败（14101）：抛 auth、不建立会话、只尝试一次', () async {
      final requests = <http.Request>[];
      final mock = MockClient((request) async {
        requests.add(request);
        if (request.url.path.endsWith('/loginV2')) {
          return jsonResponse(loginOkBody());
        }
        return jsonResponse(<String, dynamic>{
          'err_resp': <String, dynamic>{'code': '14101', 'msg': '账号已失效，请重新登录'},
        });
      });
      final client = makeClient(mock);
      await expectLater(
        client.login(phone: kPhone, password: kPassword),
        throwsA(
          isA<MgApiException>()
              .having((e) => e.kind, 'kind', MgErrorKind.auth)
              .having((e) => e.code, 'code', '14101'),
        ),
      );
      expect(requests, hasLength(2));
      expect(client.currentSession, isNull);
    });

    test('令牌交换未返回 Zone 令牌：抛 protocol、不建立会话', () async {
      final requests = <http.Request>[];
      final mock = MockClient((request) async {
        requests.add(request);
        if (request.url.path.endsWith('/loginV2')) {
          return jsonResponse(loginOkBody());
        }
        return jsonResponse(<String, dynamic>{
          'data': <String, dynamic>{'swapToken': 's', 'saicUserId': 'saic'},
        });
      });
      final client = makeClient(mock);
      await expectLater(
        client.login(phone: kPhone, password: kPassword),
        throwsA(
          isA<MgApiException>()
              .having((e) => e.kind, 'kind', MgErrorKind.protocol)
              .having((e) => e.code, 'code', 'zone_token_missing'),
        ),
      );
      expect(requests, hasLength(2));
      expect(client.currentSession, isNull);
    });

    test('空手机号/空密码：本地拒绝，不发起任何网络请求', () async {
      var calls = 0;
      final mock = MockClient((request) async {
        calls++;
        return jsonResponse(loginOkBody());
      });
      final client = makeClient(mock);
      await expectLater(
        client.login(phone: '  ', password: kPassword),
        throwsA(isA<MgApiException>()
            .having((e) => e.kind, 'kind', MgErrorKind.protocol)),
      );
      await expectLater(
        client.login(phone: kPhone, password: ''),
        throwsA(isA<MgApiException>()
            .having((e) => e.kind, 'kind', MgErrorKind.protocol)),
      );
      expect(calls, 0);
    });

    test('登录响应 JSON 解析失败 / 非对象：抛 protocol（不崩溃）', () async {
      for (final bad in <http.Response>[
        textResponse('not json'),
        textResponse('[1,2,3]'),
        textResponse('', status: 200),
      ]) {
        final mock = MockClient((request) async => bad);
        final client = makeClient(mock);
        await expectLater(
          client.login(phone: kPhone, password: kPassword),
          throwsA(isA<MgApiException>()
              .having((e) => e.kind, 'kind', MgErrorKind.protocol)),
        );
      }
    });
  });

  group('MgClient.refreshZoneToken', () {
    test('用 loginToken 重调交换接口并更新令牌；保留账号资料', () async {
      final requests = <http.Request>[];
      final mock = MockClient((request) async {
        requests.add(request);
        return jsonResponse(exchangeOkBody(
          swapToken: 'swap-refreshed',
          saicUserId: 'saic-refreshed',
          zoneAccessToken: 'zone-token-refreshed',
          zoneUserId: 'zone-user-refreshed',
        ));
      });
      final client = makeClient(mock);
      final original = testSession();
      final refreshed = await client.refreshZoneToken(original);

      expect(requests, hasLength(1));
      expect(
        requests.single.url.toString(),
        'https://capi-pv.saicmotor.com/app-mp/user/1.1/getOutSideServiceToken',
      );
      expectBanmaSigned(requests.single, 'user/1.1/getOutSideServiceToken');
      final payload = decodeFormPayload(requests.single);
      expect(payload['token'], kLoginToken);
      expect(payload['types'], <dynamic>[1, 2]);
      expect(payload['deviceId'], kDeviceId);
      expect(payload['brandCode'], '2');

      expect(refreshed.loginToken, original.loginToken);
      expect(refreshed.userId, original.userId);
      expect(refreshed.phoneMasked, original.phoneMasked);
      expect(refreshed.nickname, original.nickname);
      expect(refreshed.expiresAt, original.expiresAt);
      expect(refreshed.swapToken, 'swap-refreshed');
      expect(refreshed.saicUserId, 'saic-refreshed');
      expect(refreshed.zoneAccessToken, 'zone-token-refreshed');
      expect(refreshed.zoneUserId, 'zone-user-refreshed');
      expect(client.currentSession, same(refreshed));
    });

    test('交换响应仅含新 Zone 令牌时保留旧 swap/saic/zoneUser 字段', () async {
      final mock = MockClient((request) async {
        return jsonResponse(<String, dynamic>{
          'data': <String, dynamic>{'zoneAccessToken': 'zone-only-new'},
        });
      });
      final client = makeClient(mock);
      final original = testSession();
      final refreshed = await client.refreshZoneToken(original);
      expect(refreshed.zoneAccessToken, 'zone-only-new');
      expect(refreshed.swapToken, kSwapToken);
      expect(refreshed.saicUserId, kSaicUserId);
      expect(refreshed.zoneUserId, kZoneUserId);
      expect(refreshed.loginToken, kLoginToken);
      expect(refreshed.phoneMasked, '138****0707');
    });

    test('上游业务失败 → auth；不重试', () async {
      var calls = 0;
      final mock = MockClient((request) async {
        calls++;
        return jsonResponse(<String, dynamic>{
          'err_resp': <String, dynamic>{'code': '14101', 'msg': '账号已失效，请重新登录'},
        });
      });
      final client = makeClient(mock);
      await expectLater(
        client.refreshZoneToken(testSession()),
        throwsA(isA<MgApiException>()
            .having((e) => e.kind, 'kind', MgErrorKind.auth)
            .having((e) => e.code, 'code', '14101')),
      );
      expect(calls, 1);
    });

    test('缺少 loginToken → auth，不发请求', () async {
      var calls = 0;
      final mock = MockClient((request) async {
        calls++;
        return jsonResponse(exchangeOkBody());
      });
      final client = makeClient(mock);
      await expectLater(
        client.refreshZoneToken(testSession(loginToken: '')),
        throwsA(isA<MgApiException>()
            .having((e) => e.kind, 'kind', MgErrorKind.auth)
            .having((e) => e.code, 'code', 'login_token_missing')),
      );
      expect(calls, 0);
    });

    test('网络异常按 network 抛出（401 自动刷新路径会统一转 auth）', () async {
      final mock = MockClient((request) async {
        throw http.ClientException('connection refused');
      });
      final client = makeClient(mock);
      await expectLater(
        client.refreshZoneToken(testSession()),
        throwsA(isA<MgApiException>()
            .having((e) => e.kind, 'kind', MgErrorKind.network)),
      );
    });
  });
}
