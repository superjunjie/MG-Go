import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../mg/mg_session.dart';
import 'storage_keys.dart';

/// 登录会话的安全存储（`flutter_secure_storage`）。
///
/// 会话 JSON（含 loginToken / zoneAccessToken 等）**只**保存到系统安全存储
/// （Android Keystore / iOS Keychain 加密），键为 `mg_go_session_v1`。
/// 本类不写任何日志、不打印会话或异常详情，也不把会话写入 SQLite、备份或设置。
class SecureSessionStore {
  /// [storage] 可注入 fake，便于测试；默认使用 `const FlutterSecureStorage()`。
  SecureSessionStore({FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;

  /// 读取会话。
  ///
  /// - 未保存或内容为空：返回 null；
  /// - JSON 损坏、不是对象、缺少必要字段（`loginToken` / `userId`）或反序列化
  ///   失败：删除损坏数据并返回 null；
  /// - 系统安全存储读取本身失败（如 Keystore 不可用）：按「无会话」返回 null，
  ///   不打印异常内容。
  Future<MgSession?> read() async {
    String? raw;
    try {
      raw = await _storage.read(key: StorageKeys.session);
    } catch (_) {
      // 安全存储暂时不可用时按未登录处理；异常文本可能含平台细节，不记录。
      return null;
    }
    if (raw == null || raw.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) {
        await _discardCorrupt();
        return null;
      }
      final session = MgSession.fromJson(Map<String, dynamic>.from(decoded));
      if (session.loginToken.trim().isEmpty || session.userId.trim().isEmpty) {
        await _discardCorrupt();
        return null;
      }
      return session;
    } catch (_) {
      await _discardCorrupt();
      return null;
    }
  }

  /// 写入（覆盖）会话；序列化失败或安全存储写入失败会向上抛出，由调用方处理。
  Future<void> write(MgSession session) async {
    await _storage.write(
      key: StorageKeys.session,
      value: jsonEncode(session.toJson()),
    );
  }

  /// 清除会话；安全存储删除失败会向上抛出，由调用方决定是否继续内存登出。
  Future<void> clear() async {
    await _storage.delete(key: StorageKeys.session);
  }

  /// 清除损坏的会话数据；清理失败不覆盖原始错误，也不记录内容。
  Future<void> _discardCorrupt() async {
    try {
      await _storage.delete(key: StorageKeys.session);
    } catch (_) {
      // 清理失败时 read 仍返回 null；下次启动会再次尝试按未命中处理。
    }
  }
}
