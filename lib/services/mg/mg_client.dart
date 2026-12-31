import 'dart:async';
import 'dart:convert';
import 'dart:io'
    show HandshakeException, HttpException, SocketException;
import 'dart:math';

import 'package:http/http.dart' as http;

import '../../core/privacy.dart' show redactForLog;
import '../../models/vehicle.dart';
import 'mg_exception.dart';
import 'mg_session.dart';
import 'mg_signer.dart';
import 'zone_config.dart';

/// 登录请求体构造器：默认使用 [MgClient.defaultLoginPayload]。
///
/// 若真机发现 `loginV2` 字段名/加密方式与默认假设不符，可在构造 [MgClient] 时注入
/// 自定义构造器，而无需改动协议层其余部分（见 docs/PROTOCOL.md「未验证」）。
typedef MgLoginPayloadBuilder = Map<String, dynamic> Function(
  String phone,
  String password,
  String deviceId,
);

/// MG07 只读协议客户端。
///
/// 只实现只读接口：登录、令牌交换、车辆列表、车况、官方车图资源、六个能耗/驾驶/充电聚合接口。
/// **不包含任何写/控车接口**（门锁、空调、车窗、寻车、数字钥匙、充电控制等）。
///
/// 约定：
/// - 仅 HTTPS；HTTP 超时默认 20s；不关闭/绕过证书校验。
/// - 登录只尝试一次，不自动重试；失败抛 [MgApiException]。
/// - Zone/能耗接口遇到 401/登录失效时，刷新 Zone 令牌一次并重试该请求一次；
///   刷新失败或重试仍失效抛 auth 错误。登录与令牌交换本身不重试。
/// - 所有返回 `Map` 的方法返回**完整上游 envelope**（`{code, data}` 等），由 normalizer 解包。
/// - 不打印密码/token/x-sign/VIN 原文；可选 [logger] 收到的日志均经过 `redactForLog`。
class MgClient {
  factory MgClient({
    http.Client? httpClient,
    Duration timeout = const Duration(seconds: 20),
    String? deviceId,
    DateTime Function()? clock,
    ZoneConfig? zoneConfig,
    Random? random,
    void Function(String message)? logger,
    MgLoginPayloadBuilder? loginPayloadBuilder,
  }) {
    final rng = random ?? Random.secure();
    final resolvedDeviceId = (deviceId != null && deviceId.trim().isNotEmpty)
        ? deviceId.trim()
        : _generateDeviceId(rng);
    return MgClient._(
      httpClient: httpClient ?? http.Client(),
      timeout: timeout,
      clock: clock ?? DateTime.now,
      zoneConfig: zoneConfig ?? ZoneConfig.resolve(),
      rng: rng,
      logger: logger,
      loginPayloadBuilder: loginPayloadBuilder ?? defaultLoginPayload,
      deviceId: resolvedDeviceId,
    );
  }

  MgClient._({
    required http.Client httpClient,
    required Duration timeout,
    required DateTime Function() clock,
    required ZoneConfig zoneConfig,
    required Random rng,
    required void Function(String message)? logger,
    required MgLoginPayloadBuilder loginPayloadBuilder,
    required String deviceId,
  })  : _http = httpClient,
        _timeout = timeout,
        _clock = clock,
        _zoneConfig = zoneConfig,
        _rng = rng,
        _logger = logger,
        _loginPayloadBuilder = loginPayloadBuilder,
        _deviceId = deviceId;

  final http.Client _http;
  final Duration _timeout;
  final DateTime Function() _clock;
  final ZoneConfig _zoneConfig;
  final Random _rng;
  final void Function(String message)? _logger;
  final MgLoginPayloadBuilder _loginPayloadBuilder;
  final String _deviceId;

  MgSession? _currentSession;

  /// 最近一次登录/刷新后的会话（含自动刷新后的 Zone 令牌）。
  ///
  /// 调用方持有的旧 [MgSession] 仍可用于后续请求：客户端内部会优先采用同一账号
  /// (`loginToken` + `userId`) 的已刷新会话；持久化时建议读取此值。
  MgSession? get currentSession => _currentSession;

  /// 当前设备标识（32 位小写十六进制）。
  String get deviceId => _deviceId;

  /// 当前生效的 Zone 配置（appKey/appSecret 不在日志/界面展示）。
  ZoneConfig get zoneConfig => _zoneConfig;

  /// 默认 `loginV2` 请求体。
  ///
  /// 2026-12-30 受控诊断（明显虚构手机号）确认：
  /// - 旧默认字段 `mobilePhone` → 上游 `14034 手机号为空`；
  /// - 改用 `mobile` → 上游 `14030 该手机号未注册`，说明账号字段被识别；
  /// - 令牌交换对 dummy token 返回 `14101 账号已失效`，payload 结构可用。
  ///
  /// 因此账号字段固定为 `mobile`。密码字段按公开登录资料与交接说明使用
  /// `password`；`nonce` 由客户端追加。其余字段仍可能有版本差异，可用
  /// [MgLoginPayloadBuilder] 覆盖（见 docs/PROTOCOL.md）。
  static Map<String, dynamic> defaultLoginPayload(
    String phone,
    String password,
    String deviceId,
  ) =>
      <String, dynamic>{
        'mobile': phone,
        'password': password,
        'brandCode': BanmaConfig.brandCode,
        'appType': BanmaConfig.appId,
        'deviceId': deviceId,
        'platformType': 'android',
        'appVersion': BanmaConfig.versionCode,
      };

  // =========================================================================
  // 登录 / 令牌交换（Banma）
  // =========================================================================

