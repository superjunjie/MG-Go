/// 应用级常量。版本号与 Android 壳的 versionName 保持一致。
abstract final class AppInfo {
  static const String name = 'MG Go';
  static const String tagline = '只读车况与能耗台账';
  static const String version = '1.3.0';
  static const int buildNumber = 5;
  static const String applicationId = 'com.mggo.assistant';

  static const String readOnlyNotice =
      '本应用仅读取车况与能耗聚合数据，不包含任何控车、门锁、空调、车窗、寻车或充电控制能力。';

  static const String protocolNotice =
      'MG Live 为非公开协议，接口与签名可能随官方版本变化；本应用与上汽集团 / 名爵品牌无任何关联或背书。';

  static const String referenceNotice =
      '界面视觉参考开源项目 LeapMore 的浅色设计语言；MG Go 的代码、数据层与实现独立完成，与 LeapMore 作者、上汽集团 / 名爵品牌均无关联或背书。';

  static const String privacyNotice =
      '账号密码只在本机使用，会话保存在系统安全存储（Android Keystore 支持的加密存储）中；车况与能耗原始响应缓存在应用私有数据库，不包含登录凭据，不上传到任何自建服务器。';
}
