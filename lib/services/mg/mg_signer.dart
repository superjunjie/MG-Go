import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'zone_config.dart';

/// Banma（capi-pv / 旧版 mp）签名：`sort([data, path, timestamp, appType]).join('')`
/// 后做 HMAC-SHA256。
///
/// 生产约定（桌面 README 的 `signAppRequest` / TEAM_SPEC §3.2）：
/// - `path` 为**不含 `/app-mp`** 的相对路径（如 `user/1.0/loginV2`）；
/// - 输出 **Base64URL 无填充**。
///
/// 公开的 MGLite `SelfTest` 向量使用的是另一种变体：`path` 保留 `/app-mp` 前缀、
/// 输出**标准 Base64（含 `+` `/` `=`）**。因此另提供 [standardBase64] 专门对照这些向量，
/// 不要在真实请求中使用它。两者的差异与依据见 `docs/PROTOCOL.md`。
abstract final class BanmaSigner {
  /// 生产签名：自动去掉 `/app-mp` 前缀（及多余前导 `/`），输出 Base64URL 无填充。
  static String sign({
    required String path,
    required String timestamp,
    required String data,
    String appType = BanmaConfig.appType,
    String privateKey = BanmaConfig.privateKey,
  }) {
    final normalizedPath = normalizePath(path);
    final message = buildMessage(
      path: normalizedPath,
      timestamp: timestamp,
      data: data,
      appType: appType,
    );
    return _base64UrlNoPad(
      _hmacSha256(privateKey, utf8.encode(message)),
    );
  }

  /// 对照公开 MGLite `SelfTest` 向量的兼容函数：
  /// 传入**原样 path**（含 `/app-mp`），输出标准 Base64（含填充）。
  static String standardBase64({
    required String path,
    required String timestamp,
    required String data,
    String appType = BanmaConfig.appType,
    String privateKey = BanmaConfig.privateKey,
  }) {
    final message = buildMessage(
      path: path,
      timestamp: timestamp,
      data: data,
      appType: appType,
    );
    return base64.encode(_hmacSha256(privateKey, utf8.encode(message)));
  }

  /// `[data, path, timestamp, appType]` 按 UTF-16 码元（Java `String.compareTo` /
  /// JS 默认排序一致）排序后直接拼接。签名材料本身不加密，可安全用于离线核对。
  static String buildMessage({
    required String path,
    required String timestamp,
    required String data,
    String appType = BanmaConfig.appType,
  }) {
    final parts = <String>[data, path, timestamp, appType]..sort();
    return parts.join();
  }

  /// 归一化签名/请求路径：去掉 `/app-mp` 前缀与多余前导 `/`。
  ///
  /// 例：`/app-mp/user/1.0/loginV2` → `user/1.0/loginV2`。
  static String normalizePath(String path) {
    var p = path.trim();
    if (p.startsWith('${MgApiPaths.appMpPrefix}/')) {
      p = p.substring(MgApiPaths.appMpPrefix.length + 1);
    } else if (p == MgApiPaths.appMpPrefix) {
      p = '';
    } else if (p.startsWith('app-mp/')) {
      p = p.substring('app-mp/'.length);
    }
    while (p.startsWith('/')) {
      p = p.substring(1);
    }
    return p;
  }

  /// Banma 请求体里的 `nonce`：`privateKey + UUID v4`（MGLite 的
  /// `VehicleBasicDataManager.getRandomParam`）。只作为 JSON 字段发送，不写入日志。
  static String makeNonce({
    String privateKey = BanmaConfig.privateKey,
    Random? random,
  }) =>
      privateKey + uuidV4(random: random);

  /// 生成标准 UUID v4（小写）。不依赖第三方包。
  static String uuidV4({Random? random}) {
    final rng = random ?? Random.secure();
    final bytes = List<int>.generate(16, (_) => rng.nextInt(256), growable: false);
    bytes[6] = (bytes[6] & 0x0f) | 0x40; // version 4
    bytes[8] = (bytes[8] & 0x3f) | 0x80; // variant 10xx
    final hex =
        bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-${hex.substring(16, 20)}-'
        '${hex.substring(20)}';
  }
}