  /// 登录：`loginV2` → `getOutSideServiceToken` → 返回含 `zoneAccessToken` 的会话。
  ///
  /// 严格只尝试一次，不做任何重试；失败抛 [MgApiException]。
  Future<MgSession> login({
    required String phone,
    required String password,
  }) async {
    // 新登录尝试先清掉旧会话缓存，避免失败后误用上一账号的令牌。
    _currentSession = null;
    final normalizedPhone = phone.trim();
    if (normalizedPhone.isEmpty || password.isEmpty) {
      throw const MgApiException(
        kind: MgErrorKind.protocol,
        userMessage: '请输入手机号和密码',
      );
    }

    // 1) 账号密码登录（Banma 签名 + 表单 data=JSON）。
    final loginPayload = <String, dynamic>{
      ..._loginPayloadBuilder(normalizedPhone, password, _deviceId),
      'nonce': BanmaSigner.makeNonce(random: _rng),
    };
    final loginEnvelope = await _banmaPost(
      host: MgHosts.banmaApi,
      relativePath: MgApiPaths.loginV2,
      payload: loginPayload,
      loginRequest: true,
    );
    _assertBanmaSuccess(loginEnvelope, context: '登录');
    final loginFields = _parseLoginEnvelope(
      loginEnvelope,
      inputPhone: normalizedPhone,
    );
    if (loginFields.token.isEmpty) {
      throw const MgApiException(
        kind: MgErrorKind.protocol,
        code: 'login_token_missing',
        httpStatus: 200,
        userMessage: '登录响应缺少令牌，请稍后重试或更新应用',
      );
    }

    // 2) 换取 swapToken / saicUserId / Zone 令牌。
    final exchangeEnvelope = await _requestOutsideServiceToken(loginFields.token);
    _assertBanmaSuccess(exchangeEnvelope, context: '令牌交换');
    final exchangeFields = _parseExchangeEnvelope(exchangeEnvelope);

    final userId = loginFields.userId.isNotEmpty
        ? loginFields.userId
        : exchangeFields.userId;
    if (userId.isEmpty) {
      throw const MgApiException(
        kind: MgErrorKind.protocol,
        code: 'user_id_missing',
        httpStatus: 200,
        userMessage: '登录响应缺少用户标识，请稍后重试或更新应用',
      );
    }
    if (exchangeFields.zoneAccessToken.isEmpty) {
      throw const MgApiException(
        kind: MgErrorKind.protocol,
        code: 'zone_token_missing',
        httpStatus: 200,
        userMessage: '服务令牌交换未返回 Zone 令牌，请稍后重试或更新应用',
      );
    }

    final session = MgSession(
      loginToken: loginFields.token,
      userId: userId,
      phoneMasked: MgSession.maskPhone(
        loginFields.phone.isNotEmpty ? loginFields.phone : normalizedPhone,
      ),
      swapToken: _nonEmpty(exchangeFields.swapToken),
      saicUserId: _nonEmpty(exchangeFields.saicUserId),
      zoneAccessToken: _nonEmpty(exchangeFields.zoneAccessToken),
      zoneUserId: _nonEmpty(exchangeFields.zoneUserId),
      nickname: _nonEmpty(loginFields.nickname),
      expiresAt: loginFields.expiresAt ?? exchangeFields.expiresAt,
    );
    _currentSession = session;
    return session;
  }

  /// 重新换取 Zone 令牌（尽力实现）。
  ///
  /// 网页 POC 没有刷新流程；这里复用 `getOutSideServiceToken`：用会话里的
  /// `loginToken` 再交换一次，保留原有账号信息并更新 swap/zone 令牌。
  /// - 网络错误/超时按原类型抛出；
  /// - 上游业务失败、401 或未返回 Zone 令牌统一抛 [MgErrorKind.auth]；
  /// - 不会递归重试。
  Future<MgSession> refreshZoneToken(MgSession session) async {
    try {
      return await _refreshZoneTokenInternal(session);
    } on MgApiException catch (e) {
      if (e.kind == MgErrorKind.network ||
          e.kind == MgErrorKind.timeout ||
          e.kind == MgErrorKind.unknown) {
        rethrow;
      }
      throw MgApiException(
        kind: MgErrorKind.auth,
        code: e.code ?? 'refresh_failed',
        httpStatus: e.httpStatus,
        userMessage: '登录已失效，请重新登录',
        cause: e,
      );
    }
  }

  Future<Map<String, dynamic>> _requestOutsideServiceToken(
    String loginToken,
  ) {
    final payload = <String, dynamic>{
      'types': const <int>[1, 2],
      'deviceId': _deviceId,
      'token': loginToken,
      'brandCode': BanmaConfig.brandCode,
      'nonce': BanmaSigner.makeNonce(random: _rng),
    };
    return _banmaPost(
      host: MgHosts.banmaApi,
      relativePath: MgApiPaths.outsideServiceToken,
      payload: payload,
    );
  }

  Future<MgSession> _refreshZoneTokenInternal(MgSession session) async {
    final loginToken = session.loginToken.trim();
    if (loginToken.isEmpty) {
      throw const MgApiException(
        kind: MgErrorKind.auth,
        code: 'login_token_missing',
        userMessage: '登录已失效，请重新登录',
      );
    }
    final envelope = await _requestOutsideServiceToken(loginToken);
    _assertBanmaSuccess(envelope, context: '令牌交换');
    final fields = _parseExchangeEnvelope(envelope);
    if (fields.zoneAccessToken.isEmpty) {
      throw const MgApiException(
        kind: MgErrorKind.protocol,
        code: 'zone_token_missing',
        httpStatus: 200,
        userMessage: '服务令牌交换未返回 Zone 令牌，请重新登录',
      );
    }
    final updated = MgSession(
      loginToken: session.loginToken,
      userId: session.userId.isNotEmpty ? session.userId : fields.userId,
      phoneMasked: session.phoneMasked,
      swapToken: _nonEmpty(fields.swapToken) ?? _nonEmpty(session.swapToken),
      saicUserId:
          _nonEmpty(fields.saicUserId) ?? _nonEmpty(session.saicUserId),
      zoneAccessToken: _nonEmpty(fields.zoneAccessToken),
      zoneUserId: _nonEmpty(fields.zoneUserId) ?? _nonEmpty(session.zoneUserId),
      nickname: session.nickname,
      expiresAt: fields.expiresAt ?? session.expiresAt,
    );
    _currentSession = updated;
    return updated;
  }

  /// 自动刷新失败时统一转成 auth（原请求已 401，登录态不可用）。
  Future<MgSession> _refreshForRetry(MgSession session) async {
    try {
      return await _refreshZoneTokenInternal(session);
    } on MgApiException catch (e) {
      throw MgApiException(
        kind: MgErrorKind.auth,
        code: e.code ?? 'refresh_failed',
        httpStatus: e.httpStatus,
        userMessage: '登录已失效，请重新登录',
        cause: e,
      );
    } catch (e) {
      throw MgApiException(
        kind: MgErrorKind.auth,
        code: 'refresh_failed',
        userMessage: '登录已失效，请重新登录',
        cause: e,
      );
    }
  }

  // =========================================================================
  // 车辆 / 车况
  // =========================================================================

  /// 车辆列表：先查旧版 `findBoundVehicleList`（可能为空），为空或失败时回退
  /// Zone `currentVehicle`。旧版非空时直接返回旧版车辆；Zone 结果只取 Zone 数据。
  ///
  /// 旧版请求遇到 401 时最多刷新一次再试；Zone 回退复用同一刷新结果/预算。
  Future<List<Vehicle>> fetchVehicles(MgSession session) async {
    var effective = _effectiveSession(session);
    var refreshed = false;

    if ((effective.swapToken ?? '').trim().isNotEmpty) {
      for (var attempt = 0; attempt < 2; attempt++) {
        try {
          final legacyEnvelope = await _legacyFindBoundVehicles(effective);
          final legacyVehicles = _parseVehicles(legacyEnvelope, fromZone: false);
          if (legacyVehicles.isNotEmpty) return legacyVehicles;
          // 旧版返回空列表：走 Zone。
          break;
        } on MgApiException catch (e) {
          if (e.kind == MgErrorKind.auth &&
              !refreshed &&
              effective.loginToken.trim().isNotEmpty) {
            refreshed = true;
            try {
              effective = await _refreshForRetry(effective);
              continue;
            } on MgApiException {
              // 刷新失败：继续尝试 Zone（若仍 401 会抛 auth）。
              break;
            }
          }
          _log('legacy vehicles failed: ${e.kind.name}/${e.code ?? '-'}');
          break;
        }
      }
    }

    final zoneEnvelope = await _zoneRequest(
      effective,
      method: 'POST',
      path: MgApiPaths.currentVehicle,
      richHeaders: true,
      allowRefresh: !refreshed,
    );
    return _parseVehicles(zoneEnvelope, fromZone: true);
  }

