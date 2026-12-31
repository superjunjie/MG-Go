enum AppErrorKind { network, timeout, auth, business, protocol, storage, cancelled, unknown }

/// 可直接展示给用户的错误。userMessage 绝不包含 token、密码、VIN 原文。
class AppException implements Exception {
  const AppException(
    this.userMessage, {
    this.kind = AppErrorKind.unknown,
    this.code,
    this.cause,
  });

  final String userMessage;
  final AppErrorKind kind;
  final String? code;
  final Object? cause;

  bool get isAuth => kind == AppErrorKind.auth;
  bool get isNetwork =>
      kind == AppErrorKind.network || kind == AppErrorKind.timeout;

  @override
  String toString() => 'AppException($kind, $code): $userMessage';
}
