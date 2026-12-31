import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mg_go/models/energy_models.dart';
import 'package:mg_go/models/raw_record.dart';
import 'package:mg_go/models/vehicle.dart';
import 'package:mg_go/models/vehicle_status.dart';
import 'package:mg_go/services/storage/database_service.dart';
import 'package:mg_go/services/storage/storage_keys.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart' as ffi;

const String kVin = 'LSJDEM07A0A000001';
const String kVin2 = 'LSJDEM07A0A000002';
const String kMonth = '2026-12';

RawRecord buildRaw({
  required String source,
  required String bizKey,
  String? vin,
  String payload = '{"code":200,"data":{"ok":true}}',
  required DateTime fetchedAt,
}) =>
    RawRecord(
      source: source,
      bizKey: bizKey,
      vin: vin,
      payload: payload,
      fetchedAt: fetchedAt,
    );

VehicleStatus buildFullStatus() => VehicleStatus(
      batteryPercent: 78.5,
      rangeKm: 412,
      odometerKm: 12345.6,
      frontLeftTireBar: 2.4,
      frontRightTireBar: 2.45,
      rearLeftTireBar: 2.3,
      rearRightTireBar: 2.35,
      exteriorTempC: 18.5,
      interiorTempC: 22,
      isLocked: true,
      doorsClosed: true,
      windowsClosed: false,
      trunkClosed: true,
      isOnline: true,
      isCharging: true,
      acOn: false,
      chargingRemainingMinutes: 45,
      chargingPowerKw: 6.8,
      chargeStateRaw: '1',
      powerModeRaw: '2',
      updatedAt: DateTime.utc(2026, 12, 30, 11, 22, 33),
      raw: <String, dynamic>{
        'battery': <String, dynamic>{'percent': 78.5, 'range': '412'},
        'tags': <String>['demo', 'sample'],
        'nested': <String, dynamic>{'charging': true, 'level': 2},
      },
    );

EnergyMonthBundle buildFullBundle({
  String vin = kVin,
  String month = kMonth,
}) =>
    EnergyMonthBundle(
      vin: vin,
      month: month,
      config: EnergyConfig(
        energyType: '0',
        energyTypeLabel: 'AP4EM · 纯电',
        isAiSmartDriving: true,
        dataSource: 'vehicle',
        hasData: true,
        raw: <String, dynamic>{'energyType': '0', 'dataSource': 'vehicle'},
      ),
      accumulate: EnergyAccumulate(
        totalDistanceKm: 1234.5,
        totalEnergyKwh: 200.1,
        totalChargeKwh: 180.2,
        avgConsumptionKwhPer100Km: 16.2,
        updatedAt: DateTime.utc(2026, 12, 30, 12),
        hasData: true,
        raw: <String, dynamic>{'sumElc': '200.1'},
      ),
      summary: EnergySummary(
        month: month,
        distanceKm: 520.5,
        energyKwh: 86.4,
        chargeKwh: 70,
        avgConsumptionKwhPer100Km: 16.6,
        avgSpeedKmh: 32.4,
        maxSpeedKmh: 108,
        rapidAccelCount: 5,
        rapidDecelCount: 2,
        rapidTurnCount: 1,
        activeDays: 18,
        chargeDurationHours: 8.5,
        chargeCount: 4,
        aiDrivingKm: 120,
        drivingDurationMinutes: 900,
        oilLiters: null,
        raw: <String, dynamic>{'ecPer100kmAvg': '16.6', 'sumElc': '86.4'},
      ),
      trend: EnergyTrend(
        days: <EnergyDay>[
          EnergyDay(
            date: DateTime(2026, 12, 1),
            distanceKm: 30.2,
            energyKwh: 5.1,
            chargeKwh: 0,
            avgConsumptionKwhPer100Km: 16.9,
            raw: <String, dynamic>{'pt': '20261201'},
          ),
          EnergyDay(
            date: DateTime(2026, 12, 2),
            distanceKm: 0,
            chargeKwh: 12.5,
            chargeDurationHours: 2,
          ),
        ],
      ),
      breakdown: const EnergyBreakdown(
        segments: <EnergySegment>[
          EnergySegment(label: '行驶', value: 60.2),
          EnergySegment(label: '空调', value: 8.1, colorIndex: 1),
        ],
        hasData: true,
        estimated: true,
      ),
      driving: DrivingBehavior(
        month: month,
        distanceKm: 520.5,
        maxSpeedKmh: 108,
        rapidAccelCount: 5,
        aiDrivingKm: 120,
        aiDrivingRatio: 0.23,
        raw: <String, dynamic>{'rapidAccelsCnt': '5'},
      ),
      charging: ChargingBehavior(
        month: month,
        chargeCount: 4,
        chargedKwh: 70,
        chargeDurationHours: 8.5,
        fastCount: 1,
        slowCount: 3,
        chargeDays: 6,
        maxPowerKw: 7,
        raw: <String, dynamic>{'chargeMonth': '70'},
      ),
      rawResponses: <String, Map<String, dynamic>>{
        'summary': <String, dynamic>{
          'code': 200,
          'data': <String, dynamic>{'ecPer100kmAvg': '16.6'},
        },
        'trend': <String, dynamic>{
          'code': 200,
          'data': <String, dynamic>{'dayInfo': <dynamic>[]},
        },
      },
      fetchedAt: DateTime.utc(2026, 12, 30, 12, 30),
      partial: false,
      warnings: const <String>['示例警告'],
    );