  /// 新版 Zone 车况：`POST /biz/cvl/digitalMapping/queryMappingData`，body `{"vin": ...}`。
  /// 返回完整 envelope Map。
  Future<Map<String, dynamic>> fetchVehicleStatus(
    MgSession session,
    String vin,
  ) async {
    final normalizedVin = _requireVin(vin);
    return _zoneRequest(
      session,
      method: 'POST',
      path: MgApiPaths.vehicleStatus,
      jsonBody: <String, dynamic>{'vin': normalizedVin},
      richHeaders: true,
      vinHeader: normalizedVin,
    );
  }

  Future<Map<String, dynamic>> _legacyFindBoundVehicles(
    MgSession session,
  ) async {
    final envelope = await _banmaPost(
      host: MgHosts.legacyMp,
      relativePath: MgApiPaths.findBoundVehicleList,
      payload: <String, dynamic>{
        'nonce': BanmaSigner.makeNonce(random: _rng),
      },
      authToken: session.swapToken,
      legacyUserId: session.saicUserId,
    );
    _assertBanmaSuccess(envelope, context: '车辆列表');
    return envelope;
  }

  /// 官方车图资源包（只读）：旧版 mp
  /// `GET /app-mp/vehicle/2.0/getImgResourceByVinWithOstype?data=...`。
  ///
  /// 认证使用 `swapToken`（`token` 头）与 `saicUserId`（`userid` 头）；query `data` 为
  /// `{vin, ostype:"IOS", appVersion:"2.0", appId:"MG", timestamp, token}` 的 URL 编码 JSON。
  /// 解析 `data.url` 并返回（通常为 OSS 上的 `carbody-img/<hash>.zip` 链接）。
  ///
  /// 约定（参考公开 morelive `LiveAPIClient.vehicleImageResource` / `send`）：
  /// - 旧版 mp GET **不带 `sign` 头**（旧版 mp 的 sign 非强制）；使用 `LegacyMpConfig` 的
  ///   iOS 客户端头（`versionCode: 2.2.9` / `os: iOS` / `osVersion: 18.0` / `Model: ehs`）；
  /// - 不自动重试、不自动刷新令牌；HTTP 401 或业务码 14101 等登录失效抛
  ///   [MgErrorKind.auth]（调用方需重新登录/刷新令牌后再试）；
  /// - 仅接受 `http`/`https` 绝对 URL；缺失或非法 URL 抛 [MgErrorKind.protocol]；
  /// - 不记录 query / token / URL / VIN 原文；日志只输出请求路径。
  Future<String> fetchVehicleImageResource(
    MgSession session,
    String vin,
  ) async {
    final effective = _effectiveSession(session);
    final normalizedVin = _requireVin(vin);
    final swapToken = (effective.swapToken ?? '').trim();
    if (swapToken.isEmpty) {
      throw const MgApiException(
        kind: MgErrorKind.auth,
        code: 'legacy_token_missing',
        userMessage: '缺少旧版服务令牌（swapToken），请重新登录',
      );
    }
    final saicUserId = (effective.saicUserId ?? '').trim();
    final timestamp = _timestamp();
    final payload = <String, dynamic>{
      'vin': normalizedVin,
      'ostype': LegacyMpConfig.imageOstype,
      'appVersion': LegacyMpConfig.imageAppVersion,
      'appId': LegacyMpConfig.appId,
      'timestamp': timestamp,
      'token': swapToken,
    };
    final dataJson = jsonEncode(payload);
    final path = '${MgApiPaths.appMpPrefix}/${MgApiPaths.vehicleImageResource}';
    final uri = Uri.parse(
      '${MgHosts.legacyMp}$path?data=${Uri.encodeComponent(dataJson)}',
    );
    _assertHttps(uri);
    final headers = <String, String>{
      'Content-Type': LegacyMpConfig.contentType,
      'Accept': LegacyMpConfig.accept,
      'token': swapToken,
      if (saicUserId.isNotEmpty) 'userid': saicUserId,
      'brandCode': LegacyMpConfig.brandCode,
      'appId': LegacyMpConfig.appId,
      'app-type': LegacyMpConfig.appType,
      'versionCode': LegacyMpConfig.versionCode,
      'channelID': LegacyMpConfig.channelId,
      'os': LegacyMpConfig.osName,
      'osVersion': LegacyMpConfig.osVersion,
      'Model': LegacyMpConfig.model,
      'Accept-Language': LegacyMpConfig.acceptLanguage,
      'timestamp': timestamp,
      'X-client-id': LegacyMpConfig.clientId,
      'Uuid': _deviceId,
      'User-Agent': LegacyMpConfig.userAgent,
    };
    final response = await _send(
      () => _http.get(uri, headers: headers),
      method: 'GET',
      path: uri.path,
    );
    final envelope = _decodeEnvelope(response);
    _assertBanmaSuccess(envelope, context: '车图资源');
    final data = envelope['data'];
    final url =
        data is Map ? _text(Map<String, dynamic>.from(data)['url']) : '';
    if (url.isEmpty) {
      throw const MgApiException(
        kind: MgErrorKind.protocol,
        code: 'image_url_missing',
        httpStatus: 200,
        userMessage: '车图资源响应缺少 url（data.url）',
      );
    }
    final parsed = Uri.tryParse(url);
    final scheme = parsed?.scheme.toLowerCase() ?? '';
    if (parsed == null ||
        (scheme != 'https' && scheme != 'http') ||
        parsed.host.isEmpty) {
      throw const MgApiException(
        kind: MgErrorKind.protocol,
        code: 'image_url_invalid',
        httpStatus: 200,
        userMessage: '车图资源 URL 格式异常（仅接受 http/https 链接），已停止使用',
      );
    }
    return url;
  }

  // =========================================================================
  // 能耗 / 驾驶 / 充电（只读聚合接口）
  // =========================================================================

  /// `GET /cid/dict-mode-config/find-config-By-function-code-vin/{code}/{vin}`。
  Future<Map<String, dynamic>> fetchEnergyConfig(
    MgSession session,
    String vin, {
    String code = 'NHSJ',
  }) async {
    final normalizedVin = _requireVin(vin);
    final normalizedCode = code.trim().isEmpty ? 'NHSJ' : code.trim();
    return _zoneRequest(
      session,
      method: 'GET',
      path: MgApiPaths.energyConfigPath(
        code: normalizedCode,
        vin: normalizedVin,
      ),
    );
  }

  /// `GET /cid/comprehensive-data/find-accumulate-data/{vin}`。
  Future<Map<String, dynamic>> fetchEnergyAccumulate(
    MgSession session,
    String vin,
  ) async {
    final normalizedVin = _requireVin(vin);
    return _zoneRequest(
      session,
      method: 'GET',
      path: MgApiPaths.energyAccumulatePath(vin: normalizedVin),
    );
  }

