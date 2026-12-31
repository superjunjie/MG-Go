import '../../models/app_exception.dart';

/// 协议层错误分类。
enum MgErrorKind {
  /// 无网络 / DNS / TLS / 连接失败。
  network,

  /// 请求超时（20s 或注入的 timeout）。
  timeout,

  /// HTTP 401 或上游「登录失效」业务码；会尝试刷新 Zone 令牌一次。
  auth,

  /// 上游业务失败（HTTP 400/403/429 或业务码非成功）。
  business,

  /// 协议/响应格式异常、非 HTTPS、被重定向、5xx 等。
  protocol,

  /// 未预期异常。
  unknown,
}

/// 协议层统一异常。`userMessage` 可直接展示给用户，**不包含 token/密码/VIN 原文**。
class MgApiException implements Exception {
  const MgApiException({
    required this.kind,
    required this.userMessage,
    this.code,
    this.httpStatus,
    this.cause,
  });

  final MgErrorKind kind;

  /// 上游业务码 / HTTP 状态码字符串（尽量保留，便于诊断）。
  final String? code;

  /// 已脱敏、可直接展示的中文提示。
  final String userMessage;

  /// HTTP 状态码（若已收到响应）。
  final int? httpStatus;

  /// 原始异常（仅用于调试；`toString` 不输出，禁止直接展示给用户）。
  final Object? cause;

  bool get isAuth => kind == MgErrorKind.auth;
  bool get isNetwork =>
      kind == MgErrorKind.network || kind == MgErrorKind.timeout;
  bool get isTimeout => kind == MgErrorKind.timeout;
  bool get isBusiness => kind == MgErrorKind.business;

  /// 是否值得由用户手动重试（登录永远不自动重试）。
  bool get canRetry =>
      kind == MgErrorKind.network ||
      kind == MgErrorKind.timeout ||
      kind == MgErrorKind.protocol;

  /// 转换为 app 层统一异常，供 controller/UI 展示。
  AppException toAppException() => AppException(
        userMessage,
        kind: switch (kind) {
          MgErrorKind.network => AppErrorKind.network,
          MgErrorKind.timeout => AppErrorKind.timeout,
          MgErrorKind.auth => AppErrorKind.auth,
          MgErrorKind.business => AppErrorKind.business,
          MgErrorKind.protocol => AppErrorKind.protocol,
          MgErrorKind.unknown => AppErrorKind.unknown,
        },
        code: code,
        cause: cause ?? this,
      );

  @override
  String toString() =>
      'MgApiException(${kind.name}'
      '${code == null ? '' : ', code: $code'}'
      '${httpStatus == null ? '' : ', http: $httpStatus'}): $userMessage';
}
