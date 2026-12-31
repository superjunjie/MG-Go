import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mg_go/core/privacy.dart' show maskPhone, maskVin;
import 'package:mg_go/services/mg/mg_exception.dart';
import 'package:mg_go/services/mg/mg_session.dart';

import 'mg_test_support.dart';

/// 演示用 OSS 链接：包含 32 位 hash 与签名参数，用于验证原样返回/不被日志记录。
const String kImageUrl =
    'https://oss.example.invalid/carbody-img/0123456789abcdef0123456789abcdef.zip'
    '?OSSAccessKeyId=demo&Expires=1799999999&Signature=demo-signature';

const String kImagePath =
    '/app-mp/vehicle/2.0/getImgResourceByVinWithOstype';

Map<String, dynamic> decodeImageQuery(http.Request request) {
  final params = request.url.queryParameters;
  expect(params.keys.toList(), <String>['data'], reason: 'query 只能有 data');
  final decoded = jsonDecode(params['data']!);
  expect(decoded, isA<Map<String, dynamic>>());
  return decoded as Map<String, dynamic>;
}

/// 断言旧版 mp 车图资源 GET 请求的路径、query 与全部客户端头。
void expectImageRequest(http.Request request) {
  expect(request.method, 'GET');
  expect(request.url.scheme, 'https');
  expect(request.url.host, 'mp.ebanma.com');
  expect(request.url.path, kImagePath);
  expect(request.url.port, 443);
  expect(request.body, isEmpty);

  final payload = decodeImageQuery(request);
  final expectedTs = testNow().millisecondsSinceEpoch.toString();
  expect(payload.keys.toSet(), <String>{
    'vin',
    'ostype',
    'appVersion',
    'appId',
    'timestamp',
    'token',
  });
  expect(payload['vin'], kVin);
  expect(payload['ostype'], 'IOS');
  expect(payload['appVersion'], '2.0');
  expect(payload['appId'], 'MG');
  expect(payload['timestamp'], expectedTs);
  expect(payload['token'], kSwapToken);

  // 与参考实现 LiveAPIClient.send 对齐的客户端头。
  expect(header(request, 'Content-Type'), 'application/x-www-form-urlencoded');
  expect(header(request, 'Accept'), 'application/json');
  expect(header(request, 'token'), kSwapToken);
  expect(header(request, 'userid'), kSaicUserId);
  expect(header(request, 'brandCode'), '2');
  expect(header(request, 'appId'), 'MG');
  expect(header(request, 'app-type'), 'mgapp');
  expect(header(request, 'versionCode'), '2.2.9');
  expect(header(request, 'channelID'), 'MG');
  expect(header(request, 'os'), 'iOS');
  expect(header(request, 'osVersion'), '18.0');
  expect(header(request, 'Model'), 'ehs');
  expect(header(request, 'Accept-Language'), 'zh-cn');
  expect(header(request, 'timestamp'), expectedTs);
  expect(header(request, 'X-client-id'), 'App');
  expect(header(request, 'Uuid'), kDeviceId);
  expect(
    header(request, 'User-Agent'),
    'MGProject_PD/2.2.9 (iPhone; iOS 18.0; Scale/3.00)',
  );

  // 旧版 mp GET 不带 Banma sign，也不能混入 Zone 头。
  expect(header(request, 'sign'), isNull);
  expect(header(request, 'x-sign'), isNull);
  expect(header(request, 't-brand'), isNull);
  expect(header(request, 'x-token'), isNull);
  expect(header(request, 'authorization'), isNull);
}