  /// `POST /cid/comprehensive-data/query`。
  ///
  /// [month] 可传 `YYYY-MM`（app 层约定）或 `YYYYMM`，请求体统一为 `mm: YYYYMM`；
  /// [pt] 传完整 `YYYY-MM-DDTHH:mm:ss`，非空时原样使用；为空时取 [clock] 本地时间。
  Future<Map<String, dynamic>> fetchEnergySummary(
    MgSession session,
    String vin, {
    required String month,
    required String pt,
  }) async {
    final normalizedVin = _requireVin(vin);
    return _zoneRequest(
      session,
      method: 'POST',
      path: MgApiPaths.energySummary,
      jsonBody: _energyBody(vin: normalizedVin, month: month, pt: pt),
    );
  }

  /// `POST /cid/comprehensive-data/find-energy-consumption`。
  Future<Map<String, dynamic>> fetchEnergyTrend(
    MgSession session,
    String vin, {
    required String month,
    required String pt,
  }) async {
    final normalizedVin = _requireVin(vin);
    return _zoneRequest(
      session,
      method: 'POST',
      path: MgApiPaths.energyTrend,
      jsonBody: _energyBody(vin: normalizedVin, month: month, pt: pt),
    );
  }

  /// `POST /cid/driving-behavior/find-performance`。
  ///
  /// 可选 `updateTime`、`isAiSmartDriving`（仅在显式传入时写入 body）与 `code`。
  Future<Map<String, dynamic>> fetchDrivingBehavior(
    MgSession session,
    String vin, {
    required String month,
    required String pt,
    String? updateTime,
    bool? isAiSmartDriving,
    String code = 'NHSJ',
  }) async {
    final normalizedVin = _requireVin(vin);
    return _zoneRequest(
      session,
      method: 'POST',
      path: MgApiPaths.drivingBehavior,
      jsonBody: _energyBody(
        vin: normalizedVin,
        month: month,
        pt: pt,
        code: code,
        updateTime: updateTime,
        isAiSmartDriving: isAiSmartDriving,
        includeAiSmartDriving: true,
      ),
    );
  }

  /// `POST /cid/charging-behavior-analysis/query`。
  ///
  /// 可选 `updateTime` 与 `code`；**绝不传 `isAiSmartDriving`**（README 明确要求）。
  Future<Map<String, dynamic>> fetchChargingBehavior(
    MgSession session,
    String vin, {
    required String month,
    required String pt,
    String? updateTime,
    String code = 'NHSJ',
  }) async {
    final normalizedVin = _requireVin(vin);
    return _zoneRequest(
      session,
      method: 'POST',
      path: MgApiPaths.chargingBehavior,
      jsonBody: _energyBody(
        vin: normalizedVin,
        month: month,
        pt: pt,
        code: code,
        updateTime: updateTime,
      ),
    );
  }

  Map<String, dynamic> _energyBody({
    required String vin,
    required String month,
    required String pt,
    String code = 'NHSJ',
    String? updateTime,
    bool? isAiSmartDriving,
    bool includeAiSmartDriving = false,
  }) {
    final body = <String, dynamic>{
      'vin': vin,
      'code': code.trim().isEmpty ? 'NHSJ' : code.trim(),
      'mm': _normalizeMonth(month),
      'pt': _resolvePt(pt),
    };
    if (updateTime != null && updateTime.trim().isNotEmpty) {
      body['updateTime'] = updateTime.trim();
    }
    if (includeAiSmartDriving && isAiSmartDriving != null) {
      body['isAiSmartDriving'] = isAiSmartDriving;
    }
    return body;
  }

  /// 释放底层 HTTP 连接。[close] 后该实例不应再使用。
  void close() {
    _http.close();
  }

  // =========================================================================
  // 内部：Zone 请求（签名、401 刷新一次、错误分类）
  // =========================================================================

  Future<Map<String, dynamic>> _zoneRequest(
    MgSession session, {
    required String method,
    required String path,
    Map<String, dynamic>? jsonBody,
    bool richHeaders = false,
    String? vinHeader,
    bool allowRefresh = true,
  }) async {
    var effective = _effectiveSession(session);
    var refreshed = false;
    while (true) {
      try {
        if (!effective.hasZoneToken) {
          throw const MgApiException(
            kind: MgErrorKind.auth,
            code: 'zone_token_missing',
            userMessage: '登录已失效，请重新登录',
          );
        }
        final normalizedMethod = method.toUpperCase();
        final timestamp = _timestamp();
        final nonce = ZoneSigner.makeNonce(
          timestamp,
          randomLength: _zoneConfig.nonceRandomLength,
          random: _rng,
        );
        final sign = ZoneSigner.sign(
          nonce: nonce,
          timestamp: timestamp,
          method: normalizedMethod,
          path: path,
          appKey: _zoneConfig.appKey,
          appSecret: _zoneConfig.appSecret,
        );
        final headers = _buildZoneHeaders(
          session: effective,
          path: path,
          timestamp: timestamp,
          nonce: nonce,
          sign: sign,
          rich: richHeaders,
          vin: vinHeader,
        );
        final uri = Uri.parse('${MgHosts.zone}$path');
        _assertHttps(uri);
        final bodyBytes =
            jsonBody == null ? null : utf8.encode(jsonEncode(jsonBody));
        final response = await _send(
          () => normalizedMethod == 'GET'
              ? _http.get(uri, headers: headers)
              : _http.post(uri, headers: headers, body: bodyBytes),
          method: normalizedMethod,
          path: path,
        );
        final envelope = _decodeEnvelope(response);
        _assertZoneSuccess(
          envelope,
          context: richHeaders ? 'Zone 接口' : '能耗接口',
        );
        return envelope;
      } on MgApiException catch (e) {
        if (e.kind == MgErrorKind.auth &&
            allowRefresh &&
            !refreshed &&
            effective.loginToken.trim().isNotEmpty) {
          refreshed = true;
          effective = await _refreshForRetry(effective);
          continue;
        }
        rethrow;
      }
    }
  }

  Map<String, String> _buildZoneHeaders({
    required MgSession session,
    required String path,
    required String timestamp,
    required String nonce,
    required String sign,
    required bool rich,
    String? vin,
  }) {
    final headers = <String, String>{
      'x-timestamp': timestamp,
      'x-nonce': nonce,
      'x-appKey': _zoneConfig.appKey,
      'x-sign': sign,
      'x-token': _zoneConfig.authorizeToken(session.zoneAccessToken),
      'x-v': ZoneHeaderValues.xVersion,
      't-devicetype': ZoneHeaderValues.deviceType,
      't-devicename': ZoneHeaderValues.deviceName,
      'x-source': ZoneHeaderValues.source,
      'Content-Type': MgContentTypes.jsonUtf8,
    };
    if (rich) {
      headers.addAll(<String, String>{
        't-brand': ZoneHeaderValues.brand,
        't-channel': ZoneHeaderValues.channel,
        't-tenantcode': ZoneHeaderValues.tenantCode,
        'sdk-version-name': ZoneHeaderValues.sdkVersionName,
        'sdk-version-code': ZoneHeaderValues.sdkVersionCode,
        't-usertype': ZoneHeaderValues.userType,
        't-osversion': ZoneHeaderValues.osVersion,
        't-deviceversion': ZoneHeaderValues.deviceVersion,
        't-devicescreen': ZoneHeaderValues.deviceScreen,
        't-platform': ZoneHeaderValues.platform,
        't-deviceid': _deviceId,
        'path': path,
        if (vin != null && vin.isNotEmpty) 'vin': vin,
      });
    }
    return headers;
  }

