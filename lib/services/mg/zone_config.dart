/// MG07 只读协议层的全部端点、签名常量与开关。
///
/// 安全约定：
/// - **所有密钥/常量只允许出现在本文件**；禁止打印到日志、写入文档示例或提交到测试期望里。
/// - 真实链路沿用桌面 README（2026-12-30 受控只读验证）的契约与公开抓包常量；
///   **本机无真实账号，未做真车复测**，详见 `docs/PROTOCOL.md`。
/// - 仅允许 HTTPS，不关闭证书校验。
library;

/// 上游网关根地址（全部 HTTPS，末尾不带 `/`）。
abstract final class MgHosts {
  /// Banma / 账号网关：登录、令牌交换。
  static const String banmaApi = 'https://capi-pv.saicmotor.com';

  /// 旧版手机端网关：`findBoundVehicleList` 等（使用 swapToken + saicUserId）。
  static const String legacyMp = 'https://mp.ebanma.com';

  /// 新版 Zone 网关：车辆、车况、能耗 `/cid/*`。
  static const String zone = 'https://app-vc.z-onesoft.com';
}

/// 请求路径。Banma 路径为**不含 `/app-mp`** 的相对路径；Zone 路径为实际请求路径（含前导 `/`）。
abstract final class MgApiPaths {
  // ----- Banma / capi-pv -----
  static const String appMpPrefix = '/app-mp';

  /// 手机号 + 密码登录（桌面 README：`/app-mp/user/1.0/loginV2`）。
  static const String loginV2 = 'user/1.0/loginV2';

  /// 用登录令牌换取 swapToken / saicUserId / Zone 令牌。
  static const String outsideServiceToken =
      'user/1.1/getOutSideServiceToken';

  // ----- 旧版 mp.ebanma.com -----
  static const String findBoundVehicleList = 'user/2.0/findBoundVehicleList';

  /// 官方车图资源包（旧版 mp，只读）：
  /// `GET /app-mp/vehicle/2.0/getImgResourceByVinWithOstype?data=...`。
  static const String vehicleImageResource =
      'vehicle/2.0/getImgResourceByVinWithOstype';

  // ----- 新版 Zone / app-vc.z-onesoft.com -----
  static const String currentVehicle = '/car/api/app/currentVehicle';
  static const String vehicleStatus =
      '/biz/cvl/digitalMapping/queryMappingData';

  // ----- 能耗 / 驾驶 / 充电（只读聚合） -----
  static const String energyConfigPrefix =
      '/cid/dict-mode-config/find-config-By-function-code-vin';
  static const String energyAccumulatePrefix =
      '/cid/comprehensive-data/find-accumulate-data';
  static const String energySummary = '/cid/comprehensive-data/query';
  static const String energyTrend =
      '/cid/comprehensive-data/find-energy-consumption';
  static const String drivingBehavior =
      '/cid/driving-behavior/find-performance';
  static const String chargingBehavior =
      '/cid/charging-behavior-analysis/query';

  /// `GET /cid/dict-mode-config/find-config-By-function-code-vin/{code}/{vin}`。
  static String energyConfigPath({required String code, required String vin}) =>
      '$energyConfigPrefix/${Uri.encodeComponent(code)}/${Uri.encodeComponent(vin)}';

  /// `GET /cid/comprehensive-data/find-accumulate-data/{vin}`。
  static String energyAccumulatePath({required String vin}) =>
      '$energyAccumulatePrefix/${Uri.encodeComponent(vin)}';
}

/// Banma（capi-pv / 旧版 mp）签名与请求常量。
///
/// 来源：MGLite 公开逆向资料（SignUtils）与桌面 README 的交接说明。
/// 注意：MGLite 的公开 SelfTest 向量使用「含 `/app-mp` 的完整路径 + 标准 Base64」，
/// 而桌面 README 的 `signAppRequest` 约定为「不含 `/app-mp` 的相对路径 + Base64URL 无填充」；
/// 本实现的生产签名遵循后者，并保留 `BanmaSigner.standardBase64` 用于对照公开向量。
/// 详见 `docs/PROTOCOL.md`。
abstract final class BanmaConfig {
  /// 登录/旧版请求统一使用的 `app-type`。
  static const String appType = 'mgapp';

  static const String brandCode = '2';
  static const String appId = 'MG';

  /// MG Live 2.3.1 的客户端版本号（公开抓包资料）。
  static const String versionCode = '2.3.1';
  static const String channelId = 'MG';
  static const String osName = 'Android';

  /// Banma 签名密钥（仅本文件保留；勿打印/勿写入文档）。
  static const String privateKey = '93721c4cc37640a29a1abf4e';

