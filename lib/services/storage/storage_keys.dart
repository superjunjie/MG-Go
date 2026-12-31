/// 存储层的表名、键名与 schema 版本常量。
///
/// 与 `docs/STORAGE.md` 保持一致；修改任何键名都需要同步更新文档与测试。
abstract final class StorageKeys {
  /// SQLite 数据库文件名（位于应用文档目录，测试可注入路径覆盖）。
  static const String databaseFileName = 'mg_go.db';

  /// SQLite schema 版本，写入 `PRAGMA user_version`。
  static const int schemaVersion = 1;

  /// 原始响应记录表。
  static const String rawRecordsTable = 'raw_records';

  /// 键值快照表（车辆列表 / 车况 / 月度能耗）。
  static const String keyValuesTable = 'key_values';

  /// `key_values` 中车辆列表的键。
  static const String vehicles = 'vehicles';

  /// `key_values` 中车况快照的键：`status:<vin>`。
  static String statusSnapshot(String vin) => 'status:$vin';

  /// `key_values` 中月度能耗包的键：`energy:<vin>:<month>`（month 为 YYYY-MM）。
  static String energyBundle(String vin, String month) => 'energy:$vin:$month';

  /// `flutter_secure_storage` 中登录会话 JSON 的键（唯一存放令牌的位置）。
  static const String session = 'mg_go_session_v1';

  /// `shared_preferences` 中设置 JSON 的键。
  static const String settings = 'mg_go_settings_v1';
}