  /// 同一账号优先复用最近刷新后的会话，避免调用方仍持旧对象时反复刷新。
  MgSession _effectiveSession(MgSession session) {
    final cached = _currentSession;
    if (cached != null &&
        cached.loginToken == session.loginToken &&
        cached.userId == session.userId &&
        cached.hasZoneToken) {
      return cached;
    }
    return session;
  }

  // =========================================================================
  // 内部：Banma 请求
  // =========================================================================

  Future<Map<String, dynamic>> _banmaPost({
    required String host,
    required String relativePath,
    required Map<String, dynamic> payload,
    String? authToken,
    String? legacyUserId,
    bool loginRequest = false,
  }) async {
    final path = relativePath.startsWith('/')
        ? relativePath.substring(1)
        : relativePath;
    final dataJson = jsonEncode(payload);
    final timestamp = _timestamp();
    final sign = BanmaSigner.sign(
      path: path,
      timestamp: timestamp,
      data: dataJson,
    );
    final headers = <String, String>{
      'Content-Type': BanmaConfig.formContentType,
      'timestamp': timestamp,
      'app-type': BanmaConfig.appType,
      'sign': sign,
      'brandCode': BanmaConfig.brandCode,
      'appId': BanmaConfig.appId,
      if (loginRequest) ...BanmaConfig.loginRiskHeaders,
      if (loginRequest) 'Uuid': _deviceId,
      if (authToken != null && authToken.trim().isNotEmpty)
        'token': authToken.trim(),
      if (legacyUserId != null && legacyUserId.trim().isNotEmpty)
        'userid': legacyUserId.trim(),
    };
    final uri = Uri.parse('$host${MgApiPaths.appMpPrefix}/$path');
    _assertHttps(uri);
    final body = 'data=${Uri.encodeQueryComponent(dataJson)}';
    final response = await _send(
      () => _http.post(uri, headers: headers, body: utf8.encode(body)),
      method: 'POST',
      path: uri.path,
    );
    return _decodeEnvelope(response);
  }

  // =========================================================================
  // 内部：HTTP 发送 / 响应解码 / 错误映射
  // =========================================================================

  Future<http.Response> _send(
    Future<http.Response> Function() request, {
    required String method,
    required String path,
  }) async {
    try {
      final response = await request().timeout(_timeout);
      _log('$method $path -> HTTP ${response.statusCode}');
      return response;
    } on MgApiException {
      rethrow;
    } on TimeoutException catch (e) {
      _log('$method $path -> timeout');
      throw MgApiException(
        kind: MgErrorKind.timeout,
        userMessage: '请求超时，请检查网络后重试',
        cause: e,
      );
    } on HandshakeException catch (e) {
      _log('$method $path -> tls error');
      throw MgApiException(
        kind: MgErrorKind.network,
        userMessage: '安全连接失败，已停止请求',
        cause: e,
      );
    } on SocketException catch (e) {
      _log('$method $path -> network error');
      throw MgApiException(
        kind: MgErrorKind.network,
        userMessage: '网络不可用，请检查连接后重试',
        cause: e,
      );
    } on HttpException catch (e) {
      _log('$method $path -> network error');
      throw MgApiException(
        kind: MgErrorKind.network,
        userMessage: '网络请求失败，请检查连接后重试',
        cause: e,
      );
    } on http.ClientException catch (e) {
      _log('$method $path -> network error');
      throw MgApiException(
        kind: MgErrorKind.network,
        userMessage: '网络请求失败，请检查连接后重试',
        cause: e,
      );
    } catch (e) {
      _log('$method $path -> unexpected error');
      throw MgApiException(
        kind: MgErrorKind.unknown,
        userMessage: '网络请求失败，请稍后重试',
        cause: e,
      );
    }
  }

  Map<String, dynamic> _decodeEnvelope(http.Response response) {
    final status = response.statusCode;
    if (status < 200 || status >= 300) {
      throw _httpException(response);
    }
    final text = utf8.decode(response.bodyBytes, allowMalformed: true).trim();
    if (text.isEmpty) {
      throw MgApiException(
        kind: MgErrorKind.protocol,
        code: status.toString(),
        httpStatus: status,
        userMessage: '服务端返回为空（HTTP $status）',
      );
    }
    Object? decoded;
    try {
      decoded = jsonDecode(text);
    } on FormatException {
      throw MgApiException(
        kind: MgErrorKind.protocol,
        code: status.toString(),
        httpStatus: status,
        userMessage: '服务端响应格式异常（HTTP $status）',
      );
    }
    if (decoded is Map<String, dynamic>) return decoded;
    if (decoded is Map) return Map<String, dynamic>.from(decoded);
    throw MgApiException(
      kind: MgErrorKind.protocol,
      code: status.toString(),
      httpStatus: status,
      userMessage: '服务端响应格式异常（HTTP $status）',
    );
  }

  /// 非 2xx 响应 → 业务/鉴权/协议错误。只把脱敏后的上游文案展示给用户。
  MgApiException _httpException(http.Response response) {
    final status = response.statusCode;
    var upstreamCode = '';
    String? upstreamMessage;
    try {
      final text = utf8.decode(response.bodyBytes, allowMalformed: true).trim();
      if (text.isNotEmpty) {
        final decoded = jsonDecode(text);
        if (decoded is Map) {
          final map = Map<String, dynamic>.from(decoded);
          upstreamCode = _extractErrorCode(map);
          upstreamMessage = _sanitizeMessage(_extractMessage(map));
        }
      }
    } catch (_) {
      // 非 JSON 错误页/空响应：使用状态码默认文案。
    }
    final code = upstreamCode.isNotEmpty ? upstreamCode : status.toString();

    if (status == 401) {
      return MgApiException(
        kind: MgErrorKind.auth,
        code: code,
        httpStatus: status,
        userMessage: '登录已失效，请重新登录',
      );
    }
    if (status == 408) {
      return MgApiException(
        kind: MgErrorKind.timeout,
        code: code,
        httpStatus: status,
        userMessage: upstreamMessage ?? '请求超时（HTTP 408），请稍后重试',
      );
    }

    MgErrorKind kind;
    String fallback;
    if (status == 400) {
      kind = MgErrorKind.business;
      fallback = '请求参数有误（HTTP 400），请检查输入后重试';
    } else if (status == 403) {
      kind = MgErrorKind.business;
      fallback = '请求被拒绝（HTTP 403），请确认账号权限';
    } else if (status == 404) {
      kind = MgErrorKind.protocol;
      fallback = '接口不存在（HTTP 404），应用可能需要更新';
    } else if (status == 409) {
      kind = MgErrorKind.business;
      fallback = '请求冲突（HTTP 409），请稍后重试';
    } else if (status == 422) {
      kind = MgErrorKind.business;
      fallback = '请求参数无法处理（HTTP 422），请检查输入';
    } else if (status == 429) {
      kind = MgErrorKind.business;
      fallback = '请求过于频繁（HTTP 429），请稍后再试';
    } else if (status >= 500 && status < 600) {
      kind = MgErrorKind.protocol;
      fallback = '服务暂时不可用（HTTP $status），请稍后重试';
    } else if (status >= 300 && status < 400) {
      kind = MgErrorKind.protocol;
      fallback = '请求被重定向（HTTP $status），已停止访问';
    } else if (status >= 400 && status < 500) {
      kind = MgErrorKind.business;
      fallback = '请求失败（HTTP $status），请稍后重试';
    } else {
      kind = MgErrorKind.protocol;
      fallback = '请求失败（HTTP $status）';
    }
    return MgApiException(
      kind: kind,
      code: code,
      httpStatus: status,
      userMessage: upstreamMessage ?? fallback,
    );
  }