  static const String formContentType =
      'application/x-www-form-urlencoded; charset=UTF-8';

  /// 登录请求附带的公开风控/客户端标识头。
  ///
  /// 桌面 README 提到 POC 的 `loginHeaders` 还带「登录风控标识头」，但具体头名未公开；
  /// 这里只带公开抓包资料中出现过的 MG Live 客户端头（`X-client-id` / `versionCode` /
  /// `channelID` / `os` / `Accept-Language`），`Uuid` 由客户端按 deviceId 动态附加。
  /// 若真机登录被风控拦截，请对照 POC 的 `mg-client.mjs` 调整；见 docs/PROTOCOL.md。
  static const Map<String, String> loginRiskHeaders = <String, String>{
    'X-client-id': 'App',
    'versionCode': versionCode,
    'channelID': channelId,
    'os': osName,
    'Accept-Language': 'zh-cn',
  };
}

/// 旧版 `mp.ebanma.com` 只读客户端的固定常量（车图资源接口）。
///
/// 来源：公开的 morelive iOS 复刻实现 `LiveAPIClient.send` / `vehicleImageResource`
/// （2026-12-25 抓包资料：`getImgResourceByVinWithOstype` 返回 OSS 上的
/// `carbody-img/<hash>.zip` 链接）。
///
/// 注意：
/// - 车图资源接口是 **GET + query `data=`**，认证用 `swapToken`（`token` 头）与
///   `saicUserId`（`userid` 头），参考实现**不带 `sign` 头**（旧版 mp 的 sign 非强制）。
/// - 客户端头沿用参考实现的 iOS 取值（`versionCode: 2.2.9` / `os: iOS` /
///   `osVersion: 18.0` / `Model: ehs`）；未在 Android 真机复测，多带无害。
/// - `Uuid` 使用 `MgClient` 的 `deviceId`（参考实现用随机 UUID v4；见 docs/PROTOCOL.md）。
abstract final class LegacyMpConfig {
  static const String appType = 'mgapp';
  static const String brandCode = '2';
  static const String appId = 'MG';
  static const String versionCode = '2.2.9';
  static const String channelId = 'MG';
  static const String osName = 'iOS';
  static const String osVersion = '18.0';
  static const String model = 'ehs';
  static const String acceptLanguage = 'zh-cn';
  static const String clientId = 'App';
  static const String userAgent =
      'MGProject_PD/2.2.9 (iPhone; iOS 18.0; Scale/3.00)';
  static const String accept = 'application/json';
  static const String contentType = 'application/x-www-form-urlencoded';

  /// 车图资源请求的 `ostype` 与 `appVersion`（参考实现固定值）。
  static const String imageOstype = 'IOS';
  static const String imageAppVersion = '2.0';
}

/// 新版 Zone SDK 请求头中的固定取值（来自 MGLite 真实抓包与桌面 README）。
abstract final class ZoneHeaderValues {
  static const String brand = 'MG';
  static const String tenantCode = 'R_Tenant';
  static const String channel = 'APP';
  static const String sdkVersionName = '1.0.0';
  static const String sdkVersionCode = '1382';
  static const String xVersion = '4.0.0';
  static const String userType = '2';
  static const String source = 'app';
  static const String platform = 'Android';
  static const String deviceType = '2';
  static const String deviceName = '1';

  // MGLite 抓包中为固定字符串；保留以对齐真实客户端（多带无害）。
  static const String osVersion = '1';
  static const String deviceVersion = '16';
  static const String deviceScreen = '1';
}

/// 通用 Content-Type。
abstract final class MgContentTypes {
  static const String jsonUtf8 = 'application/json; charset=UTF-8';
}

/// 一组 Zone `appKey` / `appSecret`（来自公开抓包资料）。
class ZonePreset {
  const ZonePreset({
    required this.name,
    required this.appKey,
    required this.appSecret,
    required this.nonceRandomLength,
  });

  final String name;
  final String appKey;
  final String appSecret;

  /// Zone nonce 随机后缀长度：MGLite 为 20，MG_APP 抓包为 16（允许 16–20）。
  final int nonceRandomLength;
}