/// Zone / 能耗签名（新版 H5 与车况共用）。
///
/// ```text
/// material = nonce + "\n" + timestamp + "\n" + METHOD + "\n" + path + "\n" + appKey
/// x-sign   = Base64(HMAC-SHA256(appSecret, material))   // 标准 Base64，44 字符
/// ```
///
/// `path` 是**实际请求路径**（含 VIN / code 等路径参数，不含查询串），方法大写。
abstract final class ZoneSigner {
  /// 构造签名材料（含末尾 appKey，不含 appSecret）。
  static String material({
    required String nonce,
    required String timestamp,
    required String method,
    required String path,
    required String appKey,
  }) =>
      '$nonce\n$timestamp\n${method.toUpperCase()}\n$path\n$appKey';

  /// 计算 `x-sign`（标准 Base64，无换行）。
  static String sign({
    required String nonce,
    required String timestamp,
    required String method,
    required String path,
    required String appKey,
    required String appSecret,
  }) {
    final msg = material(
      nonce: nonce,
      timestamp: timestamp,
      method: method,
      path: path,
      appKey: appKey,
    );
    return base64.encode(_hmacSha256(appSecret, utf8.encode(msg)));
  }

  /// Zone nonce：`timestamp + 16~20 位小写字母数字`。
  ///
  /// MGLite 抓包为 20 位（总长 33）；MG_APP 抓包为 16 位（总长 29）。
  /// [randomLength] 会被夹在 16–20 之间；默认 20。
  static String makeNonce(
    String timestamp, {
    int randomLength = 20,
    Random? random,
  }) {
    final len = randomLength.clamp(16, 20);
    final rng = random ?? Random.secure();
    const chars = 'abcdefghijklmnopqrstuvwxyz0123456789';
    final buffer = StringBuffer(timestamp);
    for (var i = 0; i < len; i++) {
      buffer.write(chars[rng.nextInt(chars.length)]);
    }
    return buffer.toString();
  }

  /// 校验一个 `x-sign` 是否为 44 字符合法标准 Base64（便于测试/诊断）。
  static bool isWellFormedSignature(String value) =>
      value.length == 44 && RegExp(r'^[A-Za-z0-9+/]{43}=$').hasMatch(value);
}

/// Base64URL（无填充）。
String _base64UrlNoPad(List<int> bytes) =>
    base64Url.encode(bytes).replaceAll('=', '');

// ---------------------------------------------------------------------------
// 纯 Dart HMAC-SHA256（避免为协议层引入额外依赖；输出已与 Python/公开向量逐字节核对）
// ---------------------------------------------------------------------------

const List<int> _k = <int>[
  0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1,
  0x923f82a4, 0xab1c5ed5, 0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3,
  0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174, 0xe49b69c1, 0xefbe4786,
  0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
  0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147,
  0x06ca6351, 0x14292967, 0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13,
  0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85, 0xa2bfe8a1, 0xa81a664b,
  0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
  0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a,
  0x5b9cca4f, 0x682e6ff3, 0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208,
  0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
];

int _rotr(int x, int n) => ((x >>> n) | (x << (32 - n))) & 0xffffffff;