List<Vehicle> buildVehicles() => <Vehicle>[
      const Vehicle(
        vin: kVin,
        modelName: 'MG 07 610 旗舰版',
        seriesName: 'MG 07',
        plateNumber: '沪A·D0707',
        relation: '1',
        source: 'zone',
        raw: <String, dynamic>{
          'vin': kVin,
          'modelName': 'MG 07 610 旗舰版',
          'extra': <dynamic>[1, 2],
        },
      ),
      const Vehicle(
        vin: kVin2,
        modelName: 'MG 07 845 旗舰版',
        seriesName: 'MG 07',
        plateNumber: '沪A·D0708',
        relation: '2',
        source: 'zone',
      ),
    ];

void main() {
  group('DatabaseService（内存模式）', () {
    late DatabaseService db;

    setUp(() async {
      db = await DatabaseService.inMemory();
    });

    tearDown(() async {
      await db.close();
    });

    test('inMemory() 已初始化，init() 幂等', () async {
      await db.init();
      await db.init();
      expect(await db.listRawRecords(), isEmpty);
      expect(await db.loadVehicles(), isEmpty);
    });

    test('未显式 init() 的实例在首个读写时按需打开', () async {
      final lazy = DatabaseService(
        pathOverride: ffi.inMemoryDatabasePath,
        factory: ffi.databaseFactoryFfi,
      );
      addTearDown(lazy.close);
      await lazy.upsertRawRecord(
        buildRaw(
          source: 'status',
          bizKey: 'lazy-open',
          vin: kVin,
          fetchedAt: DateTime(2026, 12, 30, 10),
        ),
      );
      expect((await lazy.listRawRecords()).single.bizKey, 'lazy-open');
      await lazy.init();
      expect(await lazy.listRawRecords(), hasLength(1));
    });

    group('raw_records', () {
      test('upsert 后按原字段往返（中文/嵌套 payload、本地时间完整保留）', () async {
        final fetchedAt = DateTime(2026, 12, 30, 12, 0, 5);
        final record = buildRaw(
          source: 'status',
          bizKey: 'status:$kVin',
          vin: kVin,
          payload: '{"code":200,"data":{"msg":"电量 80%","nested":[1,2,3]}}',
          fetchedAt: fetchedAt,
        );
        await db.upsertRawRecord(record);
        final rows = await db.listRawRecords();
        expect(rows, hasLength(1));
        final loaded = rows.single;
        expect(loaded.id, isNotNull);
        expect(loaded.id, greaterThan(0));
        expect(loaded.source, 'status');
        expect(loaded.bizKey, 'status:$kVin');
        expect(loaded.vin, kVin);
        expect(loaded.payload, record.payload);
        expect(loaded.fetchedAt, fetchedAt);
        expect(loaded.fetchedAt.isUtc, isFalse);
      });

      test('相同 (source, bizKey) 幂等 UPSERT：更新字段且保留 id', () async {
        final first = buildRaw(
          source: 'energy.summary',
          bizKey: '$kVin:$kMonth',
          vin: kVin,
          payload: '{"data":{"distanceKm":"500"}}',
          fetchedAt: DateTime(2026, 12, 30, 10),
        );
        await db.upsertRawRecord(first);
        final idBefore = (await db.listRawRecords()).single.id;

        final second = buildRaw(
          source: 'energy.summary',
          bizKey: '$kVin:$kMonth',
          vin: kVin2,
          payload: '{"data":{"distanceKm":"520.5"}}',
          fetchedAt: DateTime(2026, 12, 30, 11),
        );
        await db.upsertRawRecord(second);

        final rows = await db.listRawRecords();
        expect(rows, hasLength(1));
        expect(rows.single.id, idBefore);
        expect(rows.single.source, 'energy.summary');
        expect(rows.single.bizKey, '$kVin:$kMonth');
        expect(rows.single.vin, kVin2);
        expect(rows.single.payload, second.payload);
        expect(rows.single.fetchedAt, DateTime(2026, 12, 30, 11));
      });

      test('source 或 bizKey 任一不同即为不同记录', () async {
        final base = DateTime(2026, 12, 30, 8);
        await db.upsertRawRecord(
          buildRaw(
            source: 'status',
            bizKey: 'shared-key',
            vin: kVin,
            fetchedAt: base.add(const Duration(minutes: 1)),
          ),
        );
        await db.upsertRawRecord(
          buildRaw(
            source: 'energy.summary',
            bizKey: 'shared-key',
            vin: kVin,
            fetchedAt: base.add(const Duration(minutes: 2)),
          ),
        );
        await db.upsertRawRecord(
          buildRaw(
            source: 'status',
            bizKey: 'other-key',
            vin: kVin,
            fetchedAt: base.add(const Duration(minutes: 3)),
          ),
        );
        final rows = await db.listRawRecords();
        expect(rows, hasLength(3));
        expect(
          rows.map((r) => '${r.source}|${r.bizKey}').toSet(),
          <String>{
            'status|shared-key',
            'energy.summary|shared-key',
            'status|other-key',
          },
        );
      });

      test('listRawRecords 按 fetched_at 降序', () async {
        final base = DateTime(2026, 12, 30, 8);
        await db.upsertRawRecord(
          buildRaw(
            source: 'status',
            bizKey: 'r1',
            vin: kVin,
            fetchedAt: base.add(const Duration(hours: 2)),
          ),
        );
        await db.upsertRawRecord(
          buildRaw(
            source: 'status',
            bizKey: 'r2',
            vin: kVin,
            fetchedAt: base.add(const Duration(hours: 5)),
          ),
        );
        await db.upsertRawRecord(
          buildRaw(
            source: 'status',
            bizKey: 'r3',
            vin: kVin,
            fetchedAt: base.add(const Duration(hours: 1)),
          ),
        );
        await db.upsertRawRecord(
          buildRaw(
            source: 'status',
            bizKey: 'r4',
            vin: kVin,
            fetchedAt: base.add(const Duration(hours: 3)),
          ),
        );
        final rows = await db.listRawRecords();
        expect(rows.map((r) => r.bizKey).toList(), <String>[
          'r2',
          'r4',
          'r1',
          'r3',
        ]);
      });

      test('listRawRecords 支持 vin/source 过滤与 limit', () async {
        final base = DateTime(2026, 12, 30, 8);
        await db.upsertRawRecord(
          buildRaw(
            source: 'status',
            bizKey: 'v1-status',
            vin: 'VIN1',
            payload: '{"p":1}',
            fetchedAt: base.add(const Duration(hours: 2)),
          ),
        );
        await db.upsertRawRecord(
          buildRaw(
            source: 'energy.summary',
            bizKey: 'v1-summary',
            vin: 'VIN1',
            payload: '{"p":2}',
            fetchedAt: base.add(const Duration(hours: 4)),
          ),
        );
        await db.upsertRawRecord(
          buildRaw(
            source: 'energy.trend',
            bizKey: 'v1-trend',
            vin: 'VIN1',
            payload: '{"p":3}',
            fetchedAt: base.add(const Duration(hours: 3)),
          ),
        );
        await db.upsertRawRecord(
          buildRaw(
            source: 'status',
            bizKey: 'v2-status',
            vin: 'VIN2',
            payload: '{"p":4}',
            fetchedAt: base.add(const Duration(hours: 5)),
          ),
        );
        await db.upsertRawRecord(
          buildRaw(
            source: 'energy.summary',
            bizKey: 'v2-summary',
            vin: 'VIN2',
            payload: '{"p":5}',
            fetchedAt: base.add(const Duration(hours: 1)),
          ),
        );

        List<String> keys(List<RawRecord> rows) =>
            rows.map((r) => r.bizKey).toList();

        expect(keys(await db.listRawRecords()), <String>[
          'v2-status',
          'v1-summary',
          'v1-trend',
          'v1-status',
          'v2-summary',
        ]);
        expect(keys(await db.listRawRecords(vin: 'VIN1')), <String>[
          'v1-summary',
          'v1-trend',
          'v1-status',
        ]);
        expect(keys(await db.listRawRecords(source: 'status')), <String>[
          'v2-status',
          'v1-status',
        ]);
        expect(
          keys(
            await db.listRawRecords(vin: 'VIN1', source: 'energy.summary'),
          ),
          <String>['v1-summary'],
        );
        expect(
          await db.listRawRecords(vin: 'VIN1', source: 'status'),
          hasLength(1),
        );
        expect(
          await db.listRawRecords(vin: 'VIN1', source: 'energy.trend'),
          hasLength(1),
        );
        expect(
          await db.listRawRecords(vin: 'VIN1', source: 'vehicles'),
          isEmpty,
        );
        expect(await db.listRawRecords(vin: 'UNKNOWN'), isEmpty);
        expect(await db.listRawRecords(source: 'unknown'), isEmpty);

        expect(keys(await db.listRawRecords(limit: 2)), <String>[
          'v2-status',
          'v1-summary',
        ]);
        expect(
          keys(await db.listRawRecords(vin: 'VIN1', limit: 2)),
          <String>['v1-summary', 'v1-trend'],
        );
        expect(await db.listRawRecords(limit: 99), hasLength(5));
        expect(await db.listRawRecords(limit: 0), isEmpty);
        expect(await db.listRawRecords(limit: -3), isEmpty);
      });

      test('deleteRawRecords 支持按 source / vin / 组合 / 全部删除', () async {
        Future<void> seed() async {
          final base = DateTime(2026, 12, 30, 8);
          await db.upsertRawRecord(
            buildRaw(
              source: 'status',
              bizKey: 'v1-status',
              vin: 'VIN1',
              fetchedAt: base,
            ),
          );
          await db.upsertRawRecord(
            buildRaw(
              source: 'energy.summary',
              bizKey: 'v1-summary',
              vin: 'VIN1',
              fetchedAt: base.add(const Duration(minutes: 1)),
            ),
          );
          await db.upsertRawRecord(
            buildRaw(
              source: 'status',
              bizKey: 'v2-status',
              vin: 'VIN2',
              fetchedAt: base.add(const Duration(minutes: 2)),
            ),
          );
          await db.upsertRawRecord(
            buildRaw(
              source: 'energy.summary',
              bizKey: 'v2-summary',
              vin: 'VIN2',
              fetchedAt: base.add(const Duration(minutes: 3)),
            ),
          );
          await db.upsertRawRecord(
            buildRaw(
              source: 'vehicles',
              bizKey: 'all',
              fetchedAt: base.add(const Duration(minutes: 4)),
            ),
          );
        }

        Future<Set<String>> keys() async =>
            (await db.listRawRecords()).map((r) => r.bizKey).toSet();

        await seed();
        expect(await keys(), hasLength(5));

        await db.deleteRawRecords(source: 'status');
        expect(await keys(), <String>{
          'v1-summary',
          'v2-summary',
          'all',
        });

        // vin 过滤不会误删 vin 为 NULL 的记录。
        await db.deleteRawRecords(vin: 'VIN1');
        expect(await keys(), <String>{'v2-summary', 'all'});

        await db.deleteRawRecords(source: 'energy.summary', vin: 'VIN2');
        expect(await keys(), <String>{'all'});

        await db.deleteRawRecords(source: 'no-such-source');
        await db.deleteRawRecords(vin: 'NO-SUCH-VIN');
        expect(await keys(), <String>{'all'});

        await db.deleteRawRecords();
        expect(await keys(), isEmpty);

        // 空表删除不抛错。
        await db.deleteRawRecords();
        await db.deleteRawRecords(source: 'status');
        expect(await db.listRawRecords(), isEmpty);

        // 删除后可重新写入。
        await seed();
        expect(await keys(), hasLength(5));
      });

      test('fetchedAt 的 UTC 与微秒精度原样往返', () async {
        final utc = DateTime.utc(2026, 12, 30, 12, 0, 0, 123, 456);
        final local = DateTime(2026, 12, 30, 20, 0, 0, 123, 456);
        await db.upsertRawRecord(
          buildRaw(
            source: 'status',
            bizKey: 'utc',
            vin: kVin,
            fetchedAt: utc,
          ),
        );
        await db.upsertRawRecord(
          buildRaw(
            source: 'status',
            bizKey: 'local',
            vin: kVin,
            fetchedAt: local,
          ),
        );
        final rows = await db.listRawRecords();
        final byKey = {for (final r in rows) r.bizKey: r};
        expect(byKey['utc']!.fetchedAt, utc);
        expect(byKey['utc']!.fetchedAt.isUtc, isTrue);
        expect(byKey['local']!.fetchedAt, local);
        expect(byKey['local']!.fetchedAt.isUtc, isFalse);
      });
    });

    group('status snapshot', () {
      test('完整车况快照往返（含 raw、false 布尔、null 与 UTC 时间）', () async {
        final status = buildFullStatus();
        await db.saveStatusSnapshot(kVin, status);
        final loaded = await db.loadStatusSnapshot(kVin);
        expect(loaded, isNotNull);
        expect(loaded!.toJson(), equals(status.toJson()));
        expect(loaded.batteryPercent, 78.5);
        expect(loaded.rangeKm, 412);
        expect(loaded.odometerKm, 12345.6);
        expect(loaded.frontLeftTireBar, 2.4);
        expect(loaded.frontRightTireBar, 2.45);
        expect(loaded.rearLeftTireBar, 2.3);
        expect(loaded.rearRightTireBar, 2.35);
        expect(loaded.exteriorTempC, 18.5);
        expect(loaded.interiorTempC, 22);
        expect(loaded.isLocked, isTrue);
        expect(loaded.doorsClosed, isTrue);
        expect(loaded.windowsClosed, isFalse);
        expect(loaded.trunkClosed, isTrue);
        expect(loaded.isOnline, isTrue);
        expect(loaded.isCharging, isTrue);
        expect(loaded.acOn, isFalse);
        expect(loaded.chargingRemainingMinutes, 45);
        expect(loaded.chargingPowerKw, 6.8);
        expect(loaded.chargeStateRaw, '1');
        expect(loaded.powerModeRaw, '2');
        expect(loaded.updatedAt, DateTime.utc(2026, 12, 30, 11, 22, 33));
        expect(loaded.raw, equals(status.raw));
        expect(loaded.hasAnyData, isTrue);
      });

      test('缺失字段保持 null（不硬造数据）', () async {
        const status = VehicleStatus(batteryPercent: 50);
        await db.saveStatusSnapshot(kVin, status);
        final loaded = await db.loadStatusSnapshot(kVin);
        expect(loaded, isNotNull);
        expect(loaded!.batteryPercent, 50);
        expect(loaded.rangeKm, isNull);
        expect(loaded.odometerKm, isNull);
        expect(loaded.frontLeftTireBar, isNull);
        expect(loaded.isLocked, isNull);
        expect(loaded.isCharging, isNull);
        expect(loaded.updatedAt, isNull);
        expect(loaded.raw, isEmpty);
        expect(loaded.toJson(), equals(status.toJson()));
      });

      test('覆盖写且按 vin 隔离；未保存的 vin 返回 null', () async {
        await db.saveStatusSnapshot(
          kVin,
          const VehicleStatus(batteryPercent: 80, rangeKm: 400),
        );
        await db.saveStatusSnapshot(
          kVin2,
          const VehicleStatus(batteryPercent: 55, rangeKm: 260),
        );
        await db.saveStatusSnapshot(
          kVin,
          const VehicleStatus(batteryPercent: 62, rangeKm: 310),
        );
        final first = await db.loadStatusSnapshot(kVin);
        final second = await db.loadStatusSnapshot(kVin2);
        expect(first!.batteryPercent, 62);
        expect(first.rangeKm, 310);
        expect(first.isLocked, isNull);
        expect(second!.batteryPercent, 55);
        expect(second.rangeKm, 260);
        expect(await db.loadStatusSnapshot('UNKNOWNVIN'), isNull);
      });
    });

    group('energy bundle', () {
      test('完整月度能耗包往返（含 rawResponses、warnings、null 可选块）', () async {
        final bundle = buildFullBundle();
        await db.saveEnergyBundle(bundle);
        final loaded = await db.loadEnergyBundle(kVin, kMonth);
        expect(loaded, isNotNull);
        expect(loaded!.toJson(), equals(bundle.toJson()));
        expect(loaded.vin, kVin);
        expect(loaded.month, kMonth);
        expect(loaded.summary!.distanceKm, 520.5);
        expect(loaded.trend.days, hasLength(2));
        expect(loaded.trend.days.first.date, DateTime(2026, 12, 1));
        expect(loaded.breakdown.segments, hasLength(2));
        expect(loaded.breakdown.estimated, isTrue);
        expect(loaded.driving!.rapidAccelCount, 5);
        expect(loaded.charging!.chargeCount, 4);
        expect(loaded.rawResponses.keys,
            containsAll(<String>['summary', 'trend']));
        expect(loaded.fetchedAt, DateTime.utc(2026, 12, 30, 12, 30));
        expect(loaded.warnings, <String>['示例警告']);
        expect(loaded.partial, isFalse);
        expect(loaded.hasData, isTrue);
      });

      test('最小能耗包往返（summary/driving/charging 为 null）', () async {
        final bundle = EnergyMonthBundle(
          vin: kVin,
          month: '2026-01',
          config: const EnergyConfig(),
          accumulate: const EnergyAccumulate(),
          fetchedAt: DateTime(2026, 1, 31, 23, 59),
        );
        await db.saveEnergyBundle(bundle);
        final loaded = await db.loadEnergyBundle(kVin, '2026-01');
        expect(loaded, isNotNull);
        expect(loaded!.toJson(), equals(bundle.toJson()));
        expect(loaded.summary, isNull);
        expect(loaded.driving, isNull);
        expect(loaded.charging, isNull);
        expect(loaded.trend.days, isEmpty);
        expect(loaded.rawResponses, isEmpty);
        expect(loaded.warnings, isEmpty);
        expect(loaded.partial, isFalse);
        expect(loaded.hasData, isFalse);
      });

      test('不同 vin / month 互相隔离，可覆盖写', () async {
        final dec = buildFullBundle();
        final nov = buildFullBundle(month: '2026-11');
        final otherVin = buildFullBundle(vin: kVin2);
        await db.saveEnergyBundle(dec);
        await db.saveEnergyBundle(nov);
        await db.saveEnergyBundle(otherVin);

        expect(
          (await db.loadEnergyBundle(kVin, kMonth))!.toJson(),
          equals(dec.toJson()),
        );
        expect(
          (await db.loadEnergyBundle(kVin, '2026-11'))!.toJson(),
          equals(nov.toJson()),
        );
        expect(
          (await db.loadEnergyBundle(kVin2, kMonth))!.toJson(),
          equals(otherVin.toJson()),
        );
        expect(await db.loadEnergyBundle(kVin, '2026-10'), isNull);
        expect(await db.loadEnergyBundle('UNKNOWNVIN', kMonth), isNull);

        final updated = buildFullBundle().copyWith(
          summary: const EnergySummary(month: kMonth, distanceKm: 999.9),
          fetchedAt: DateTime.utc(2026, 12, 31, 8),
        );
        await db.saveEnergyBundle(updated);
        final loaded = await db.loadEnergyBundle(kVin, kMonth);
        expect(loaded!.summary!.distanceKm, 999.9);
        expect(loaded.fetchedAt, DateTime.utc(2026, 12, 31, 8));
      });
    });

    group('vehicles', () {
      test('车辆列表往返（含 raw 嵌套字段与顺序）', () async {
        final vehicles = buildVehicles();
        await db.saveVehicles(vehicles);
        final loaded = await db.loadVehicles();
        expect(loaded, hasLength(2));
        expect(
          loaded.map((v) => v.toJson()).toList(),
          equals(vehicles.map((v) => v.toJson()).toList()),
        );
        expect(loaded[0].vin, kVin);
        expect(loaded[0].displayName, 'MG 07 610 旗舰版');
        expect(loaded[0].raw['extra'], <dynamic>[1, 2]);
        expect(loaded[1].vin, kVin2);
        expect(loaded[1].relationLabel, '授权车辆');
      });

      test('未保存返回空列表；空列表覆盖写也返回空列表', () async {
        expect(await db.loadVehicles(), isEmpty);
        await db.saveVehicles(buildVehicles());
        expect(await db.loadVehicles(), hasLength(2));
        await db.saveVehicles(const <Vehicle>[]);
        expect(await db.loadVehicles(), isEmpty);
      });

      test('重新保存会整表覆盖', () async {
        await db.saveVehicles(buildVehicles());
        final onlySecond = <Vehicle>[buildVehicles()[1]];
        await db.saveVehicles(onlySecond);
        final loaded = await db.loadVehicles();
        expect(loaded, hasLength(1));
        expect(loaded.single.vin, kVin2);
      });
    });

    test('clearAll 清空两张表，之后仍可继续写入', () async {
      await db.upsertRawRecord(
        buildRaw(
          source: 'status',
          bizKey: 'before-clear',
          vin: kVin,
          fetchedAt: DateTime(2026, 12, 30, 10),
        ),
      );
      await db.saveStatusSnapshot(kVin, buildFullStatus());
      await db.saveEnergyBundle(buildFullBundle());
      await db.saveVehicles(buildVehicles());

      await db.clearAll();

      expect(await db.listRawRecords(), isEmpty);
      expect(await db.loadStatusSnapshot(kVin), isNull);
      expect(await db.loadEnergyBundle(kVin, kMonth), isNull);
      expect(await db.loadVehicles(), isEmpty);

      await db.upsertRawRecord(
        buildRaw(
          source: 'status',
          bizKey: 'after-clear',
          vin: kVin,
          fetchedAt: DateTime(2026, 12, 31),
        ),
      );
      await db.saveStatusSnapshot(
        kVin,
        const VehicleStatus(batteryPercent: 42),
      );
      expect((await db.listRawRecords()).single.bizKey, 'after-clear');
      expect((await db.loadStatusSnapshot(kVin))!.batteryPercent, 42);
    });

    test('多个内存实例互不共享数据（singleInstance: false）', () async {
      final other = await DatabaseService.inMemory();
      addTearDown(other.close);
      await other.upsertRawRecord(
        buildRaw(
          source: 'status',
          bizKey: 'other-instance',
          vin: kVin,
          fetchedAt: DateTime(2026, 12, 30, 10),
        ),
      );
      await other.saveVehicles(buildVehicles());
      expect(await db.listRawRecords(), isEmpty);
      expect(await db.loadVehicles(), isEmpty);
      expect(await other.listRawRecords(), hasLength(1));
    });

    test('close 可重复调用；内存库关闭后重新打开为空数据库', () async {
      await db.saveStatusSnapshot(kVin, buildFullStatus());
      await db.close();
      await db.close();
      // 关闭后再次访问会按需重新打开；:memory: 不保留数据。
      expect(await db.loadStatusSnapshot(kVin), isNull);
      expect(await db.listRawRecords(), isEmpty);
    });
  });

  group('DatabaseService（旧版 SQLite UPSERT 兼容分支）', () {
    late DatabaseService legacy;

    setUp(() async {
      legacy = DatabaseService(
        pathOverride: ffi.inMemoryDatabasePath,
        factory: ffi.databaseFactoryFfi,
        forceLegacyUpsert: true,
      );
      await legacy.init();
    });

    tearDown(() async {
      await legacy.close();
    });

    test('默认连接使用原生 ON CONFLICT；forceLegacyUpsert 使用兼容分支', () async {
      final native = await DatabaseService.inMemory();
      addTearDown(native.close);
      expect(native.usesNativeUpsert, isTrue);
      expect(legacy.usesNativeUpsert, isFalse);
    });

    test('兼容分支下 raw 幂等 UPSERT：更新字段、保留 id、不产生重复行', () async {
      await legacy.upsertRawRecord(
        buildRaw(
          source: 'status',
          bizKey: 'legacy-key',
          vin: kVin,
          payload: '{"v":1}',
          fetchedAt: DateTime(2026, 12, 30, 10),
        ),
      );
      final idBefore = (await legacy.listRawRecords()).single.id;

      await legacy.upsertRawRecord(
        buildRaw(
          source: 'status',
          bizKey: 'legacy-key',
          vin: kVin2,
          payload: '{"v":2}',
          fetchedAt: DateTime(2026, 12, 30, 11),
        ),
      );
      final rows = await legacy.listRawRecords();
      expect(rows, hasLength(1));
      expect(rows.single.id, idBefore);
      expect(rows.single.source, 'status');
      expect(rows.single.bizKey, 'legacy-key');
      expect(rows.single.vin, kVin2);
      expect(rows.single.payload, '{"v":2}');
      expect(rows.single.fetchedAt, DateTime(2026, 12, 30, 11));

      // source 不同仍插入新行。
      await legacy.upsertRawRecord(
        buildRaw(
          source: 'energy.summary',
          bizKey: 'legacy-key',
          vin: kVin,
          payload: '{"v":3}',
          fetchedAt: DateTime(2026, 12, 30, 12),
        ),
      );
      expect(await legacy.listRawRecords(), hasLength(2));
    });

    test('兼容分支下 key_values 覆盖写、缺失插入与往返', () async {
      expect(await legacy.loadStatusSnapshot(kVin), isNull);

      await legacy.saveStatusSnapshot(kVin, buildFullStatus());
      await legacy.saveStatusSnapshot(
          kVin, const VehicleStatus(batteryPercent: 61));
      await legacy.saveVehicles(buildVehicles());
      await legacy.saveVehicles(<Vehicle>[buildVehicles()[1]]);
      await legacy.saveEnergyBundle(buildFullBundle());
      await legacy.saveEnergyBundle(
        buildFullBundle().copyWith(
          summary: const EnergySummary(month: kMonth, distanceKm: 777.7),
        ),
      );

      final status = await legacy.loadStatusSnapshot(kVin);
      expect(status, isNotNull);
      expect(status!.batteryPercent, 61);
      expect(status.rangeKm, isNull);
      final vehicles = await legacy.loadVehicles();
      expect(vehicles, hasLength(1));
      expect(vehicles.single.vin, kVin2);
      final bundle = await legacy.loadEnergyBundle(kVin, kMonth);
      expect(bundle, isNotNull);
      expect(bundle!.summary!.distanceKm, 777.7);
      expect(bundle.vin, kVin);
    });

    test('兼容分支下 clearAll 清空两表', () async {
      await legacy.upsertRawRecord(
        buildRaw(
          source: 'status',
          bizKey: 'legacy-clear',
          vin: kVin,
          fetchedAt: DateTime(2026, 12, 30, 10),
        ),
      );
      await legacy.saveStatusSnapshot(kVin, buildFullStatus());
      await legacy.saveEnergyBundle(buildFullBundle());
      await legacy.saveVehicles(buildVehicles());

      await legacy.clearAll();

      expect(await legacy.listRawRecords(), isEmpty);
      expect(await legacy.loadStatusSnapshot(kVin), isNull);
      expect(await legacy.loadEnergyBundle(kVin, kMonth), isNull);
      expect(await legacy.loadVehicles(), isEmpty);
    });
  });

  group('DatabaseService（路径注入 / 持久化 / 损坏自愈）', () {
    late Directory tempDir;
    late String dbPath;
    late DatabaseService service;

    setUpAll(() {
      ffi.sqfliteFfiInit();
    });

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('mg07_storage_test_');
      dbPath = p.join(tempDir.path, 'mg_go.db');
      service = DatabaseService(
        pathOverride: dbPath,
        factory: ffi.databaseFactoryFfi,
      );
      await service.init();
    });

    tearDown(() async {
      await service.close();
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    Future<ffi.Database> openRaw() => ffi.databaseFactoryFfi.openDatabase(
          dbPath,
          options: ffi.OpenDatabaseOptions(singleInstance: false),
        );

    test('建表、列定义、键名与 JSON 落盘符合契约', () async {
      final fetchedAt = DateTime(2026, 12, 30, 20, 0, 0);
      final record = buildRaw(
        source: 'energy.summary',
        bizKey: '$kVin:$kMonth',
        vin: kVin,
        payload: '{"code":200,"data":{"distanceKm":"520.5"}}',
        fetchedAt: fetchedAt,
      );
      final status = buildFullStatus();
      final bundle = buildFullBundle();
      final vehicles = buildVehicles();

      await service.upsertRawRecord(record);
      await service.saveStatusSnapshot(kVin, status);
      await service.saveEnergyBundle(bundle);
      await service.saveVehicles(vehicles);

      final raw = await openRaw();
      try {
        final tables = await raw.rawQuery(
          "SELECT name FROM sqlite_master WHERE type = 'table' "
          "AND name NOT LIKE 'sqlite_%' ORDER BY name",
        );
        expect(
          tables.map((r) => r['name']).toList(),
          <String>[
            StorageKeys.keyValuesTable,
            StorageKeys.rawRecordsTable,
          ],
        );

        final rawCols = await raw.rawQuery('PRAGMA table_info(raw_records)');
        expect(
          rawCols.map((r) => r['name']).toList(),
          <String>['id', 'source', 'biz_key', 'vin', 'payload', 'fetched_at'],
        );
        final rawNotNull = <String, int>{
          for (final c in rawCols) c['name'] as String: c['notnull'] as int,
        };
        expect(rawNotNull['id'], 0);
        expect(rawNotNull['source'], 1);
        expect(rawNotNull['biz_key'], 1);
        expect(rawNotNull['vin'], 0);
        expect(rawNotNull['payload'], 1);
        expect(rawNotNull['fetched_at'], 1);

        final keyCols = await raw.rawQuery('PRAGMA table_info(key_values)');
        expect(
          keyCols.map((r) => r['name']).toList(),
          <String>['key', 'value'],
        );

        // UNIQUE(source, biz_key)：直接插入重复键应失败，证明约束已建立。
        await expectLater(
          raw.insert('raw_records', <String, Object?>{
            'source': record.source,
            'biz_key': record.bizKey,
            'vin': record.vin,
            'payload': 'duplicate',
            'fetched_at': fetchedAt.toIso8601String(),
          }),
          throwsA(isA<ffi.DatabaseException>()),
        );

        final rawRows = await raw.rawQuery(
          'SELECT id, source, biz_key, vin, payload, fetched_at '
          'FROM raw_records',
        );
        expect(rawRows, hasLength(1));
        final row = rawRows.single;
        expect(row['id'], isA<int>());
        expect(row['source'], 'energy.summary');
        expect(row['biz_key'], '$kVin:$kMonth');
        expect(row['vin'], kVin);
        expect(row['payload'], record.payload);
        expect(row['fetched_at'], fetchedAt.toIso8601String());

        final kvRows = await raw.rawQuery(
          'SELECT "key", "value" FROM key_values ORDER BY "key"',
        );
        final kv = <String, String>{
          for (final r in kvRows) r['key'] as String: r['value'] as String,
        };
        expect(kv.keys.toSet(), <String>{
          StorageKeys.statusSnapshot(kVin),
          StorageKeys.energyBundle(kVin, kMonth),
          StorageKeys.vehicles,
        });
        expect(kv.keys, contains('status:$kVin'));
        expect(kv.keys, contains('energy:$kVin:$kMonth'));
        expect(kv.keys, contains('vehicles'));
        expect(jsonDecode(kv['status:$kVin']!), equals(status.toJson()));
        expect(
          jsonDecode(kv['energy:$kVin:$kMonth']!),
          equals(bundle.toJson()),
        );
        expect(
          jsonDecode(kv['vehicles']!),
          equals(vehicles.map((v) => v.toJson()).toList()),
        );
      } finally {
        await raw.close();
      }
    });

    test('关闭后重新打开仍可读取全部缓存（离线优先）', () async {
      await service.upsertRawRecord(
        buildRaw(
          source: 'status',
          bizKey: 'persisted',
          vin: kVin,
          fetchedAt: DateTime(2026, 12, 30, 10),
        ),
      );
      await service.saveStatusSnapshot(kVin, buildFullStatus());
      await service.saveEnergyBundle(buildFullBundle());
      await service.saveVehicles(buildVehicles());
      await service.close();

      final reopened = DatabaseService(
        pathOverride: dbPath,
        factory: ffi.databaseFactoryFfi,
      );
      service = reopened;
      await reopened.init();

      final records = await reopened.listRawRecords();
      expect(records.single.bizKey, 'persisted');
      expect(records.single.payload, '{"code":200,"data":{"ok":true}}');
      expect(
        (await reopened.loadStatusSnapshot(kVin))!.toJson(),
        equals(buildFullStatus().toJson()),
      );
      expect(
        (await reopened.loadEnergyBundle(kVin, kMonth))!.toJson(),
        equals(buildFullBundle().toJson()),
      );
      expect(
        (await reopened.loadVehicles()).map((v) => v.toJson()).toList(),
        equals(buildVehicles().map((v) => v.toJson()).toList()),
      );
    });

    test('损坏的缓存返回 null/空并自愈清理，不抛异常', () async {
      final raw = await openRaw();
      try {
        await raw.insert('key_values', <String, Object?>{
          'key': 'status:$kVin',
          'value': '{broken',
        });
        await raw.insert('key_values', <String, Object?>{
          'key': 'status:EMPTY',
          'value': '{}',
        });
        await raw.insert('key_values', <String, Object?>{
          'key': 'energy:$kVin:$kMonth',
          'value': '{"vin":"OTHER","month":"$kMonth"}',
        });
        await raw.insert('key_values', <String, Object?>{
          'key': 'energy:$kVin:2026-11',
          'value': 'not-json',
        });
        await raw.insert('key_values', <String, Object?>{
          'key': 'vehicles',
          'value': '{"not":"a list"}',
        });
      } finally {
        await raw.close();
      }

      expect(await service.loadStatusSnapshot(kVin), isNull);
      expect(await service.loadStatusSnapshot('EMPTY'), isNull);
      expect(await service.loadEnergyBundle(kVin, kMonth), isNull);
      expect(await service.loadEnergyBundle(kVin, '2026-11'), isNull);
      expect(await service.loadVehicles(), isEmpty);

      final verify = await openRaw();
      try {
        final rows = await verify.rawQuery('SELECT "key" FROM key_values');
        expect(rows, isEmpty);
      } finally {
        await verify.close();
      }

      // 自愈后同一键可正常写入与读取。
      await service.saveStatusSnapshot(kVin, buildFullStatus());
      expect(
        (await service.loadStatusSnapshot(kVin))!.batteryPercent,
        78.5,
      );
    });

    test('vehicles 中单条损坏被跳过，其余合法项保留且不清空整表', () async {
      final valid = buildVehicles().first;
      final raw = await openRaw();
      try {
        await raw.insert('key_values', <String, Object?>{
          'key': 'vehicles',
          'value': jsonEncode(<Object?>[
            valid.toJson(),
            42,
            'text',
            <String, dynamic>{},
            <String, dynamic>{'vin': '   '},
            <String, dynamic>{
              'vin': kVin2,
              'modelName': 'MG 07 845 旗舰版',
              'raw': 'ignored',
            },
          ]),
        });
      } finally {
        await raw.close();
      }

      final loaded = await service.loadVehicles();
      expect(loaded.map((v) => v.vin).toList(), <String>[kVin, kVin2]);
      expect(loaded.first.toJson(), equals(valid.toJson()));
      expect(loaded[1].displayName, 'MG 07 845 旗舰版');
      expect(loaded[1].raw, isEmpty);

      final verify = await openRaw();
      try {
        final rows = await verify.rawQuery(
          'SELECT "key" FROM key_values WHERE "key" = ?',
          <Object?>[StorageKeys.vehicles],
        );
        expect(rows, hasLength(1));
      } finally {
        await verify.close();
      }
    });

    test('clearAll 落盘：重新打开后两张表均为空', () async {
      await service.upsertRawRecord(
        buildRaw(
          source: 'status',
          bizKey: 'to-clear',
          vin: kVin,
          fetchedAt: DateTime(2026, 12, 30, 10),
        ),
      );
      await service.saveStatusSnapshot(kVin, buildFullStatus());
      await service.saveEnergyBundle(buildFullBundle());
      await service.saveVehicles(buildVehicles());
      await service.clearAll();
      await service.close();

      final reopened = DatabaseService(
        pathOverride: dbPath,
        factory: ffi.databaseFactoryFfi,
      );
      service = reopened;
      await reopened.init();
      expect(await reopened.listRawRecords(), isEmpty);
      expect(await reopened.loadStatusSnapshot(kVin), isNull);
      expect(await reopened.loadEnergyBundle(kVin, kMonth), isNull);
      expect(await reopened.loadVehicles(), isEmpty);
    });
  });
}