/// Zone 凭据预设。
///
/// 常量来源（公开资料）：
/// - [mgLive]：MGLite 公开 README 的 `ZGConfig`，对真实抓包 3/3 命中
///   （车况 `queryMappingData`、车控、轮询）。
/// - [mgApp]：MGControl 公开 README 披露的 MG_APP 生产常量；桌面 README 的网页 POC
///   使用它验证过 `currentVehicle`、`queryMappingData` 与六个 `/cid/*` 能耗接口。
///
/// 默认采用 [mgApp]：桌面 README 的网页 POC 以 MG_APP 生产常量验证过
/// `currentVehicle`、`queryMappingData` 与六个 `/cid/*` 能耗接口。
/// 如需改用 MG Live 原生抓包常量，编译时传 `--dart-define=MG_ZONE_PRESET=mg_live`，或用
/// `MG_ZONE_APP_KEY` / `MG_ZONE_APP_SECRET` 覆盖。**均未在本机真车复测。**
abstract final class MgZonePresets {
  static const ZonePreset mgLive = ZonePreset(
    name: 'MG Live',
    appKey: 'a253c4c1a5e54a21826d1a6fa87b21b8',
    appSecret: '6a09bb55e9fe48a5a4c373c58b2f5f2b',
    nonceRandomLength: 20,
  );

  static const ZonePreset mgApp = ZonePreset(
    name: 'MG_APP',
    appKey: 'f0935eb92fb343ce822b12f7d9f32d73',
    appSecret: '4ab61ec39f374823af1b7e8e4517f78d',
    nonceRandomLength: 16,
  );
}

/// `x-token` 拼接方式。
enum ZoneTokenStyle {
  /// 原样使用 `zoneAccessToken`（若已带 `Bearer ` 前缀也原样）。
  raw,

  /// 默认：没有 `Bearer ` 前缀时补 `Bearer `，已有则原样。
  bearer,
}

/// 解析后的 Zone 配置。支持 `--dart-define` 覆盖：
///
/// - `MG_ZONE_PRESET`：`mg_app`（默认）或 `mg_live`
/// - `MG_ZONE_APP_KEY` / `MG_ZONE_APP_SECRET`：分别覆盖 appKey / appSecret
/// - `MG_ZONE_TOKEN_STYLE`：`raw` 或 `bearer`（默认跟随预设：MG_APP=raw，MG Live=bearer）
class ZoneConfig {
  const ZoneConfig({
    required this.preset,
    required this.appKey,
    required this.appSecret,
    required this.tokenStyle,
  });

  final ZonePreset preset;
  final String appKey;
  final String appSecret;
  final ZoneTokenStyle tokenStyle;

  static const String _envPreset = String.fromEnvironment('MG_ZONE_PRESET');
  static const String _envAppKey = String.fromEnvironment('MG_ZONE_APP_KEY');
  static const String _envAppSecret =
      String.fromEnvironment('MG_ZONE_APP_SECRET');
  static const String _envTokenStyle =
      String.fromEnvironment('MG_ZONE_TOKEN_STYLE');

  /// 解析配置：显式参数 > `--dart-define` > 预设默认值。
  ///
  /// 默认（无任何覆盖）使用 [MgZonePresets.mgApp] + raw；显式 `mg_live` 时以 bearer 为默认。
  factory ZoneConfig.resolve({
    String? presetName,
    String? appKey,
    String? appSecret,
    String? tokenStyle,
  }) {
    final rawPreset = (presetName ?? _envPreset).trim().toLowerCase();
    final preset = switch (rawPreset) {
      'mg_live' || 'mg-live' || 'mglive' => MgZonePresets.mgLive,
      _ => MgZonePresets.mgApp,
    };
    final resolvedKey = _firstNonEmpty(<String?>[
      appKey,
      _envAppKey,
      preset.appKey,
    ]);
    final resolvedSecret = _firstNonEmpty(<String?>[
      appSecret,
      _envAppSecret,
      preset.appSecret,
    ]);
    final rawStyle = (tokenStyle ?? _envTokenStyle).trim().toLowerCase();
    final defaultStyle = preset.name == 'MG_APP'
        ? ZoneTokenStyle.raw
        : ZoneTokenStyle.bearer;
    final style = switch (rawStyle) {
      'raw' => ZoneTokenStyle.raw,
      'bearer' => ZoneTokenStyle.bearer,
      _ => defaultStyle,
    };
    return ZoneConfig(
      preset: preset,
      appKey: resolvedKey,
      appSecret: resolvedSecret,
      tokenStyle: style,
    );
  }

  /// Zone nonce 随机后缀长度。
  int get nonceRandomLength => preset.nonceRandomLength;

  /// 生成 `x-token` 头的值，避免重复拼接 `Bearer `。
  String authorizeToken(String? token) {
    final value = (token ?? '').trim();
    if (value.isEmpty) return '';
    if (tokenStyle == ZoneTokenStyle.raw) return value;
    if (RegExp(r'^bearer\s+', caseSensitive: false).hasMatch(value)) {
      return value;
    }
    return 'Bearer $value';
  }

  static String _firstNonEmpty(List<String?> candidates) {
    for (final candidate in candidates) {
      final value = candidate?.trim() ?? '';
      if (value.isNotEmpty) return value;
    }
    return '';
  }
}