void main() {
  group('MgClient.fetchVehicleImageResource', () {
    test('GET + data query + 旧版 mp 客户端头 + token/userid；解析 data.url 原样返回', () async {
      final requests = <http.Request>[];
      final mock = MockClient((request) async {
        requests.add(request);
        return jsonResponse(<String, dynamic>{
          'resultCode': 0,
          'resultMsg': 'success',
          'data': <String, dynamic>{'url': kImageUrl},
        });
      });
      final client = makeClient(mock);

      final url = await client.fetchVehicleImageResource(
        testSession(),
        '  $kVin  ',
      );

      expect(url, kImageUrl);
      expect(requests, hasLength(1));
      expectImageRequest(requests.single);
      // VIN 只出现在 query data 中，不出现在路径。
      expect(requests.single.url.path.contains(kVin), isFalse);
      expect(requests.single.url.toString().contains(kVin), isTrue);
    });

    test('成功码宽容：resultCode=0 / code=200 / 无 code 均接受；data.url 两端空白被 trim', () async {
      for (final body in <Map<String, dynamic>>[
        <String, dynamic>{
          'resultCode': 0,
          'data': <String, dynamic>{'url': '  $kImageUrl  '},
        },
        <String, dynamic>{
          'code': 200,
          'data': <String, dynamic>{'url': kImageUrl},
        },
        <String, dynamic>{
          'resultMsg': 'success',
          'data': <String, dynamic>{'url': kImageUrl},
        },
      ]) {
        var calls = 0;
        final mock = MockClient((request) async {
          calls++;
          return jsonResponse(body);
        });
        final client = makeClient(mock);
        final url =
            await client.fetchVehicleImageResource(testSession(), kVin);
        expect(url, kImageUrl, reason: '$body');
        expect(calls, 1, reason: '$body');
      }
    });

    test('http 链接也可返回（仅拒绝非 http/https / 相对路径）；32 位 hash 与签名参数保持原样', () async {
      const httpUrl =
          'http://oss.example.invalid/carbody-img/0123456789abcdef0123456789abcdef.zip?Signature=abc';
      final mock = MockClient((request) async {
        return jsonResponse(<String, dynamic>{
          'resultCode': 0,
          'data': <String, dynamic>{'url': httpUrl},
        });
      });
      final client = makeClient(mock);
      final url = await client.fetchVehicleImageResource(testSession(), kVin);
      expect(url, httpUrl);
      expect(url, contains('0123456789abcdef0123456789abcdef'));
      expect(url, contains('Signature=abc'));
    });

    test('缺失 data.url：抛 protocol(image_url_missing)，不返回空串', () async {
      final bodies = <Map<String, dynamic>>[
        <String, dynamic>{'resultCode': 0, 'data': <String, dynamic>{}},
        <String, dynamic>{'resultCode': 0, 'data': null},
        <String, dynamic>{
          'resultCode': 0,
          'data': <String, dynamic>{'url': '   '},
        },
        <String, dynamic>{
          'resultCode': 0,
          'data': <String, dynamic>{'url': null},
        },
        <String, dynamic>{'resultCode': 0, 'data': <dynamic>[]},
        <String, dynamic>{'resultCode': 0},
      ];
      for (final body in bodies) {
        var calls = 0;
        final mock = MockClient((request) async {
          calls++;
          return jsonResponse(body);
        });
        final client = makeClient(mock);
        await expectLater(
          client.fetchVehicleImageResource(testSession(), kVin),
          throwsA(
            isA<MgApiException>()
                .having((e) => e.kind, 'kind', MgErrorKind.protocol)
                .having((e) => e.code, 'code', 'image_url_missing')
                .having((e) => e.httpStatus, 'httpStatus', 200)
                .having((e) => e.userMessage, 'userMessage', contains('url')),
          ),
          reason: '$body',
        );
        expect(calls, 1);
      }
    });

    test('非法 URL：非 http/https 或非绝对地址 → protocol(image_url_invalid)', () async {
      final badUrls = <String>[
        'javascript:alert(1)',
        'ftp://oss.example.invalid/a.zip',
        '/carbody-img/relative.zip',
        'not a url',
        'https://',
        'data:text/plain;base64,AAAA',
      ];
      for (final bad in badUrls) {
        final mock = MockClient((request) async {
          return jsonResponse(<String, dynamic>{
            'resultCode': 0,
            'data': <String, dynamic>{'url': bad},
          });
        });
        final client = makeClient(mock);
        await expectLater(
          client.fetchVehicleImageResource(testSession(), kVin),
          throwsA(
            isA<MgApiException>()
                .having((e) => e.kind, 'kind', MgErrorKind.protocol)
                .having((e) => e.code, 'code', 'image_url_invalid')
                .having((e) => e.httpStatus, 'httpStatus', 200),
          ),
          reason: bad,
        );
      }
    });

    test('业务失败（err_resp 14751）：business，保留脱敏后的上游文案；不重试', () async {
      var calls = 0;
      final mock = MockClient((request) async {
        calls++;
        return jsonResponse(<String, dynamic>{
          'err_resp': <String, dynamic>{
            'code': '14751',
            'msg': '你无权使用车辆，请咨询车主或联系客服；车辆 $kVin 手机 $kPhone 无资源权限',
          },
        });
      });
      final client = makeClient(mock);
      await expectLater(
        client.fetchVehicleImageResource(testSession(), kVin),
        throwsA(
          isA<MgApiException>()
              .having((e) => e.kind, 'kind', MgErrorKind.business)
              .having((e) => e.code, 'code', '14751')
              .having((e) => e.httpStatus, 'httpStatus', 200)
              .having((e) => e.userMessage, 'userMessage', contains('你无权使用车辆'))
              .having(
                (e) => e.userMessage,
                'userMessage redacted',
                allOf(
                  contains(maskVin(kVin)),
                  contains(maskPhone(kPhone)),
                  isNot(contains(kVin)),
                  isNot(contains(kPhone)),
                ),
              ),
        ),
      );
      expect(calls, 1);
    });

    test('业务登录失效 14101：auth，且不会自动刷新/重试或发起额外请求', () async {
      final requests = <http.Request>[];
      final mock = MockClient((request) async {
        requests.add(request);
        return jsonResponse(<String, dynamic>{
          'err_resp': <String, dynamic>{
            'code': '14101',
            'msg': '账号已失效，请重新登录',
          },
        });
      });
      final client = makeClient(mock);
      await expectLater(
        client.fetchVehicleImageResource(testSession(), kVin),
        throwsA(
          isA<MgApiException>()
              .having((e) => e.kind, 'kind', MgErrorKind.auth)
              .having((e) => e.code, 'code', '14101')
              .having((e) => e.userMessage, 'userMessage', '登录已失效，请重新登录'),
        ),
      );
      expect(requests, hasLength(1));
      expect(requests.single.url.path, kImagePath);
      expect(
        requests.any((r) => r.url.path.contains('getOutSideServiceToken')),
        isFalse,
      );
    });

    test('HTTP 401 → auth（不重试）；HTTP 500 → protocol', () async {
      var calls401 = 0;
      final mock401 = MockClient((request) async {
        calls401++;
        return jsonResponse(<String, dynamic>{'msg': '未授权'}, status: 401);
      });
      final client401 = makeClient(mock401);
      await expectLater(
        client401.fetchVehicleImageResource(testSession(), kVin),
        throwsA(
          isA<MgApiException>()
              .having((e) => e.kind, 'kind', MgErrorKind.auth)
              .having((e) => e.code, 'code', '401')
              .having((e) => e.httpStatus, 'httpStatus', 401),
        ),
      );
      expect(calls401, 1);

      var calls500 = 0;
      final mock500 = MockClient((request) async {
        calls500++;
        return jsonResponse(<String, dynamic>{'msg': '上游异常'}, status: 500);
      });
      final client500 = makeClient(mock500);
      await expectLater(
        client500.fetchVehicleImageResource(testSession(), kVin),
        throwsA(
          isA<MgApiException>()
              .having((e) => e.kind, 'kind', MgErrorKind.protocol)
              .having((e) => e.code, 'code', '500')
              .having((e) => e.httpStatus, 'httpStatus', 500),
        ),
      );
      expect(calls500, 1);
    });

    test('缺少 swapToken：本地抛 auth(legacy_token_missing)，不发任何请求', () async {
      var calls = 0;
      final mock = MockClient((request) async {
        calls++;
        return jsonResponse(<String, dynamic>{
          'resultCode': 0,
          'data': <String, dynamic>{'url': kImageUrl},
        });
      });
      final client = makeClient(mock);
      await expectLater(
        client.fetchVehicleImageResource(
          testSession(swapToken: null),
          kVin,
        ),
        throwsA(
          isA<MgApiException>()
              .having((e) => e.kind, 'kind', MgErrorKind.auth)
              .having((e) => e.code, 'code', 'legacy_token_missing')
              .having((e) => e.userMessage, 'userMessage', contains('swapToken')),
        ),
      );
      expect(calls, 0);
    });

    test('空 VIN：本地抛 protocol，不发任何请求', () async {
      var calls = 0;
      final mock = MockClient((request) async {
        calls++;
        return jsonResponse(<String, dynamic>{
          'resultCode': 0,
          'data': <String, dynamic>{'url': kImageUrl},
        });
      });
      final client = makeClient(mock);
      await expectLater(
        client.fetchVehicleImageResource(testSession(), '   '),
        throwsA(
          isA<MgApiException>().having((e) => e.kind, 'kind', MgErrorKind.protocol),
        ),
      );
      expect(calls, 0);
    });

    test('缺少/空白 saicUserId：仍发送 token 头，但不发送空 userid 头', () async {
      for (final saic in <String?>[null, '   ']) {
        final requests = <http.Request>[];
        final mock = MockClient((request) async {
          requests.add(request);
          return jsonResponse(<String, dynamic>{
            'resultCode': 0,
            'data': <String, dynamic>{'url': kImageUrl},
          });
        });
        final client = makeClient(mock);
        final url = await client.fetchVehicleImageResource(
          testSession(saicUserId: saic),
          kVin,
        );
        expect(url, kImageUrl);
        expect(requests, hasLength(1), reason: 'saicUserId=$saic');
        final request = requests.single;
        expect(request.method, 'GET');
        expect(request.url.path, kImagePath);
        expect(header(request, 'token'), kSwapToken);
        expect(header(request, 'userid'), isNull, reason: 'saicUserId=$saic');
        expect(header(request, 'sign'), isNull);
      }
    });

    test('日志脱敏：只记录路径，不记录 query/token/VIN/车图 URL', () async {
      final logs = <String>[];
      final mock = MockClient((request) async {
        return jsonResponse(<String, dynamic>{
          'resultCode': 0,
          'data': <String, dynamic>{'url': kImageUrl},
        });
      });
      final client = makeClient(mock, logger: logs.add);
      final url = await client.fetchVehicleImageResource(testSession(), kVin);
      expect(url, kImageUrl);
      expect(logs, isNotEmpty);
      final text = logs.join('\n');
      expect(text, contains('GET $kImagePath -> HTTP 200'));
      for (final secret in <String>[
        kSwapToken,
        kSaicUserId,
        kLoginToken,
        kZoneToken,
        kVin,
        kImageUrl,
        '0123456789abcdef0123456789abcdef',
        'data=',
        'Signature',
      ]) {
        expect(text.contains(secret), isFalse, reason: '日志泄露：$secret');
      }
    });

    test('网络异常 → network；异常提示不泄露 token/URL；只请求一次', () async {
      var calls = 0;
      final mock = MockClient((request) async {
        calls++;
        throw http.ClientException('Connection refused');
      });
      final client = makeClient(mock);
      try {
        await client.fetchVehicleImageResource(testSession(), kVin);
        fail('should throw MgApiException');
      } on MgApiException catch (e) {
        expect(e.kind, MgErrorKind.network);
        expect(e.httpStatus, isNull);
        expect(e.userMessage, contains('网络'));
        expect(e.toString(), isNot(contains(kSwapToken)));
        expect(e.toString(), isNot(contains(kVin)));
        expect(e.toString(), isNot(contains(kImageUrl)));
      }
      expect(calls, 1);
    });

    test('不使用 / 不污染 Zone 上下文；session 无需 zoneAccessToken 也能请求（只用 swapToken+saicUserId）', () async {
      final requests = <http.Request>[];
      final mock = MockClient((request) async {
        requests.add(request);
        return jsonResponse(<String, dynamic>{
          'resultCode': 0,
          'data': <String, dynamic>{'url': kImageUrl},
        });
      });
      final client = makeClient(mock);
      final session = MgSession(
        loginToken: kLoginToken,
        userId: kUserId,
        phoneMasked: '138****0707',
        swapToken: kSwapToken,
        saicUserId: kSaicUserId,
        // 故意不提供 zoneAccessToken / zoneUserId。
      );
      final url = await client.fetchVehicleImageResource(session, kVin);
      expect(url, kImageUrl);
      expect(requests, hasLength(1));
      expectImageRequest(requests.single);
    });
  });
}