  // =========================================================================
  // 内部：成功判定 / 错误分类
  // =========================================================================

  /// Banma / 旧版响应成功判定：`err_resp`、`resultCode`、`code`（旧版 0/200 均视为成功）。
  void _assertBanmaSuccess(
    Map<String, dynamic> envelope, {
    required String context,
  }) {
    _throwIfErrResp(envelope, context: context);
    for (final key in const <String>['code', 'resultCode']) {
      final code = _codeString(envelope[key]);
      if (code.isEmpty) continue;
      if (code == '0' || code == '200') continue;
      throw _businessOrAuth(
        code: code,
        message: _extractMessage(envelope),
        context: context,
      );
    }
    final data = envelope['data'];
    if (data is Map) {
      final dataMap = Map<String, dynamic>.from(data);
      final rejected = dataMap['loginResult'] == false ||
          dataMap['success'] == false ||
          dataMap['isSuccess'] == false;
      if (rejected) {
        throw _businessOrAuth(
          code: _codeString(dataMap['code'] ?? dataMap['errorCode']),
          message: _extractMessage(envelope) ??
              _lookupText(
                <Map<String, dynamic>>[dataMap],
                const <String>['msg', 'message', 'errorMsg', 'desc'],
              ),
          context: context,
        );
      }
    }
    if (envelope['success'] == false || envelope['isSuccess'] == false) {
      throw _businessOrAuth(
        code: _codeString(envelope['code'] ?? envelope['resultCode']),
        message: _extractMessage(envelope),
        context: context,
      );
    }
  }

  /// Zone / 能耗响应成功判定：`code == 200`；`err_resp` / 业务失败按错误抛出。
  ///
  /// 宽容点：代码缺失时回退 `resultCode`（0/200）；`code` 为 null/空串时不误判。
  void _assertZoneSuccess(
    Map<String, dynamic> envelope, {
    required String context,
  }) {
    _throwIfErrResp(envelope, context: context);
    final code = _codeString(envelope['code']);
    if (code.isNotEmpty && code != '200') {
      throw _businessOrAuth(
        code: code,
        message: _extractMessage(envelope),
        context: context,
      );
    }
    final resultCode = _codeString(envelope['resultCode']);
    if (resultCode.isNotEmpty && resultCode != '0' && resultCode != '200') {
      throw _businessOrAuth(
        code: resultCode,
        message: _extractMessage(envelope),
        context: context,
      );
    }
    if (envelope['success'] == false || envelope['isSuccess'] == false) {
      throw _businessOrAuth(
        code: code.isNotEmpty ? code : resultCode,
        message: _extractMessage(envelope),
        context: context,
      );
    }
  }

  void _throwIfErrResp(
    Map<String, dynamic> envelope, {
    required String context,
  }) {
    final raw = envelope['err_resp'];
    if (raw is! Map) return;
    final err = Map<String, dynamic>.from(raw);
    if (err.isEmpty) return;
    final code = _codeString(err['code']);
    final message = _lookupText(
      <Map<String, dynamic>>[err],
      const <String>['msg', 'message', 'desc', 'errorMsg', 'error'],
    );
    if (code.isEmpty && message.isEmpty) return;
    if (code == '0' || code == '200') return;
    throw _businessOrAuth(
      code: code,
      message: message.isNotEmpty ? message : _extractMessage(envelope),
      context: context,
    );
  }

  MgApiException _businessOrAuth({
    required String code,
    String? message,
    required String context,
    int? httpStatus,
  }) {
    final safeMessage = _sanitizeMessage(message);
    if (_isAuthCode(code) || _isAuthMessage(safeMessage)) {
      return MgApiException(
        kind: MgErrorKind.auth,
        code: code.isEmpty ? null : code,
        httpStatus: httpStatus ?? 200,
        userMessage: '登录已失效，请重新登录',
      );
    }
    final fallback = code.isEmpty
        ? '请求失败，请稍后重试'
        : '请求失败（业务码 $code），请稍后重试';
    return MgApiException(
      kind: MgErrorKind.business,
      code: code.isEmpty ? null : code,
      httpStatus: httpStatus ?? 200,
      userMessage: safeMessage ?? fallback,
    );
  }

  static const Set<String> _authCodes = <String>{
    '401',
    '14101',
    '14102',
    '14103',
    '14108',
  };

  static const List<String> _authKeywords = <String>[
    '登录失效',
    '登录已失效',
    '登录已过期',
    '登录过期',
    '登录状态失效',
    '账号已失效',
    '请重新登录',
    '重新登录',
    '令牌失效',
    '令牌为空',
    '未登录',
    'token失效',
    'token expired',
    'token过期',
    'invalid token',
    'unauthorized',
    'session expired',
  ];

  bool _isAuthCode(String code) => _authCodes.contains(code.trim());

  bool _isAuthMessage(String? message) {
    if (message == null || message.isEmpty) return false;
    final lower = message.toLowerCase();
    for (final keyword in _authKeywords) {
      if (lower.contains(keyword)) return true;
    }
    return false;
  }

  // =========================================================================
  // 内部：字段解析（宽容多形态）
  // =========================================================================

