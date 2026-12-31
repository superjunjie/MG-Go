import 'dart:convert';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:mg_go/services/mg/mg_client.dart';
import 'package:mg_go/services/mg/mg_session.dart';
import 'package:mg_go/services/mg/mg_signer.dart';
import 'package:mg_go/services/mg/zone_config.dart';

/// 测试统一使用的演示常量（全部为假数据，不含任何真实账号/VIN/令牌）。
const String kDeviceId = '0123456789abcdef0123456789abcdef';
const String kVin = 'LSJDEM07A0A000001';
const String kVin2 = 'LSJDEM07A0A000002';
const String kLoginToken = 'login-token-demo';
const String kSwapToken = 'swap-token-demo';
const String kSaicUserId = '20000000000002';
const String kZoneToken = 'zone-token-demo';
const String kZoneUserId = '30000000000003';
const String kUserId = '10000000000001';
const String kPhone = '13800000707';
const String kPassword = 'demo-pass';
const String kNickname = '演示车主';
const String kPt = '2026-12-30T17:50:00';

/// 固定测试时钟（本地时间 2026-12-30 17:50:00）。
DateTime testNow() => DateTime(2026, 12, 30, 17, 50, 0);

/// 显式构造 MG Live 配置，避免测试受外部 `--dart-define` 覆盖影响。
final ZoneConfig testLiveConfig = ZoneConfig.resolve(
  presetName: 'mg_live',
  appKey: MgZonePresets.mgLive.appKey,
  appSecret: MgZonePresets.mgLive.appSecret,
  tokenStyle: 'bearer',
);

/// 显式构造 MG_APP 配置（备选常量）。
final ZoneConfig testAppConfig = ZoneConfig.resolve(
  presetName: 'mg_app',
  appKey: MgZonePresets.mgApp.appKey,
  appSecret: MgZonePresets.mgApp.appSecret,
  tokenStyle: 'bearer',
);

MgClient makeClient(
  http.Client client, {
  Duration timeout = const Duration(seconds: 20),
  DateTime Function()? clock,
  ZoneConfig? zoneConfig,
  String deviceId = kDeviceId,
  void Function(String)? logger,
  Random? random,
  MgLoginPayloadBuilder? loginPayloadBuilder,
}) =>
    MgClient(
      httpClient: client,
      timeout: timeout,
      deviceId: deviceId,
      clock: clock ?? testNow,
      zoneConfig: zoneConfig ?? testLiveConfig,
      random: random ?? Random(7),
      logger: logger,
      loginPayloadBuilder: loginPayloadBuilder,
    );

MgSession testSession({
  String? loginToken = kLoginToken,
  String? zoneToken = kZoneToken,
  String? swapToken = kSwapToken,
  String? saicUserId = kSaicUserId,
}) =>
    MgSession(
      loginToken: loginToken ?? '',
      userId: kUserId,
      phoneMasked: '138****0707',
      swapToken: swapToken,
      saicUserId: saicUserId,
      zoneAccessToken: zoneToken,
      zoneUserId: kZoneUserId,
      nickname: kNickname,
    );

http.Response jsonResponse(Object body, {int status = 200}) =>
    http.Response.bytes(
      utf8.encode(jsonEncode(body)),
      status,
      headers: const <String, String>{
        'content-type': 'application/json; charset=utf-8',
      },
    );

http.Response textResponse(String body, {int status = 200}) => http.Response(
      body,
      status,
      headers: const <String, String>{
        'content-type': 'application/json; charset=utf-8',
      },
    );

/// 大小写不敏感读取请求头（不同平台/包实现的头名大小写可能不同）。
String? header(http.BaseRequest request, String name) {
  final target = name.toLowerCase();
  for (final entry in request.headers.entries) {
    if (entry.key.toLowerCase() == target) return entry.value;
  }
  return null;
}

/// 解析 Banma 表单体 `data=<urlencoded JSON>` 的原始 JSON 字符串。
String formDataText(http.Request request) {
  final params = Uri.splitQueryString(request.body);
  expect(params.keys, contains('data'), reason: 'form body should be data=...');
  return params['data']!;
}

/// 解析 Banma 表单体里的 JSON 对象。
Map<String, dynamic> decodeFormPayload(http.Request request) {
  final decoded = jsonDecode(formDataText(request));
  expect(decoded, isA<Map<String, dynamic>>());
  return decoded as Map<String, dynamic>;
}

/// 断言 Banma 请求的签名、时间戳与公共头（重算签名对照）。
void expectBanmaSigned(
  http.Request request,
  String relativePath, {
  DateTime? now,
}) {
  expect(request.method, 'POST');
  final ts = header(request, 'timestamp');
  expect(ts, isNotNull, reason: 'missing timestamp header');
  expect(ts, (now ?? testNow()).millisecondsSinceEpoch.toString());
  expect(header(request, 'app-type'), 'mgapp');
  expect(header(request, 'brandCode'), '2');
  expect(header(request, 'appId'), 'MG');
  expect(header(request, 'content-type'), contains('application/x-www-form-urlencoded'));
  final dataText = formDataText(request);
  expect(
    header(request, 'sign'),
    BanmaSigner.sign(path: relativePath, timestamp: ts!, data: dataText),
    reason: 'Banma sign mismatch for $relativePath',
  );
}

/// 断言 Zone 请求签名/头（使用抓包到的 timestamp/nonce 重算 x-sign）。
void expectZoneSigned(
  http.Request request, {
  String? token,
  ZoneConfig? config,
  DateTime? now,
}) {
  final cfg = config ?? testLiveConfig;
  final ts = header(request, 'x-timestamp');
  expect(ts, isNotNull, reason: 'missing x-timestamp');
  expect(ts, (now ?? testNow()).millisecondsSinceEpoch.toString());
  final nonce = header(request, 'x-nonce');
  expect(nonce, isNotNull, reason: 'missing x-nonce');
  expect(nonce!.startsWith(ts!), isTrue, reason: 'nonce must start with timestamp');
  expect(nonce.length, ts.length + cfg.preset.nonceRandomLength);
  expect(
    RegExp(r'^[a-z0-9]+$').hasMatch(nonce.substring(ts.length)),
    isTrue,
    reason: 'nonce suffix should be lowercase alnum: $nonce',
  );
  expect(header(request, 'x-appKey'), cfg.appKey);
  final sign = header(request, 'x-sign');
  expect(sign, isNotNull, reason: 'missing x-sign');
  expect(
    sign,
    ZoneSigner.sign(
      nonce: nonce,
      timestamp: ts,
      method: request.method,
      path: request.url.path,
      appKey: cfg.appKey,
      appSecret: cfg.appSecret,
    ),
    reason: 'Zone sign mismatch for ${request.method} ${request.url.path}',
  );
  expect(ZoneSigner.isWellFormedSignature(sign!), isTrue);
  expect(header(request, 'x-token'), cfg.authorizeToken(token ?? kZoneToken));
  expect(header(request, 'x-v'), '4.0.0');
  expect(header(request, 't-devicetype'), '2');
  expect(header(request, 't-devicename'), '1');
  expect(header(request, 'x-source'), 'app');
  expect(header(request, 'content-type'), 'application/json; charset=UTF-8');
}

/// 生成一个结构合法的假 JWT（仅用于测试 exp 解析；非真实令牌）。
String fakeJwt(Map<String, dynamic> payload) {
  String enc(Object value) =>
      base64Url.encode(utf8.encode(jsonEncode(value))).replaceAll('=', '');
  return '${enc(<String, dynamic>{'alg': 'none', 'typ': 'JWT'})}.'
      '${enc(payload)}.test-signature';
}
