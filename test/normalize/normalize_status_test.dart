// 车况（VehicleStatus）归一化测试。
//
// 覆盖：data / data.result 包裹、候选键（含 Zone VehicleMappingDateBean 字段未公开时的
// 宽容解析）、胎压 kPa/bar 换算与边界、电量千分比、布尔多形态、温度、更新时间、
// 空数据与未知字段保留。

import 'package:flutter_test/flutter_test.dart';
import 'package:mg_go/models/vehicle_status.dart';
import 'package:mg_go/services/normalize/normalize.dart';

VehicleStatus parse(Map<String, dynamic> data) =>
    Normalize.vehicleStatus(<String, dynamic>{'code': 200, 'data': data});

void main() {
  group('基础字段与多形态解析', () {
    test('data 直接对象：电量/续航/里程/胎压/温度/布尔/状态码/更新时间/raw', () {
      final status = parse(<String, dynamic>{
        'vin': 'LSJDEM07A0A000001',
        'batteryPercent': '78',
        'enduranceMileage': '486',
        'totalMileage': '12,486',
        'tirePressure': <String, dynamic>{
          'frontLeft': '240',
          'frontRight': '245',
          'rearLeft': '2.35',
          'rearRight': '2.4bar',
        },
        'outsideTemperature': '8.5℃',
        'interiorTemperature': '21.5',
        'isLocked': '1',
        'doorsClosed': '1',
        'windowsClosed': '0',
        'trunkClosed': true,
        'isOnline': 'true',
        'isCharging': '0',
        'acOn': 'closed',
        'chargeState': '未充电',
        'powerMode': 'READY',
        'updateTime': '2026-12-30 18:30:00',
        'unknownExtra': <String, dynamic>{'a': 1},
      });

      expect(status.batteryPercent, 78);
      expect(status.rangeKm, 486);
      expect(status.odometerKm, 12486);
      expect(status.frontLeftTireBar, 2.4);
      expect(status.frontRightTireBar, 2.45);
      expect(status.rearLeftTireBar, 2.35);
      expect(status.rearRightTireBar, 2.4);
      expect(status.exteriorTempC, 8.5);
      expect(status.interiorTempC, 21.5);
      expect(status.isLocked, isTrue);
      expect(status.doorsClosed, isTrue);
      expect(status.windowsClosed, isFalse);
      expect(status.trunkClosed, isTrue);
      expect(status.isOnline, isTrue);
      expect(status.isCharging, isFalse);
      expect(status.acOn, isFalse, reason: 'acOn="closed" 表示空调关闭');
      expect(status.chargeStateRaw, '未充电');
      expect(status.powerModeRaw, 'READY');
      expect(status.updatedAt, DateTime(2026, 12, 30, 18, 30));
      expect(status.hasAnyData, isTrue);
      expect(status.raw['unknownExtra'], <String, dynamic>{'a': 1});
      expect(status.raw['vin'], 'LSJDEM07A0A000001');
    });

    test('data.result 包裹 + 别名键 + 嵌套容器（锁/门窗/空调/温度/充电）', () {
      final updatedMs = DateTime(2026, 12, 30, 18, 30).millisecondsSinceEpoch;
      final status = Normalize.vehicleStatus(<String, dynamic>{
        'resultCode': '0',
        'resultMsg': 'ok',
        'data': <String, dynamic>{
          'result': <String, dynamic>{
            'soc': '780',
            'range': ' 486 km',
            'odometer': '12,486.0 km',
            'frontLeftTirePressure': '240',
            'frontRightTirePressure': '2.45',
            'rearLeftTyrePressure': '235kPa',
            'rearRightTirePressure': '2.4 bar',
            'temperature': <String, dynamic>{
              'exterior': '-3.5℃',
              'interior': 22,
            },
            'lock': <String, dynamic>{'status': 'locked'},
            'door': <String, dynamic>{
              'frontLeft': 'closed',
              'frontRight': 'open',
            },
            'windowStatus': <String, dynamic>{
              'frontLeft': 'closed',
              'frontRight': 'closed',
              'rearLeft': 'closed',
              'rearRight': 'closed',
            },
            'trunk': <String, dynamic>{'status': 'open'},
            'onlineStatus': 'online',
            'chargeStatus': 'charging',
            'ac': <String, dynamic>{'status': 'on'},
            'chargingRemainingTime': '45分钟',
            'chargingPower': '7.0',
            'updateTime': updatedMs,
            'unknownField': 'keep',
          },
        },
      });

      expect(status.batteryPercent, 78, reason: 'soc=780 千分比 -> 78%');
      expect(status.rangeKm, 486);
      expect(status.odometerKm, 12486);
      expect(status.frontLeftTireBar, 2.4);
      expect(status.frontRightTireBar, 2.45);
      expect(status.rearLeftTireBar, 2.35);
      expect(status.rearRightTireBar, 2.4);
      expect(status.exteriorTempC, -3.5);
      expect(status.interiorTempC, 22);
      expect(status.isLocked, isTrue);
      expect(status.doorsClosed, isFalse, reason: '右前门 open -> 并非全部关闭');
      expect(status.windowsClosed, isTrue);
      expect(status.trunkClosed, isFalse);
      expect(status.isOnline, isTrue);
      expect(status.isCharging, isTrue);
      expect(status.acOn, isTrue);
      expect(status.chargingRemainingMinutes, 45);
      expect(status.chargingPowerKw, 7.0);
      expect(status.updatedAt, DateTime(2026, 12, 30, 18, 30));
      // raw 是解包后的内层对象，不包含外层信封字段。
      expect(status.raw['unknownField'], 'keep');
      expect(status.raw.containsKey('resultCode'), isFalse);
    });

    test('直接传入 data 载荷（不再包 data）同样可解析', () {
      final status = Normalize.vehicleStatus(<String, dynamic>{
        'soc': '78',
        'rangeKm': '400',
      });
      expect(status.batteryPercent, 78);
      expect(status.rangeKm, 400);
    });
  });

  group('电量百分比', () {
    test('0..100 原样；>100 且 <=1000 视为千分比 /10；其余 null', () {
      final cases = <Object, double?>{
        78: 78,
        78.5: 78.5,
        '78%': 78,
        ' 78.5 % ': 78.5,
        '0': 0,
        100: 100,
        '780': 78,
        '850': 85,
        '1000': 100,
        '1001': null,
        1500: null,
        '-5': null,
        '--': null,
        'N/A': null,
      };
      cases.forEach((input, expected) {
        final status = parse(<String, dynamic>{'batteryPercent': input});
        expect(status.batteryPercent, expected, reason: 'batteryPercent=$input');
      });
    });

    test('嵌套路径 battery.percent / battery.soc', () {
      expect(
        parse(<String, dynamic>{
          'battery': <String, dynamic>{'percent': 55},
        }).batteryPercent,
        55,
      );
      expect(
        parse(<String, dynamic>{
          'battery': <String, dynamic>{'soc': '780'},
        }).batteryPercent,
        78,
      );
      expect(
        parse(<String, dynamic>{
          'batteryInfo': <String, dynamic>{'level': '64.5'},
        }).batteryPercent,
        64.5,
      );
    });
  });

  group('胎压', () {
    test('>20 视为 kPa 转 bar，<=10 视为 bar；10~20 无法判断为 null；0/异常为 null', () {
      final status = parse(<String, dynamic>{
        'tirePressure': <String, dynamic>{
          'frontLeft': 15,
          'frontRight': 2400,
          'rearLeft': 0,
          'rearRight': '2.4',
        },
      });
      expect(status.frontLeftTireBar, isNull, reason: '15 处于 10~20 无法判断');
      expect(status.frontRightTireBar, isNull, reason: '2400 kPa -> 24 bar 超范围');
      expect(status.rearLeftTireBar, isNull, reason: '0 视为缺失');
      expect(status.rearRightTireBar, 2.4);
    });

    test('平铺候选键 + 值/键单位提示（kPa/bar）', () {
      final status = parse(<String, dynamic>{
        'frontLeftTirePressure': '240 kPa',
        'frontRightTirePressure': '2.45 bar',
        'rearLeftTirePressureKpa': '235',
        'rearRightTirePressureBar': '2.40',
      });
      expect(status.frontLeftTireBar, 2.4);
      expect(status.frontRightTireBar, 2.45);
      expect(status.rearLeftTireBar, 2.35);
      expect(status.rearRightTireBar, 2.4);
    });

    test('容器映射：{tirePressure: {frontLeft: 240, ...}}', () {
      final status = parse(<String, dynamic>{
        'tirePressure': <String, dynamic>{
          'frontLeft': '240',
          'frontRight': '245',
          'rearLeft': '235',
          'rearRight': '240',
        },
      });
      expect(status.tireBars, <double>[2.4, 2.45, 2.35, 2.4]);
    });

    test('容器映射两层：{tirePressure: {frontLeft: {pressure: 240}, ...}}', () {
      final status = parse(<String, dynamic>{
        'tirePressure': <String, dynamic>{
          'frontLeft': <String, dynamic>{'pressure': '240'},
          'frontRight': <String, dynamic>{'value': '2.45'},
          'rearLeft': <String, dynamic>{'pressure': 235},
          'rearRight': <String, dynamic>{'pressure': '2.4'},
        },
      });
      expect(status.tireBars, <double>[2.4, 2.45, 2.35, 2.4]);
    });

    test('列表形式 tyreList（FL/FR/左后/rr + pressure）', () {
      final status = parse(<String, dynamic>{
        'tyreList': <Map<String, dynamic>>[
          <String, dynamic>{'position': 'FL', 'pressure': 240},
          <String, dynamic>{'position': 'FR', 'pressure': '2.45'},
          <String, dynamic>{'position': '左后', 'pressure': '235'},
          <String, dynamic>{'position': 'rr', 'pressure': 240},
        ],
      });
      expect(status.tireBars, <double>[2.4, 2.45, 2.35, 2.4]);
    });
  });

  group('布尔/状态词', () {
    test('isLocked 兼容 true/false、"1"/"0"、locked/unlocked、open/closed、中文', () {
      final cases = <Object, bool?>{
        true: true,
        '1': true,
        'locked': true,
        'LOCKED': true,
        'closed': true,
        '已锁': true,
        '锁车': true,
        false: false,
        '0': false,
        'unlocked': false,
        'open': false,
        '未锁': false,
        '2': null,
        'unknown': null,
      };
      cases.forEach((input, expected) {
        expect(
          parse(<String, dynamic>{'isLocked': input}).isLocked,
          expected,
          reason: 'isLocked=$input',
        );
      });
    });

    test('门/窗/后备箱关闭状态：closed/open、true/false、1/0、已关闭/打开', () {
      final keys = <String>['doorsClosed', 'windowsClosed', 'trunkClosed'];
      for (final key in keys) {
        final cases = <Object, bool?>{
          true: true,
          '1': true,
          'closed': true,
          '已关闭': true,
          false: false,
          '0': false,
          'open': false,
          '打开': false,
          '开启': false,
          '2': null,
          'unknown': null,
        };
        cases.forEach((input, expected) {
          final status = parse(<String, dynamic>{key: input});
          final actual = switch (key) {
            'doorsClosed' => status.doorsClosed,
            'windowsClosed' => status.windowsClosed,
            _ => status.trunkClosed,
          };
          expect(actual, expected, reason: '$key=$input');
        });
      }
    });

    test('门/窗/后备箱的 open 语义候选键取反', () {
      expect(parse(<String, dynamic>{'doorOpen': true}).doorsClosed, isFalse);
      expect(parse(<String, dynamic>{'doorOpen': false}).doorsClosed, isTrue);
      expect(
        parse(<String, dynamic>{'windowsOpen': 'open'}).windowsClosed,
        isFalse,
      );
      expect(
        parse(<String, dynamic>{'trunkOpen': 'closed'}).trunkClosed,
        isTrue,
      );
    });

    test('容器形式：door/window/trunk 映射或列表', () {
      expect(
        parse(<String, dynamic>{
          'doors': <String, dynamic>{
            'frontLeft': 'closed',
            'frontRight': 'closed',
            'rearLeft': 'closed',
            'rearRight': 'closed',
          },
        }).doorsClosed,
        isTrue,
      );
      expect(
        parse(<String, dynamic>{
          'windows': <Map<String, dynamic>>[
            <String, dynamic>{'position': 'frontLeft', 'status': 'closed'},
            <String, dynamic>{'position': 'frontRight', 'status': 'open'},
          ],
        }).windowsClosed,
        isFalse,
      );
      // 容器里只出现锁车状态，不应被当作“车门已关”。
      final lockOnly = parse(<String, dynamic>{
        'doors': <String, dynamic>{'lockStatus': 'locked'},
      });
      expect(lockOnly.doorsClosed, isNull);
      // 后备箱容器 status=closed/open。
      expect(
        parse(<String, dynamic>{
          'trunk': <String, dynamic>{'status': 'closed'},
        }).trunkClosed,
        isTrue,
      );
      expect(
        parse(<String, dynamic>{
          'trunk': <String, dynamic>{'status': 'open'},
        }).trunkClosed,
        isFalse,
      );
    });

    test('候选键值无法判断时继续尝试下一个候选键', () {
      final status = parse(<String, dynamic>{
        'lockStatus': '2',
        'carLockStatus': '1',
      });
      expect(status.isLocked, isTrue);
    });

    test('isOnline 兼容 online/offline、1/0、true/false、中文', () {
      final cases = <Object, bool?>{
        true: true,
        '1': true,
        'online': true,
        'ONLINE': true,
        '在线': true,
        false: false,
        '0': false,
        'offline': false,
        '离线': false,
        '2': null,
      };
      cases.forEach((input, expected) {
        expect(
          parse(<String, dynamic>{'isOnline': input}).isOnline,
          expected,
          reason: 'isOnline=$input',
        );
      });
      expect(
        parse(<String, dynamic>{'onlineStatus': '离线'}).isOnline,
        isFalse,
      );
    });

    test('isCharging 兼容 charging/not_charging、中文、1/0；未知码为 null', () {
      final cases = <Object, bool?>{
        true: true,
        '1': true,
        'CHARGING': true,
        'charging': true,
        '充电中': true,
        '正在充电': true,
        false: false,
        '0': false,
        'NOT_CHARGING': false,
        'not charging': false,
        '未充电': false,
        '充电完成': false,
        '2': null,
        'UNKNOWN': null,
      };
      cases.forEach((input, expected) {
        expect(
          parse(<String, dynamic>{'isCharging': input}).isCharging,
          expected,
          reason: 'isCharging=$input',
        );
      });
      expect(
        parse(<String, dynamic>{'chargeStatus': 'charging'}).isCharging,
        isTrue,
      );
      // 未知状态码同时保留 raw，不猜布尔。
      final unknown = parse(<String, dynamic>{'chargeState': '3'});
      expect(unknown.isCharging, isNull);
      expect(unknown.chargeStateRaw, '3');
    });

    test('acOn 兼容 on/off、open/closed、1/0、中文', () {
      final cases = <Object, bool?>{
        true: true,
        '1': true,
        'on': true,
        'ON': true,
        '开启': true,
        false: false,
        '0': false,
        'off': false,
        'closed': false,
        '关闭': false,
        '2': null,
      };
      cases.forEach((input, expected) {
        expect(
          parse(<String, dynamic>{'acOn': input}).acOn,
          expected,
          reason: 'acOn=$input',
        );
      });
      expect(
        parse(<String, dynamic>{
          'ac': <String, dynamic>{'status': 'on'},
        }).acOn,
        isTrue,
      );
    });
  });

  group('充电剩余时间与功率', () {
    test('充电剩余时间：分钟/小时/秒/通用键/容器', () {
      expect(
        parse(<String, dynamic>{'chargingRemainingTime': '45'})
            .chargingRemainingMinutes,
        45,
      );
      expect(
        parse(<String, dynamic>{'remainingChargingTime': 2700})
            .chargingRemainingMinutes,
        45,
        reason: '含义模糊且 >1440 的值按秒处理',
      );
      expect(
        parse(<String, dynamic>{'chargingRemainingSeconds': '2700'})
            .chargingRemainingMinutes,
        45,
      );
      expect(
        parse(<String, dynamic>{'chargingRemainingHours': '1.5'})
            .chargingRemainingMinutes,
        90,
      );
      expect(
        parse(<String, dynamic>{
          'charging': <String, dynamic>{'remainingTime': 30},
        }).chargingRemainingMinutes,
        30,
      );
      expect(
        parse(<String, dynamic>{'chargingRemainingMinutes': '0'})
            .chargingRemainingMinutes,
        0,
      );
      expect(
        parse(<String, dynamic>{'chargingRemainingTime': '--'})
            .chargingRemainingMinutes,
        isNull,
      );
    });

    test('充电功率：kW、W、通用键启发式与容器', () {
      expect(parse(<String, dynamic>{'chargingPower': 7000}).chargingPowerKw, 7);
      expect(parse(<String, dynamic>{'chargingPower': 7.2}).chargingPowerKw, 7.2);
      expect(
        parse(<String, dynamic>{'chargingPowerKw': '6.6'}).chargingPowerKw,
        6.6,
      );
      expect(
        parse(<String, dynamic>{'chargingPowerW': '11000'}).chargingPowerKw,
        11,
      );
      expect(
        parse(<String, dynamic>{
          'charging': <String, dynamic>{'power': 7000},
        }).chargingPowerKw,
        7,
      );
      expect(
        parse(<String, dynamic>{'chargingPower': '--'}).chargingPowerKw,
        isNull,
      );
    });
  });

  group('更新时间', () {
    test('ISO / 空格日期 / 斜杠 / 紧凑格式 / 秒与毫秒时间戳', () {
      final expected = DateTime(2026, 12, 30, 18, 30);
      final inputs = <Object>[
        '2026-12-30T18:30:00',
        '2026-12-30 18:30:00',
        '2026/12/30 18:30',
        '20261230183000',
        expected.millisecondsSinceEpoch,
        expected.millisecondsSinceEpoch ~/ 1000,
      ];
      for (final input in inputs) {
        final status = parse(<String, dynamic>{'updateTime': input});
        expect(status.updatedAt, expected, reason: 'updateTime=$input');
      }
    });

    test('非法时间返回 null，其余字段照常解析', () {
      final status = parse(<String, dynamic>{
        'updateTime': '--',
        'soc': '50',
      });
      expect(status.updatedAt, isNull);
      expect(status.batteryPercent, 50);
    });
  });

  group('空数据与 raw 保留', () {
    test('data == null / 空对象 / 无数据标志', () {
      final empty = Normalize.vehicleStatus(<String, dynamic>{
        'code': 200,
        'data': null,
      });
      expect(empty.hasAnyData, isFalse);
      expect(empty.raw, isEmpty);
      expect(empty.batteryPercent, isNull);

      final none = Normalize.vehicleStatus(<String, dynamic>{});
      expect(none.hasAnyData, isFalse);
      expect(none.raw, isEmpty);
    });

    test('isHasData == 0 时所有业务字段为 null，但 raw 保留载荷', () {
      final status = parse(<String, dynamic>{
        'isHasData': 0,
        'batteryPercent': '78',
        'updateTime': '2026-12-30 18:30:00',
        'mystery': 'x',
      });
      expect(status.hasAnyData, isFalse);
      expect(status.batteryPercent, isNull);
      expect(status.updatedAt, isNull);
      expect(status.raw['mystery'], 'x');
      expect(status.raw['isHasData'], 0);
    });

    test('只有未知字段时业务字段全为 null，未知字段保留在 raw', () {
      final status = parse(<String, dynamic>{
        'someFutureField': <String, dynamic>{'nested': true},
        'another': 'value',
      });
      expect(status.hasAnyData, isFalse);
      expect(status.batteryPercent, isNull);
      expect(status.rangeKm, isNull);
      expect(status.isLocked, isNull);
      expect(status.updatedAt, isNull);
      expect(status.raw['someFutureField'], <String, dynamic>{'nested': true});
      expect(status.raw['another'], 'value');
    });
  });
}