  _LoginFields _parseLoginEnvelope(
    Map<String, dynamic> envelope, {
    required String inputPhone,
  }) {
    final maps = _collectMaps(envelope);
    final token = _lookupText(maps, const <String>[
      'token',
      'loginToken',
      'login_token',
      'tocToken',
      'toc_token',
      'accessToken',
      'access_token',
    ]);
    final userId = _lookupText(maps, const <String>[
      'user_id',
      'userId',
      'userid',
      'uid',
    ]);
    final mobile = _lookupText(maps, const <String>[
      'mobile',
      'mobilePhone',
      'phone',
      'phoneNumber',
      'mobile_phone',
    ]);
    final nickname = _lookupText(maps, const <String>[
      'nick_name',
      'nickname',
      'nickName',
      'userName',
      'user_name',
    ]);
    var expiresAt = _parseDate(_lookupRaw(maps, const <String>[
      'expiry_time',
      'expiryTime',
      'expire_time',
      'expireTime',
      'expiresAt',
      'expires_at',
      'expiration',
    ]));
    expiresAt ??= _jwtExpiry(token);
    return _LoginFields(
      token: token,
      userId: userId,
      phone: mobile.isNotEmpty ? mobile : inputPhone,
      nickname: nickname.isEmpty ? null : nickname,
      expiresAt: expiresAt,
    );
  }

  _ExchangeFields _parseExchangeEnvelope(Map<String, dynamic> envelope) {
    final maps = _collectMaps(envelope);
    final swapToken = _lookupText(maps, const <String>[
      'swapToken',
      'swap_token',
      'swap',
      'g25Token',
      'g25_token',
    ]);
    final saicUserId = _lookupText(maps, const <String>[
      'saicUserId',
      'saic_user_id',
      'saicUserid',
      'saic_userid',
    ]);
    final zoneAccessToken = _lookupZoneToken(maps);
    final zoneUserId = _lookupText(maps, const <String>[
      'zoneUserId',
      'zone_user_id',
      'zoneUserid',
      'zone_userid',
    ]);
    final userId = _lookupText(maps, const <String>[
      'user_id',
      'userId',
      'userid',
      'uid',
    ]);
    var expiresAt = _parseDate(_lookupRaw(maps, const <String>[
      'expiresAt',
      'expires_at',
      'expiry_time',
      'expiryTime',
      'expire_time',
      'expireTime',
      'zoneTokenExpire',
      'zone_token_expire',
    ]));
    expiresAt ??= _jwtExpiry(zoneAccessToken);
    return _ExchangeFields(
      swapToken: swapToken,
      // 个别响应只回 userId；旧版 mp 的 userid 无法进一步确认时以此兜底。
      saicUserId: saicUserId.isNotEmpty ? saicUserId : userId,
      zoneAccessToken: zoneAccessToken,
      zoneUserId: zoneUserId,
      userId: userId,
      expiresAt: expiresAt,
    );
  }

  String _lookupZoneToken(List<Map<String, dynamic>> maps) {
    final direct = _lookupText(maps, const <String>[
      'zoneAccessToken',
      'zone_access_token',
      'zoneToken',
      'zone_token',
      'zoneJwt',
      'zone_jwt',
    ]);
    if (direct.isNotEmpty) return direct;
    for (final map in maps) {
      for (final key in const <String>[
        'zone',
        'zoneInfo',
        'zone_info',
        'zoneAuth',
        'zone_auth',
        'zoneSession',
        'zone_session',
        'zoneTokenInfo',
        'zone_token_info',
      ]) {
        final value = map[key];
        if (value is Map) {
          final nested = _lookupText(
            <Map<String, dynamic>>[Map<String, dynamic>.from(value)],
            const <String>[
              'accessToken',
              'access_token',
              'token',
              'zoneAccessToken',
              'zone_access_token',
              'jwt',
            ],
          );
          if (nested.isNotEmpty) return nested;
        }
      }
    }
    return '';
  }

  /// 展平响应里的嵌套 Map（`data` / `result` / `loginData` / `zone` 等），用于字段容错。
  List<Map<String, dynamic>> _collectMaps(Map<String, dynamic> root) {
    final out = <Map<String, dynamic>>[];
    void visit(Object? node, int depth) {
      if (node is! Map || depth > 4) return;
      final map = Map<String, dynamic>.from(node);
      out.add(map);
      for (final key in const <String>[
        'data',
        'result',
        'loginData',
        'login_data',
        'userInfo',
        'user_info',
        'user',
        'account',
        'tokenInfo',
        'token_info',
        'serviceToken',
        'service_token',
        'outsideServiceToken',
        'zone',
        'zoneInfo',
        'zone_info',
        'zoneAuth',
        'zone_auth',
        'zoneSession',
        'zone_session',
        'zoneTokenInfo',
        'zone_token_info',
      ]) {
        final value = map[key];
        if (value is Map) visit(value, depth + 1);
      }
    }

    visit(root, 0);
    return out;
  }

  List<Map<String, dynamic>> _extractVehicleRecords(
    Map<String, dynamic> envelope,
  ) {
    final out = <Map<String, dynamic>>[];
    void addFrom(Object? node, int depth) {
      if (node == null || depth > 5) return;
      if (node is List) {
        for (final item in node) {
          if (item is Map) {
            out.add(Map<String, dynamic>.from(item));
          }
        }
        return;
      }
      if (node is Map) {
        final map = Map<String, dynamic>.from(node);
        if (_hasVin(map)) {
          out.add(map);
          return;
        }
        for (final key in const <String>[
          'result',
          'list',
          'records',
          'vehicles',
          'rows',
          'items',
          'data',
          'vehicleList',
          'vehicle_list',
        ]) {
          if (!map.containsKey(key)) continue;
          final before = out.length;
          addFrom(map[key], depth + 1);
          if (out.length > before) return;
        }
      }
    }

    addFrom(envelope['data'], 0);
    if (out.isEmpty) addFrom(envelope['result'], 0);
    if (out.isEmpty && _hasVin(envelope)) out.add(envelope);
    return out;
  }

  bool _hasVin(Map<String, dynamic> map) {
    for (final key in const <String>['vin', 'VIN', 'vinCode']) {
      final value = map[key];
      if (value is String && value.trim().isNotEmpty) return true;
    }
    return false;
  }

  List<Vehicle> _parseVehicles(
    Map<String, dynamic> envelope, {
    required bool fromZone,
  }) {
    final records = _extractVehicleRecords(envelope);
    final seen = <String>{};
    final vehicles = <Vehicle>[];
    for (final record in records) {
      final vehicle = fromZone
          ? Vehicle.fromZone(record)
          : Vehicle.fromLegacy(record);
      final vin = vehicle.vin.trim();
      if (vin.isEmpty) continue;
      if (seen.add(vin)) vehicles.add(vehicle);
    }
    return vehicles;
  }

  /// 解析过期时间：支持 ISO8601 字符串、毫秒/秒时间戳。
  DateTime? _parseDate(Object? value) {
    if (value == null) return null;
    if (value is DateTime) return value;
    if (value is num) return _epochToDate(value);
    if (value is String) {
      final s = value.trim();
      if (s.isEmpty) return null;
      final n = num.tryParse(s);
      if (n != null) return _epochToDate(n);
      return DateTime.tryParse(s);
    }
    return null;
  }

  DateTime? _epochToDate(num value) {
    if (value <= 0) return null;
    final ms = value > 100000000000 ? value.round() : (value * 1000).round();
    return DateTime.fromMillisecondsSinceEpoch(ms);
  }