Uint8List _sha256(List<int> input) {
  final h = Uint32List.fromList(<int>[
    0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a,
    0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19,
  ]);
  final bitLen = input.length * 8;
  final padLen = (56 - (input.length + 1) % 64) % 64;
  final msg = Uint8List(input.length + 1 + padLen + 8);
  msg.setRange(0, input.length, input);
  msg[input.length] = 0x80;
  final lenPos = msg.length - 8;
  final hi = (bitLen ~/ 0x100000000) & 0xffffffff;
  final lo = bitLen & 0xffffffff;
  msg[lenPos] = (hi >>> 24) & 0xff;
  msg[lenPos + 1] = (hi >>> 16) & 0xff;
  msg[lenPos + 2] = (hi >>> 8) & 0xff;
  msg[lenPos + 3] = hi & 0xff;
  msg[lenPos + 4] = (lo >>> 24) & 0xff;
  msg[lenPos + 5] = (lo >>> 16) & 0xff;
  msg[lenPos + 6] = (lo >>> 8) & 0xff;
  msg[lenPos + 7] = lo & 0xff;

  final w = Uint32List(64);
  for (var off = 0; off < msg.length; off += 64) {
    for (var i = 0; i < 16; i++) {
      final j = off + i * 4;
      w[i] = ((msg[j] << 24) |
              (msg[j + 1] << 16) |
              (msg[j + 2] << 8) |
              msg[j + 3]) &
          0xffffffff;
    }
    for (var i = 16; i < 64; i++) {
      final x = w[i - 15];
      final y = w[i - 2];
      final s0 = _rotr(x, 7) ^ _rotr(x, 18) ^ (x >>> 3);
      final s1 = _rotr(y, 17) ^ _rotr(y, 19) ^ (y >>> 10);
      w[i] = (w[i - 16] + s0 + w[i - 7] + s1) & 0xffffffff;
    }
    var a = h[0], b = h[1], c = h[2], d = h[3];
    var e = h[4], f = h[5], g = h[6], hh = h[7];
    for (var i = 0; i < 64; i++) {
      final s1 = _rotr(e, 6) ^ _rotr(e, 11) ^ _rotr(e, 25);
      final ch = (e & f) ^ ((~e & 0xffffffff) & g);
      final t1 = (hh + s1 + ch + _k[i] + w[i]) & 0xffffffff;
      final s0 = _rotr(a, 2) ^ _rotr(a, 13) ^ _rotr(a, 22);
      final maj = (a & b) ^ (a & c) ^ (b & c);
      final t2 = (s0 + maj) & 0xffffffff;
      hh = g;
      g = f;
      f = e;
      e = (d + t1) & 0xffffffff;
      d = c;
      c = b;
      b = a;
      a = (t1 + t2) & 0xffffffff;
    }
    h[0] = (h[0] + a) & 0xffffffff;
    h[1] = (h[1] + b) & 0xffffffff;
    h[2] = (h[2] + c) & 0xffffffff;
    h[3] = (h[3] + d) & 0xffffffff;
    h[4] = (h[4] + e) & 0xffffffff;
    h[5] = (h[5] + f) & 0xffffffff;
    h[6] = (h[6] + g) & 0xffffffff;
    h[7] = (h[7] + hh) & 0xffffffff;
  }
  final out = Uint8List(32);
  for (var i = 0; i < 8; i++) {
    final v = h[i];
    out[i * 4] = (v >>> 24) & 0xff;
    out[i * 4 + 1] = (v >>> 16) & 0xff;
    out[i * 4 + 2] = (v >>> 8) & 0xff;
    out[i * 4 + 3] = v & 0xff;
  }
  return out;
}

/// HMAC-SHA256（key 为 UTF-8 字符串，message 为任意字节）。
Uint8List _hmacSha256(String key, List<int> message) {
  final keyBytes = utf8.encode(key);
  final block = Uint8List(64);
  if (keyBytes.length > 64) {
    block.setRange(0, 32, _sha256(keyBytes));
  } else {
    block.setRange(0, keyBytes.length, keyBytes);
  }
  final inner = Uint8List(64 + message.length);
  final outer = Uint8List(64 + 32);
  for (var i = 0; i < 64; i++) {
    inner[i] = block[i] ^ 0x36;
    outer[i] = block[i] ^ 0x5c;
  }
  inner.setRange(64, inner.length, message);
  final innerHash = _sha256(inner);
  outer.setRange(64, outer.length, innerHash);
  return _sha256(outer);
}
