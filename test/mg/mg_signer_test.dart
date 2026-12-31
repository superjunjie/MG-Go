import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:mg_go/services/mg/mg_signer.dart';
import 'package:mg_go/services/mg/zone_config.dart';

void main() {
  group('BanmaSigner', () {
    test('公开 MGLite SelfTest 6 组向量：原样 path + 标准 Base64 全部命中', () {
      // 向量来源：.reference/MGLite/MGLite/Sources/SelfTest.swift
      // 注意：这些向量使用「含 /app-mp 的完整路径 + 标准 Base64」，
      // 因此用 standardBase64（生产 sign 为相对路径 + Base64URL）。
      const cases = <List<String>>[
        [
          '/app-mp/vp/1.1/requestLock',
          '1700000000000',
          '{"nonce":"93721c4c-abc"}',
          'p52fuAjMzkrzPmJxFK4OY/KF3n7QaPPaWwk4Tf/oXrU=',
        ],
        [
          '/app-mp/user/2.0/findBoundVehicleList',
          '1755000000000',
          '{"nonce":"n","vin":"LSJW74C90NZ000001"}',
          'q05dcKCBzJPartNZlavmGhSMPzJZHJHMo9KOg7oiqtU=',
        ],
        [
          '/app-mp/charge/1.0/getCommandStatus',
          '9999999999999',
          '{}',
          'volsi9V28GyNXgAZM+oFqgMOAeDdsLnioWfhUnkmy3c=',
        ],
        [
          '/a',
          '1',
          'A',
          'RWovfW3Ujl4NnIy8/IKzIXP2wnHnw6UaAbOvhSWuIh0=',
        ],
        [
          '/app-mp/tspproxy/1.0/sendPOI',
          '1700000000001',
          '{"name":"上海外滩","lat":31.24}',
          'uPeqEBCClMW6HBhEs2oy6TnFQ0CkKa82UY7Tw0ISP2I=',
        ],
        [
          '/app-mp/vp/1.2/getVehicleStatus',
          '1700000000123',
          '{"nonce":"93721c4cc37640a29a1abf4e8f3a2b1c-4d5e-6f70-8190-aabbccddeeff"}',
          'inSNcQ03f+H1D+buevkui9sywsR2Q7jQEz/sCby/anU=',
        ],
      ];
      for (final c in cases) {
        final actual = BanmaSigner.standardBase64(
          path: c[0],
          timestamp: c[1],
          data: c[2],
        );
        expect(actual, c[3], reason: 'vector path=${c[0]}');
      }
    });

    test('生产签名：相对 path + Base64URL 无填充（Python 独立核对）', () {
      // 输入字段与 MgClient.defaultLoginPayload 一致（nonce 不参与该固定向量）。
      // 2026-12-30 诊断确认 loginV2 账号字段为 mobile（mobilePhone 会报 14034 手机号为空）。
      const loginData =
          '{"mobile":"13800000707","password":"demo-pass",'
          '"brandCode":"2","appType":"MG",'
          '"deviceId":"0123456789abcdef0123456789abcdef",'
          '"platformType":"android","appVersion":"2.3.1"}';
      expect(
        BanmaSigner.sign(
          path: 'user/1.0/loginV2',
          timestamp: '1700000000000',
          data: loginData,
        ),
        'IFQZFRFRXWQjyqsjvqVGCh6gCLdecocxpK4BQBYh3MY',
      );
      // 对照：同一材料的标准 Base64（带填充）——两者仅编码字母表/填充不同。
      expect(
        BanmaSigner.standardBase64(
          path: 'user/1.0/loginV2',
          timestamp: '1700000000000',
          data: loginData,
        ),
        'IFQZFRFRXWQjyqsjvqVGCh6gCLdecocxpK4BQBYh3MY=',
      );
      expect(
        BanmaSigner.sign(
          path: 'user/2.0/findBoundVehicleList',
          timestamp: '1755000000000',
          data: '{"nonce":"demo-nonce"}',
        ),
        'xVEM6fTCWVDezD3RzKZ1p-EgzyHH-sFcFsslrAmjhhM',
      );
    });

    test('统一去掉 /app-mp 前缀；输出为 43 位 Base64URL（无 + / =）', () {
      const data = '{"nonce":"93721c4c-abc"}';
      const expected = 'x31oo7GRibKen8cfsdAb91gwLXTk8n2y-c0Eaaj3O-c';
      expect(
        BanmaSigner.sign(
          path: 'vp/1.1/requestLock',
          timestamp: '1700000000000',
          data: data,
        ),
        expected,
      );
      // 含 /app-mp、含前导 /、含 app-mp/ 三种写法归一后一致。
      for (final variant in const <String>[
        '/app-mp/vp/1.1/requestLock',
        'app-mp/vp/1.1/requestLock',
        '/vp/1.1/requestLock',
        'vp/1.1/requestLock',
      ]) {
        expect(
          BanmaSigner.sign(
            path: variant,
            timestamp: '1700000000000',
            data: data,
          ),
          expected,
          reason: variant,
        );
      }
      expect(
        BanmaSigner.normalizePath('/app-mp/user/1.0/loginV2'),
        'user/1.0/loginV2',
      );
      expect(BanmaSigner.normalizePath('user/1.0/loginV2'), 'user/1.0/loginV2');
      expect(BanmaSigner.normalizePath('/'), '');
      final sig = BanmaSigner.sign(
        path: 'vp/1.1/requestLock',
        timestamp: '1700000000000',
        data: data,
      );
      expect(sig.length, 43);
      expect(sig.contains('+'), isFalse);
      expect(sig.contains('/'), isFalse);
      expect(sig.contains('='), isFalse);
    });

    test('签名材料按 UTF-16 码元排序（与 Java compareTo 一致），中文 UTF-8 参与 HMAC', () {
      const data = '{"name":"上海外滩","lat":31.24}';
      final message = BanmaSigner.buildMessage(
        path: 'tspproxy/1.0/sendPOI',
        timestamp: '1700000000001',
        data: data,
      );
      // 排序：时间戳(1) < appType(m) < path(t) < data({)
      expect(message, '1700000000001mgapptspproxy/1.0/sendPOI$data');
      // 与公开向量（原样 path 变体）一致，证明中文 UTF-8 与排序实现正确。
      expect(
        BanmaSigner.standardBase64(
          path: '/app-mp/tspproxy/1.0/sendPOI',
          timestamp: '1700000000001',
          data: data,
        ),
        'uPeqEBCClMW6HBhEs2oy6TnFQ0CkKa82UY7Tw0ISP2I=',
      );
    });

    test('nonce = Banma 密钥 + UUID v4 形状；每次不同', () {
      final a = BanmaSigner.makeNonce(random: Random(1));
      final b = BanmaSigner.makeNonce(random: Random(2));
      expect(a, isNot(b));
      expect(a, startsWith(BanmaConfig.privateKey));
      final uuid = a.substring(BanmaConfig.privateKey.length);
      expect(
        RegExp(
          r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
        ).hasMatch(uuid),
        isTrue,
        reason: uuid,
      );
      // 10 次生成都应互不相同。
      final set = <String>{
        for (var i = 0; i < 10; i++) BanmaSigner.makeNonce(),
      };
      expect(set.length, 10);
    });
  });

  group('ZoneSigner', () {
    // 固定向量由 Python 按同一公式独立计算并写死，用于防止实现漂移。
    final live = MgZonePresets.mgLive;
    const nonce20 = '1700000000000abcdefghijklmnopqrst';
    const nonce16 = '1755000000000a1b2c3d4e5f6g7h8i9j0k';

    test('固定向量 1：POST /car/api/app/currentVehicle（MG Live，20 位 nonce 后缀）', () {
      expect(
        ZoneSigner.sign(
          nonce: '1700000000000abcdefghij0123456789',
          timestamp: '1700000000000',
          method: 'POST',
          path: '/car/api/app/currentVehicle',
          appKey: live.appKey,
          appSecret: live.appSecret,
        ),
        'SQWMvsxd7dIfcAkr2S0uQOvhin9HEHmiWg0VOCeapAk=',
      );
      expect(
        ZoneSigner.sign(
          nonce: nonce20,
          timestamp: '1700000000000',
          method: 'POST',
          path: '/car/api/app/currentVehicle',
          appKey: live.appKey,
          appSecret: live.appSecret,
        ),
        'syeNNtx9oO7QhQJbcGU4bIto08ZkY72tIKN1PkLBnl4=',
      );
    });

    test('固定向量 2：车况 queryMappingData', () {
      expect(
        ZoneSigner.sign(
          nonce: nonce20,
          timestamp: '1700000000000',
          method: 'POST',
          path: '/biz/cvl/digitalMapping/queryMappingData',
          appKey: live.appKey,
          appSecret: live.appSecret,
        ),
        'T3vDBBrqIBlBtEGjo3XJKfHmHPaLkyO97/9/CxP0TQ0=',
      );
    });

    test('固定向量 3：五个能耗/驾驶/充电路径（GET 含 code/VIN；POST 各路径）', () {
      const ts = '1755000000000';
      const vin = 'LSJDEM07A0A000001';
      final expected = <List<String>>[
        [
          'GET',
          '/cid/dict-mode-config/find-config-By-function-code-vin/NHSJ/$vin',
          'Dyckroyxy0vo/vT4a98SVLZxAbBoR4Jfsalja9btU0U=',
        ],
        [
          'GET',
          '/cid/comprehensive-data/find-accumulate-data/$vin',
          'RwHdGaVAHmAMxjzqxCIccKya1vol+e7nYVu8+nIwgik=',
        ],
        [
          'POST',
          '/cid/comprehensive-data/query',
          'SkcVMrGgcPUqnFlxoVRQ4zBYHitjb8UgY08tqb6bZ88=',
        ],
        [
          'POST',
          '/cid/driving-behavior/find-performance',
          'Rgv1vHBmtsXIGGohGJfA/VrXZ5Oq3jRuRx5JJ9E5miU=',
        ],
        [
          'POST',
          '/cid/charging-behavior-analysis/query',
          'w36wona0dVJEQjKmXR836n5+rkq5FWmCuL4+dlKOgJk=',
        ],
      ];
      for (final e in expected) {
        expect(
          ZoneSigner.sign(
            nonce: nonce16,
            timestamp: ts,
            method: e[0],
            path: e[1],
            appKey: live.appKey,
            appSecret: live.appSecret,
          ),
          e[2],
          reason: '${e[0]} ${e[1]}',
        );
      }
    });

    test('固定材料格式：nonce\\ntimestamp\\nMETHOD\\npath\\nappKey；方法大小写归一', () {
      expect(
        ZoneSigner.material(
          nonce: 'n',
          timestamp: 't',
          method: 'post',
          path: '/p',
          appKey: 'k',
        ),
        'n\nt\nPOST\n/p\nk',
      );
      final upper = ZoneSigner.sign(
        nonce: 'n',
        timestamp: 't',
        method: 'POST',
        path: '/p',
        appKey: live.appKey,
        appSecret: live.appSecret,
      );
      final lower = ZoneSigner.sign(
        nonce: 'n',
        timestamp: 't',
        method: 'post',
        path: '/p',
        appKey: live.appKey,
        appSecret: live.appSecret,
      );
      expect(lower, upper);
      expect(ZoneSigner.isWellFormedSignature(upper), isTrue);
      expect(upper.length, 44);
    });

    test('nonce：timestamp 前缀 + 16~20 位小写字母数字后缀', () {
      const ts = '1700000000000';
      final nonce = ZoneSigner.makeNonce(ts, random: Random(1));
      expect(nonce.startsWith(ts), isTrue);
      expect(nonce.length, 33);
      expect(
        RegExp(r'^[a-z0-9]{20}$').hasMatch(nonce.substring(ts.length)),
        isTrue,
      );
      final n16 =
          ZoneSigner.makeNonce(ts, randomLength: 16, random: Random(1));
      expect(n16.length, 29);
      expect(
        RegExp(r'^[a-z0-9]{16}$').hasMatch(n16.substring(ts.length)),
        isTrue,
      );
      // 越界参数夹到 16~20。
      expect(
        ZoneSigner.makeNonce(ts, randomLength: 4, random: Random(1)).length,
        13 + 16,
      );
      expect(
        ZoneSigner.makeNonce(ts, randomLength: 99, random: Random(1)).length,
        13 + 20,
      );
    });
  });

  group('ZoneConfig / 常量', () {
    test('默认 MG_APP（raw）；MG Live 预设可切换（bearer）；常量长度合法', () {
      final def = ZoneConfig.resolve();
      expect(def.preset.name, 'MG_APP');
      expect(def.preset.appKey, MgZonePresets.mgApp.appKey);
      expect(def.preset.appSecret, MgZonePresets.mgApp.appSecret);
      expect(def.nonceRandomLength, 16);
      expect(def.tokenStyle, ZoneTokenStyle.raw);

      final live = ZoneConfig.resolve(presetName: 'mg_live');
      expect(live.preset.name, 'MG Live');
      expect(live.appKey, MgZonePresets.mgLive.appKey);
      expect(live.appSecret, MgZonePresets.mgLive.appSecret);
      expect(live.nonceRandomLength, 20);
      expect(live.tokenStyle, ZoneTokenStyle.bearer);
      expect(live.appKey, isNot(def.appKey));
      expect(live.appSecret, isNot(def.appSecret));

      for (final p in [MgZonePresets.mgLive, MgZonePresets.mgApp]) {
        expect(p.appKey.length, 32, reason: p.name);
        expect(p.appSecret.length, 32, reason: p.name);
        expect(RegExp(r'^[0-9a-f]{32}$').hasMatch(p.appKey), isTrue);
        expect(RegExp(r'^[0-9a-f]{32}$').hasMatch(p.appSecret), isTrue);
        expect(p.nonceRandomLength, inInclusiveRange(16, 20));
      }
    });

    test('显式覆盖优先；token 样式 raw/bearer；已有 Bearer 不重复拼接', () {
      final custom = ZoneConfig.resolve(
        appKey: 'a' * 32,
        appSecret: 'b' * 32,
        tokenStyle: 'raw',
      );
      expect(custom.appKey, 'a' * 32);
      expect(custom.appSecret, 'b' * 32);
      expect(custom.tokenStyle, ZoneTokenStyle.raw);

      final bearer = ZoneConfig.resolve(tokenStyle: 'bearer');
      expect(bearer.authorizeToken('abc.def'), 'Bearer abc.def');
      expect(bearer.authorizeToken('Bearer abc.def'), 'Bearer abc.def');
      expect(bearer.authorizeToken('bearer abc.def'), 'bearer abc.def');
      expect(bearer.authorizeToken('  Bearer   x '), 'Bearer   x');
      expect(bearer.authorizeToken(''), '');
      expect(bearer.authorizeToken(null), '');

      final raw = ZoneConfig.resolve(tokenStyle: 'raw');
      expect(raw.authorizeToken('abc.def'), 'abc.def');
      expect(raw.authorizeToken('Bearer abc.def'), 'Bearer abc.def');

      // 未知 tokenStyle 回退预设默认（默认 MG_APP → raw；mg_live → bearer）。
      expect(
        ZoneConfig.resolve(tokenStyle: 'weird').tokenStyle,
        ZoneTokenStyle.raw,
      );
      expect(
        ZoneConfig.resolve(presetName: 'mg_live', tokenStyle: 'weird').tokenStyle,
        ZoneTokenStyle.bearer,
      );
    });

    test('所有端点均为 HTTPS；Banma 路径不含 /app-mp；Zone 路径以 / 开头', () {
      for (final host in const [
        MgHosts.banmaApi,
        MgHosts.legacyMp,
        MgHosts.zone,
      ]) {
        expect(host.startsWith('https://'), isTrue, reason: host);
        expect(host.endsWith('/'), isFalse, reason: host);
      }
      for (final path in const [
        MgApiPaths.loginV2,
        MgApiPaths.outsideServiceToken,
        MgApiPaths.findBoundVehicleList,
      ]) {
        expect(path.startsWith('/'), isFalse, reason: path);
        expect(path.contains('app-mp'), isFalse, reason: path);
      }
      for (final path in const [
        MgApiPaths.currentVehicle,
        MgApiPaths.vehicleStatus,
        MgApiPaths.energySummary,
        MgApiPaths.energyTrend,
        MgApiPaths.drivingBehavior,
        MgApiPaths.chargingBehavior,
      ]) {
        expect(path.startsWith('/'), isTrue, reason: path);
      }
      expect(
        MgApiPaths.energyConfigPath(code: 'NHSJ', vin: 'LSJDEM07A0A000001'),
        '/cid/dict-mode-config/find-config-By-function-code-vin/NHSJ/LSJDEM07A0A000001',
      );
      expect(
        MgApiPaths.energyAccumulatePath(vin: 'LSJDEM07A0A000001'),
        '/cid/comprehensive-data/find-accumulate-data/LSJDEM07A0A000001',
      );
    });
  });
}