  /// 从 JWT 的 `exp`（秒或毫秒）推断过期时间；仅用于时效提示，不校验签名。
  DateTime? _jwtExpiry(String token) {
    final parts = token.split('.');
    if (parts.length != 3) return null;
    try {
      var payload = parts[1].replaceAll('-', '+').replaceAll('_', '/');
      while (payload.length % 4 != 0) {
        payload += '=';
      }
      final decoded = jsonDecode(utf8.decode(base64.decode(payload)));
      if (decoded is Map) {
        final exp = decoded['exp'];
        if (exp is num) return _epochToDate(exp);
      }
    } catch (_) {
      // 非 JWT 或 payload 异常：忽略。
    }
    return null;
  }

  // =========================================================================
  // 内部：小工具
  // =========================================================================

  String _timestamp() => _clock().millisecondsSinceEpoch.toString();

  String _requireVin(String vin) {
    final value = vin.trim();
    if (value.isEmpty) {
      throw const MgApiException(
        kind: MgErrorKind.protocol,
        userMessage: '车辆 VIN 不能为空',
      );
    }
    return value;
  }

  /// `YYYY-MM` 或 `YYYYMM` → `YYYYMM`；非法月份在发请求前直接报协议错误。
  String _normalizeMonth(String month) {
    final compact = month.trim().replaceAll('-', '').replaceAll('/', '');
    final valid = RegExp(r'^\d{6}$').hasMatch(compact);
    if (!valid) {
      throw const MgApiException(
        kind: MgErrorKind.protocol,
        userMessage: '月份参数格式应为 YYYY-MM',
      );
    }
    final m = int.parse(compact.substring(4, 6));
    if (m < 1 || m > 12) {
      throw const MgApiException(
        kind: MgErrorKind.protocol,
        userMessage: '月份参数超出范围（01-12）',
      );
    }
    return compact;
  }

  /// `pt` 非空原样使用；为空时取注入时钟的本地时间 `YYYY-MM-DDTHH:mm:ss`。
  String _resolvePt(String pt) {
    final trimmed = pt.trim();
    if (trimmed.isNotEmpty) return trimmed;
    final now = _clock();
    final y = now.year.toString().padLeft(4, '0');
    final mo = now.month.toString().padLeft(2, '0');
    final d = now.day.toString().padLeft(2, '0');
    final h = now.hour.toString().padLeft(2, '0');
    final mi = now.minute.toString().padLeft(2, '0');
    final s = now.second.toString().padLeft(2, '0');
    return '$y-$mo-${d}T$h:$mi:$s';
  }

  void _assertHttps(Uri uri) {
    if (uri.scheme != 'https') {
      throw MgApiException(
        kind: MgErrorKind.protocol,
        code: 'insecure_transport',
        userMessage: '仅允许 HTTPS 请求，已停止访问',
      );
    }
  }

  static String _generateDeviceId(Random rng) {
    final buffer = StringBuffer();
    for (var i = 0; i < 32; i++) {
      buffer.write(rng.nextInt(16).toRadixString(16));
    }
    return buffer.toString();
  }

  static String? _nonEmpty(String? value) {
    final trimmed = value?.trim() ?? '';
    return trimmed.isEmpty ? null : trimmed;
  }

  static String _codeString(Object? value) {
    if (value == null) return '';
    if (value is String) return value.trim();
    if (value is num) {
      if (value is double && value == value.roundToDouble()) {
        return value.toInt().toString();
      }
      return value.toString();
    }
    if (value is bool) return value.toString();
    return '';
  }

  String _lookupText(List<Map<String, dynamic>> maps, List<String> keys) {
    for (final key in keys) {
      for (final map in maps) {
        final text = _text(map[key]);
        if (text.isNotEmpty) return text;
      }
    }
    return '';
  }

  Object? _lookupRaw(List<Map<String, dynamic>> maps, List<String> keys) {
    for (final key in keys) {
      for (final map in maps) {
        final value = map[key];
        if (value == null) continue;
        if (value is String && value.trim().isEmpty) continue;
        return value;
      }
    }
    return null;
  }

  static String _text(Object? value) {
    if (value == null) return '';
    if (value is String) return value.trim();
    if (value is num) {
      if (value is double && value == value.roundToDouble()) {
        return value.toInt().toString();
      }
      return value.toString();
    }
    if (value is bool) return value.toString();
    return '';
  }

  String _extractErrorCode(Map<String, dynamic> envelope) {
    final err = envelope['err_resp'];
    if (err is Map) {
      final code = _codeString(err['code']);
      if (code.isNotEmpty) return code;
    }
    final direct = _codeString(envelope['code']);
    if (direct.isNotEmpty) return direct;
    return _codeString(envelope['resultCode']);
  }

  String? _extractMessage(Map<String, dynamic> envelope) {
    final err = envelope['err_resp'];
    if (err is Map) {
      final errMessage = _lookupText(
        <Map<String, dynamic>>[Map<String, dynamic>.from(err)],
        const <String>['msg', 'message', 'desc', 'errorMsg', 'error'],
      );
      if (errMessage.isNotEmpty) return errMessage;
    }
    final direct = _lookupText(
      <Map<String, dynamic>>[envelope],
      const <String>[
        'msg',
        'message',
        'resultMsg',
        'desc',
        'errorMsg',
        'error',
      ],
    );
    if (direct.isNotEmpty) return direct;
    final data = envelope['data'];
    if (data is Map) {
      final nested = _lookupText(
        <Map<String, dynamic>>[Map<String, dynamic>.from(data)],
        const <String>[
          'msg',
          'message',
          'resultMsg',
          'desc',
          'errorMsg',
          'error',
        ],
      );
      if (nested.isNotEmpty) return nested;
    }
    return null;
  }

  /// 上游文案脱敏（手机号/VIN/token 形态），去 HTML 标签并限长。
  String? _sanitizeMessage(String? raw) {
    if (raw == null) return null;
    var text = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (text.isEmpty) return null;
    text = redactForLog(text);
    text = text
        .replaceAll(RegExp(r'<[^>]+>'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (text.isEmpty) return null;
    return text;
  }

  /// 可选日志出口：只输出方法/路径/状态等元信息，并经 `redactForLog` 脱敏。
  void _log(String message) {
    final logger = _logger;
    if (logger == null) return;
    try {
      logger(redactForLog(message));
    } catch (_) {
      // 日志失败不影响业务。
    }
  }
}

class _LoginFields {
  const _LoginFields({
    required this.token,
    required this.userId,
    required this.phone,
    required this.nickname,
    required this.expiresAt,
  });

  final String token;
  final String userId;
  final String phone;
  final String? nickname;
  final DateTime? expiresAt;
}

class _ExchangeFields {
  const _ExchangeFields({
    required this.swapToken,
    required this.saicUserId,
    required this.zoneAccessToken,
    required this.zoneUserId,
    required this.userId,
    required this.expiresAt,
  });

  final String swapToken;
  final String saicUserId;
  final String zoneAccessToken;
  final String zoneUserId;
  final String userId;
  final DateTime? expiresAt;
}
