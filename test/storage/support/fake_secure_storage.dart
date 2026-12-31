import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// 内存版 [FlutterSecureStorage]，用于测试 [SecureSessionStore]。
///
/// 只覆盖 [SecureSessionStore] 实际使用的 `read` / `write` / `delete`；
/// 签名与当前依赖版本（flutter_secure_storage 9.x）保持一致。
class FakeFlutterSecureStorage extends FlutterSecureStorage {
  FakeFlutterSecureStorage({
    this.failReads = false,
    this.failWrites = false,
    this.failDeletes = false,
  });

  /// 已写入的键值（模拟系统安全存储）。
  final Map<String, String> values = <String, String>{};

  /// 为 true 时 `read` 抛出异常，用于验证读取失败按「无会话」处理。
  bool failReads;

  /// 为 true 时 `write` 抛出异常，用于验证写入失败向上抛出。
  bool failWrites;

  /// 为 true 时 `delete` 抛出异常，用于验证清理/登出失败路径。
  bool failDeletes;

  int readCalls = 0;
  int writeCalls = 0;
  int deleteCalls = 0;

  @override
  Future<String?> read({
    required String key,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    readCalls++;
    if (failReads) {
      throw StateError('fake secure storage read failure');
    }
    return values[key];
  }

  @override
  Future<void> write({
    required String key,
    required String? value,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    writeCalls++;
    if (failWrites) {
      throw StateError('fake secure storage write failure');
    }
    if (value == null) {
      values.remove(key);
    } else {
      values[key] = value;
    }
  }

  @override
  Future<void> delete({
    required String key,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    deleteCalls++;
    if (failDeletes) {
      throw StateError('fake secure storage delete failure');
    }
    values.remove(key);
  }
}
