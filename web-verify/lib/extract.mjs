// 轻量提取层（服务端）：只用于网页验证台展示「主要数值」与诊断摘要；
// 不是完整归一化实现（App 的 Normalize 在 lib/services/normalize/）。
// 原则：优先使用真实常见字段名；字段缺失就不展示（UI 显示「未识别」），不编造。
// 本模块不输出任何 token/密码；VIN/手机号等由 server 在返回前统一脱敏。

import { parseDateValue, unwrapData } from './parse.mjs';

export function canonicalKey(key) {
  return String(key ?? '')
    .toLowerCase()
    .replace(/[^a-z0-9]/g, '');
}

function pathDepth(path) {
  return String(path).replace(/\[\d+\]/g, '').split('.').filter(Boolean).length;
}

/**
 * 递归展平对象/数组的叶子节点，返回 canonical key -> {value, rawKey, path}。
 * 同名 key 优先保留层级更浅的（避免 dayInfo 里的字段盖过根级字段）。
 */
export function flattenObject(root, { maxDepth = 8 } = {}) {
  const map = new Map();
  const visit = (node, path, depth) => {
    if (node === null || node === undefined || depth > maxDepth) return;
    if (Array.isArray(node)) {
      const limit = Math.min(node.length, 200);
      for (let i = 0; i < limit; i += 1) {
        visit(node[i], `${path}[${i}]`, depth + 1);
      }
      return;
    }
    if (typeof node === 'object') {
      for (const [key, value] of Object.entries(node)) {
        visit(value, path ? `${path}.${key}` : key, depth + 1);
      }
      return;
    }
    const cleanPath = path.replace(/\[\d+\]/g, '');
    const rawKey = cleanPath.split('.').pop() || '';
    const ck = canonicalKey(rawKey);
    if (!ck) return;
    const existing = map.get(ck);
    if (existing && pathDepth(existing.path) <= pathDepth(path)) return;
    map.set(ck, { value: node, rawKey, path });
  };
  visit(root, '', 0);
  return map;
}

/** 在展平 map 中按候选键（原始写法，自动 canonical 化）查找第一个存在项。 */
export function findEntry(map, keys) {
  for (const key of keys) {
    const entry = map.get(canonicalKey(key));
    if (entry !== undefined) return entry;
  }
  return null;
}

export function toNumber(value) {
  if (typeof value === 'number') return Number.isFinite(value) ? value : null;
  if (typeof value === 'boolean') return null;
  if (typeof value !== 'string') return null;
  const s = value.trim();
  if (!s) return null;
  const cleaned = s.replace(/,/g, '');
  const m = cleaned.match(/-?\d+(?:\.\d+)?(?:[eE][+-]?\d+)?/);
  if (!m) return null;
  const n = Number(m[0]);
  return Number.isFinite(n) ? n : null;
}

function round(value, digits = 2) {
  const f = 10 ** digits;
  return Math.round(value * f) / f;
}

export function pickNumber(map, keys) {
  for (const key of keys) {
    const entry = map.get(canonicalKey(key));
    if (!entry) continue;
    const n = toNumber(entry.value);
    if (n !== null) return { value: n, key: entry.rawKey };
  }
  return { value: null, key: null };
}

export function pickText(map, keys) {
  const entry = findEntry(map, keys);
  if (!entry) return { value: null, key: null };
  if (typeof entry.value === 'string') {
    const s = entry.value.trim();
    return { value: s || null, key: s ? entry.rawKey : null };
  }
  if (typeof entry.value === 'number' || typeof entry.value === 'boolean') {
    return { value: String(entry.value), key: entry.rawKey };
  }
  return { value: null, key: null };
}

const BOOL_SETS = {
  lock: {
    true: ['true', '1', 'locked', 'lock', '已锁', '锁车', '锁', 'on', 'yes'],
    false: ['false', '0', 'unlocked', 'unlock', '未锁', '解锁', 'off', 'no'],
  },
  closed: {
    true: ['true', '1', 'closed', 'close', 'locked', 'lock', '关闭', '已关', '锁', 'on', 'yes'],
    false: ['false', '0', 'open', 'opened', 'unlocked', 'unlock', '打开', '未关', '开', 'off', 'no'],
  },
  online: {
    true: ['true', '1', 'online', 'on', '在线', 'connected', 'yes'],
    false: ['false', '0', 'offline', 'off', '离线', 'disconnected', 'notonline', 'no'],
  },
  charging: {
    true: ['true', '1', 'charging', 'charge', '充电中', '充电', 'on', 'yes'],
    false: ['false', '0', 'uncharged', 'notcharging', 'discharging', 'idle', 'off', '未充电', '未在充电', '放电', 'no'],
  },
  ac: {
    true: ['true', '1', 'on', 'open', 'opened', '开启', '开', 'yes'],
    false: ['false', '0', 'off', 'closed', '关闭', '关', 'no'],
  },
  flag: {
    true: ['true', '1', 'yes', 'on', '是', 'y'],
    false: ['false', '0', 'no', 'off', '否', 'n'],
  },
};

export function pickBool(map, keys, kind = 'flag') {
  const sets = BOOL_SETS[kind] || BOOL_SETS.flag;
  for (const key of keys) {
    const entry = map.get(canonicalKey(key));
    if (!entry) continue;
    const raw = entry.value;
    let value = null;
    if (typeof raw === 'boolean') value = raw;
    else if (typeof raw === 'number') {
      if (raw === 1) value = true;
      else if (raw === 0) value = false;
    } else if (typeof raw === 'string') {
      const s = raw.trim().toLowerCase();
      if (sets.true.includes(s)) value = true;
      else if (sets.false.includes(s)) value = false;
    }
    if (value !== null) return { value, key: entry.rawKey };
  }
  return { value: null, key: null };
}

export function dataKeysOf(raw) {
  const data = unwrapData(raw);
  if (data && typeof data === 'object' && !Array.isArray(data)) return Object.keys(data);
  if (Array.isArray(data)) return ['[array]'];
  return [];
}

function isHasDataFalse(raw, map) {
  const data = unwrapData(raw);
  if (data === null || data === undefined) return true;
  const entry = findEntry(map, ['isHasData', 'hasData', 'hasdata']);
  if (!entry) return false;
  const v = entry.value;
  return v === 0 || v === '0' || v === false || v === 'false';
}

// ---------------------------------------------------------------------------
// 车况
// ---------------------------------------------------------------------------

const BATTERY_KEYS = [
  'batteryPercent', 'batteryPercentage', 'batteryLevel', 'batteryLevelPercent',
  'batterySoc', 'batterySOC', 'soc', 'socPercent', 'socValue', 'battery_pack_prc',
  'batteryPackPrc', 'battery_pack_percent', 'battery_pack_soc', 'batteryRemain',
  'batteryRemaining', 'remainingBattery', 'remainingPower', 'powerPercent',
  'electricityPercent', 'electricPercent', 'battery_percent', 'bmsSoc',
  'displaySoc', 'remainSoc', 'batteryCapacityPercent',
];
const RANGE_KEYS = [
  'rangeKm', 'driving_range', 'drivingRange', 'battery_pack_range', 'batteryPackRange',
  'batteryRange', 'batteryRangeKm', 'remainingRange', 'remainingRangeKm', 'remainRange',
  'enduranceMileage', 'rangeMileage', 'remainingMileage', 'remainMileage',
  'residualRange', 'availableRange', 'electricRange', 'evRange', 'powerRange',
  'displayRange', 'range', 'endurance', 'cruisingRange',
];
const ODOMETER_KEYS = [
  'odometerKm', 'odometer', 'odometerMileage', 'totalMileage', 'totalMileageKm',
  'totalOdometer', 'totalOdometerKm', 'mileage', 'totalDistance', 'totalDistanceKm',
  'accumulatedMileage', 'accumulateMileage', 'totalKm', 'vehicleMileage', 'odo', 'odoKm',
];
const EXTERIOR_TEMP_KEYS = [
  'exteriorTempC', 'exteriorTemperature', 'exteriorTemperatureC', 'exteriorTemp',
  'outsideTemp', 'outsideTemperature', 'outdoorTemperature', 'ambientTemperature',
  'environmentTemperature', 'exterior_temp', 'tempOutside',
];
const INTERIOR_TEMP_KEYS = [
  'interiorTempC', 'interiorTemperature', 'interiorTemperatureC', 'interiorTemp',
  'insideTemp', 'insideTemperature', 'cabinTemperature', 'cabinTemp', 'interior_temp',
  'tempInside',
];
const LOCK_KEYS = [
  'isLocked', 'locked', 'lockStatus', 'lockState', 'doorLockStatus', 'doorLockState',
  'centralLock', 'centralLockStatus', 'centralLockState', 'carLockStatus', 'carLockState',
  'vehicleLockStatus', 'vehicleLockState', 'lockStatusValue', 'lockSts', 'lockFlag',
  'doorLock', 'doorLockFlag', 'isDoorLocked', 'isCarLocked', 'carLocked', 'vehicleLocked',
  'lock',
];
const DOOR_CLOSED_KEYS = [
  'doorsClosed', 'doorClosed', 'isDoorsClosed', 'allDoorsClosed', 'doorsClose',
  'doorClose', 'doorClosedState', 'doorClosedStatus', 'doorsClosedState',
  'doorsClosedStatus', 'doorCloseStatus', 'isDoorClosed', 'doorClosedFlag',
  'allDoorClosed', 'allDoorsClose', 'doorClosedStatusValue', 'doorsClosedFlag',
  'doorsState', 'doorState', 'doorsStatus', 'doorStatus', 'doorsStates', 'doorStates',
  'door', 'doors',
];
const DOOR_OPEN_KEYS = [
  'doorsOpen', 'doorOpen', 'isDoorsOpen', 'isDoorOpen', 'anyDoorOpen', 'doorOpened',
  'doorsOpened', 'doorOpenStatus', 'doorsOpenStatus', 'anyDoorOpened',
];
const WINDOW_CLOSED_KEYS = [
  'windowsClosed', 'windowClosed', 'isWindowsClosed', 'allWindowsClosed', 'windowsClose',
  'windowClose', 'windowClosedState', 'windowClosedStatus', 'windowsClosedState',
  'windowsClosedStatus', 'windowCloseStatus', 'isWindowClosed', 'windowClosedFlag',
  'allWindowClosed', 'windowsState', 'windowState', 'windowsStatus', 'windowStatus',
  'window', 'windows',
];
const WINDOW_OPEN_KEYS = [
  'windowsOpen', 'windowOpen', 'isWindowsOpen', 'isWindowOpen', 'anyWindowOpen',
  'windowOpened', 'windowsOpened', 'windowOpenStatus', 'windowsOpenStatus', 'anyWindowOpened',
];
const TRUNK_CLOSED_KEYS = [
  'trunkClosed', 'trunkClose', 'trunkClosedState', 'trunkClosedStatus', 'isTrunkClosed',
  'bootClosed', 'bootClose', 'bootClosedState', 'bootClosedStatus', 'tailgateClosed',
  'tailgateClose', 'trunkState', 'trunkStatus', 'bootState', 'bootStatus',
  'trunk', 'boot', 'tailgate',
];
const TRUNK_OPEN_KEYS = [
  'trunkOpen', 'trunkOpened', 'isTrunkOpen', 'bootOpen', 'bootOpened', 'tailgateOpen',
  'tailgateOpened', 'trunkOpenStatus', 'bootOpenStatus',
];
const ONLINE_KEYS = [
  'isOnline', 'online', 'onlineStatus', 'onlineState', 'onlineFlag', 'onlineSts',
  'vehicleOnline', 'vehicleOnlineStatus', 'vehicleOnlineState', 'carOnline',
  'isVehicleOnline', 'tboxOnline', 'tBoxOnline', 'tboxOnlineStatus', 'terminalOnline',
  'deviceOnline', 'isConnected', 'connected', 'connectStatus', 'connectionStatus',
  'networkStatus', 'netStatus', 'linkStatus', 'can_bus', 'canBus',
];
const CHARGING_KEYS = [
  'isCharging', 'charging', 'chargingStatus', 'chargingState', 'chargeStatus',
  'chargeState', 'charge', 'chargeFlag', 'chargingFlag', 'charge_state', 'charging_state',
  'batteryCharging', 'batteryChargingStatus',
];
const AC_KEYS = [
  'acOn', 'acStatus', 'acState', 'climateOn', 'climate_on_off_status', 'climateOnOff',
  'climate', 'airCondition', 'airConditioner', 'airConditionStatus', 'airConditioning',
  'isAcOn', 'acSwitch', 'airConditioningStatus',
];
const CHARGE_STATE_RAW_KEYS = [
  'chargeState', 'chargeStatus', 'chargeStatusValue', 'chargeStatusCode',
  'charge_state', 'charge_status', 'chargeSts', 'chargingStatusCode', 'bmsChargeStatus',
];
const POWER_MODE_RAW_KEYS = [
  'powerMode', 'powerModeValue', 'powerModeCode', 'powerModeStatus', 'power_mode',
];
const UPDATED_AT_KEYS = [
  'updateTime', 'update_time', 'updatedAt', 'updated_at', 'lastUpdateTime',
  'lastUpdatedAt', 'lastUpdateDate', 'updateAt', 'updateDate',
];

function parseTires(map) {
  const wheels = [
    ['frontLeftBar', /(frontleft|leftfront)/],
    ['frontRightBar', /(frontright|rightfront)/],
    ['rearLeftBar', /(rearleft|leftrear)/],
    ['rearRightBar', /(rearright|rightrear)/],
  ];
  const best = new Map();
  for (const [ck, entry] of map.entries()) {
    if (!/(tire|tyre)/.test(ck)) continue;
    const num = toNumber(entry.value);
    if (num === null || num <= 0 || num > 5000) continue;
    const wheel = wheels.find(([, re]) => re.test(ck));
    if (!wheel) continue;
    const key = wheel[0];
    let bar = num;
    if (ck.includes('kpa') || num > 10) bar = num / 100;
    if (bar <= 0 || bar > 10) continue; // 合理范围 0-10 bar
    let score = 1;
    if (/(pressure|bar|kpa)/.test(ck)) score += 2;
    if (ck.includes('pressure') || ck.includes('bar')) score += 1;
    const prev = best.get(key);
    if (!prev || score > prev.score) {
      best.set(key, { value: round(bar, 2), score });
    }
  }
  const out = {};
  for (const [key] of wheels) {
    if (best.has(key)) out[key] = best.get(key).value;
  }
  return out;
}

function parseUpdatedAt(map) {
  const entry = findEntry(map, UPDATED_AT_KEYS);
  if (!entry) return null;
  const raw = entry.value;
  if (typeof raw === 'number') {
    const d = parseDateValue(raw > 1e12 ? raw : raw * 1000);
    return d ? d.toISOString() : null;
  }
  if (typeof raw === 'string') {
    const s = raw.trim();
    if (!s) return null;
    if (/^\d+$/.test(s)) {
      const n = Number(s);
      const d = parseDateValue(n > 1e12 ? n : n * 1000);
      return d ? d.toISOString() : null;
    }
    const d = new Date(s.replace(' ', 'T'));
    if (!Number.isNaN(d.getTime())) return d.toISOString();
    const d2 = new Date(s);
    return Number.isNaN(d2.getTime()) ? s : d2.toISOString();
  }
  return null;
}

/**
 * 从 queryMappingData 的原始 envelope 中提取车况主要字段。
 * 返回 {hasData, values, dataKeys}；缺失字段不出现在 values 中。
 */
export function extractStatus(raw) {
  const dataKeys = dataKeysOf(raw);
  const map = flattenObject(raw);
  const data = unwrapData(raw);
  const hasData = !(data === null || data === undefined || isHasDataFalse(raw, map));
  if (!hasData) return { hasData: false, values: {}, dataKeys };

  const values = {};

  const battery = pickNumber(map, BATTERY_KEYS);
  if (battery.value !== null) {
    let pct = battery.value;
    const ck = canonicalKey(battery.key || '');
    if (ck.includes('prc') || (pct > 100 && pct <= 1000)) pct /= 10;
    values.batteryPercent = round(pct, 1);
  }

  const range = pickNumber(map, RANGE_KEYS);
  if (range.value !== null) values.rangeKm = round(range.value, 1);

  const odo = pickNumber(map, ODOMETER_KEYS);
  if (odo.value !== null) values.odometerKm = round(odo.value, 1);

  const tires = parseTires(map);
  if (Object.keys(tires).length > 0) values.tires = tires;

  const ext = pickNumber(map, EXTERIOR_TEMP_KEYS);
  if (ext.value !== null) values.exteriorTempC = round(ext.value, 1);
  const int = pickNumber(map, INTERIOR_TEMP_KEYS);
  if (int.value !== null) values.interiorTempC = round(int.value, 1);

  const lock = pickBool(map, LOCK_KEYS, 'lock');
  if (lock.value !== null) values.isLocked = lock.value;

  const doorsClosed = pickBool(map, DOOR_CLOSED_KEYS, 'closed');
  if (doorsClosed.value !== null) {
    values.doorsClosed = doorsClosed.value;
  } else {
    const open = pickBool(map, DOOR_OPEN_KEYS, 'flag');
    if (open.value !== null) values.doorsClosed = !open.value;
  }

  const windowsClosed = pickBool(map, WINDOW_CLOSED_KEYS, 'closed');
  if (windowsClosed.value !== null) {
    values.windowsClosed = windowsClosed.value;
  } else {
    const open = pickBool(map, WINDOW_OPEN_KEYS, 'flag');
    if (open.value !== null) values.windowsClosed = !open.value;
  }

  const trunkClosed = pickBool(map, TRUNK_CLOSED_KEYS, 'closed');
  if (trunkClosed.value !== null) {
    values.trunkClosed = trunkClosed.value;
  } else {
    const open = pickBool(map, TRUNK_OPEN_KEYS, 'flag');
    if (open.value !== null) values.trunkClosed = !open.value;
  }

  const online = pickBool(map, ONLINE_KEYS, 'online');
  if (online.value !== null) values.isOnline = online.value;

  const charging = pickBool(map, CHARGING_KEYS, 'charging');
  if (charging.value !== null) values.isCharging = charging.value;

  const ac = pickBool(map, AC_KEYS, 'ac');
  if (ac.value !== null) values.acOn = ac.value;

  const chargeRaw = pickText(map, CHARGE_STATE_RAW_KEYS);
  if (chargeRaw.value !== null) values.chargeStateRaw = chargeRaw.value;
  const powerRaw = pickText(map, POWER_MODE_RAW_KEYS);
  if (powerRaw.value !== null) values.powerModeRaw = powerRaw.value;

  const updatedAt = parseUpdatedAt(map);
  if (updatedAt) values.updatedAt = updatedAt;

  return { hasData: true, values, dataKeys };
}

// ---------------------------------------------------------------------------
// 能耗 / 驾驶 / 充电
// ---------------------------------------------------------------------------

const ENERGY_CONFIG_KEYS = {
  energyType: ['energyType', 'energy_type', 'energyTypeCode', 'energyCode', 'energyTypeValue', 'powertrainType', 'powerType'],
  dataSource: ['dataSource', 'data_source', 'dataSourceType', 'dataSourceCode', 'dataFrom', 'sourceType', 'dataSrc'],
  isAiSmartDriving: ['isAiSmartDriving', 'aiSmartDriving', 'isAiSmartDrive', 'aiSmartDrive', 'isAiDrive', 'aiDriving', 'isAiDriving'],
};

const ENERGY_ACCUMULATE_KEYS = {
  totalDistanceKm: ['totalDistanceKm', 'totalDistance', 'totalMileage', 'totalMileageKm', 'accumulatedMileage', 'accumulateMileage', 'accumMileage'],
  totalEnergyKwh: ['totalEnergyKwh', 'totalEnergy', 'totalElc', 'totalElcKwh', 'totalElectricity', 'totalElectric', 'accumulatedEnergy'],
  totalChargeKwh: ['totalChargeKwh', 'totalChargedKwh', 'totalChargeEnergy', 'totalCharge', 'totalChargingKwh', 'totalChargingEnergy', 'accumulatedCharge'],
  avgConsumptionKwhPer100Km: ['ecPer100kmAvg', 'avgConsumptionKwhPer100Km', 'avgConsumption', 'avgEnergyConsumption', 'averageEnergyConsumption', 'avgPowerConsumption', 'avgElcPer100km'],
};

const ENERGY_SUMMARY_KEYS = {
  distanceKm: ['sumMileage', 'sumMileageKm', 'mileageSum', 'totalMileage', 'totalMileageKm', 'monthMileage', 'monthMileageKm'],
  energyKwh: ['sumElc', 'sumElcKwh', 'totalElc', 'totalElcKwh', 'energyKwh', 'energy', 'totalEnergyKwh'],
  chargeKwh: ['chargeMonth', 'chargeMonthKwh', 'chargeKwh', 'chargedKwh', 'chargedEnergy', 'chargeEnergy', 'monthCharge'],
  avgConsumptionKwhPer100Km: ['ecPer100kmAvg', 'avgConsumptionKwhPer100Km', 'avgConsumption', 'avgEnergyConsumption', 'averageEnergyConsumption', 'avgPowerConsumption', 'avgElcPer100km'],
  avgSpeedKmh: ['commSpeed', 'avgSpeedKmh', 'avgSpeed', 'averageSpeed', 'meanSpeed', 'avgSpeedValue', 'commSpeedAvg'],
  maxSpeedKmh: ['maxSpeedKmh', 'maxSpeed', 'topSpeed', 'highestSpeed', 'maxVehicleSpeed', 'maxSpeedValue', 'highestSpeedKmh'],
  rapidAccelCount: ['rapAccelsCnt', 'rapidAccelCount', 'rapidAccelsCnt', 'rapidAccelCnt', 'rapidAccelerationCount', 'rapidAccelTimes', 'rapidAccelNum'],
  rapidDecelCount: ['rapDecelsCnt', 'rapidDecelCount', 'rapidDecelsCnt', 'rapidDecelCnt', 'rapidDecelerationCount', 'rapidDecelTimes', 'rapidDecelNum'],
  rapidTurnCount: ['rapTurnsCnt', 'rapidTurnCount', 'rapidTurnsCnt', 'rapidTurnCnt', 'rapidTurningCount', 'rapidTurnTimes', 'rapidTurnNum'],
  activeDays: ['activeDays', 'activeDayCount', 'activeDaysCnt', 'activeDayCnt', 'driveDays', 'drivingDays', 'driveDayCount'],
  chargeCount: ['chargeCount', 'chargeTimes', 'chargeCnt', 'chargeNum', 'chargingCount', 'chargingTimes', 'chargingCnt'],
  aiDrivingKm: ['aiDrivingKm', 'aiDrivingMileage', 'aiDriveMileage', 'aiMileage', 'aiDrivingDistance', 'aiDriveKm', 'aiDriveDistance'],
};

const ENERGY_DRIVING_KEYS = {
  distanceKm: ['mileage', 'sumMileage', 'monthMileage', 'totalMileage', 'totalMileageKm', 'totalDistance', 'distanceKm'],
  avgSpeedKmh: ['commSpeed', 'avgSpeedKmh', 'avgSpeed', 'averageSpeed', 'meanSpeed', 'avgSpeedValue', 'commSpeedAvg'],
  maxSpeedKmh: ['maxSpeedKmh', 'maxSpeed', 'topSpeed', 'highestSpeed', 'maxVehicleSpeed', 'maxSpeedValue', 'highestSpeedKmh'],
  rapidAccelCount: ['rapAccelsCnt', 'rapidAccelCount', 'rapidAccelsCnt', 'rapidAccelCnt', 'rapidAccelerationCount', 'rapidAccelTimes', 'rapidAccelNum'],
  rapidDecelCount: ['rapDecelsCnt', 'rapidDecelCount', 'rapidDecelsCnt', 'rapidDecelCnt', 'rapidDecelerationCount', 'rapidDecelTimes', 'rapidDecelNum'],
  rapidTurnCount: ['rapTurnsCnt', 'rapidTurnCount', 'rapidTurnsCnt', 'rapidTurnCnt', 'rapidTurningCount', 'rapidTurnTimes', 'rapidTurnNum'],
  overspeedCount: ['overspeedCount', 'overspeedCnt', 'overSpeedCount', 'overSpeedCnt', 'speedingCount', 'speedingCnt', 'overspeedTimes'],
  aiDrivingKm: ['aiDrivingKm', 'aiDrivingMileage', 'aiDriveMileage', 'aiMileage', 'aiDrivingDistance', 'aiDriveKm', 'aiDriveDistance'],
  aiDrivingRatio: ['aiDrivingRatio', 'aiDriveRatio', 'aiDrivingPercent', 'aiDrivePercent', 'aiDrivingRate', 'aiDrivingProportion', 'aiMileageRatio'],
  energyKwh: ['sumElc', 'sumElcKwh', 'totalElc', 'totalElcKwh', 'energyKwh', 'energy', 'totalEnergyKwh'],
};

const ENERGY_CHARGING_KEYS = {
  chargeCount: ['chargeCount', 'chargeTimes', 'chargeCnt', 'chargeNum', 'chargingCount', 'chargingTimes', 'chargingCnt'],
  chargedKwh: ['chargeMonth', 'chargeMonthKwh', 'chargeKwh', 'chargedKwh', 'chargedEnergy', 'chargeEnergy', 'monthCharge'],
  fastCount: ['fastChargeCount', 'fastChargeCnt', 'fastChargingCount', 'fastChargingCnt', 'rapidChargeCount', 'rapidChargeCnt', 'quickChargeCount'],
  slowCount: ['slowChargeCount', 'slowChargeCnt', 'slowChargingCount', 'slowChargingCnt', 'acCount', 'acChargeCount', 'acChargeCnt'],
  chargeDays: ['chargeDays', 'chargeDayCount', 'chargeDayCnt', 'chargingDays', 'chargeDayNum', 'chargeDaysCnt', 'chargeDaysCount'],
  avgPowerKw: ['avgPowerKw', 'avgChargePower', 'avgChargingPower', 'avgChargePowerKw', 'avgChargingPowerKw', 'chargeAvgPower', 'chargingAvgPower'],
  maxPowerKw: ['maxPowerKw', 'maxChargePower', 'maxChargingPower', 'maxChargePowerKw', 'maxChargingPowerKw', 'chargeMaxPower', 'chargingMaxPower'],
};

function pickNumbers(map, spec) {
  const out = {};
  for (const [field, keys] of Object.entries(spec)) {
    const { value } = pickNumber(map, keys);
    if (value !== null) out[field] = value;
  }
  return out;
}

function findArrayByKeys(node, keys, depth = 0, seen = new Set()) {
  if (node === null || typeof node !== 'object' || depth > 5 || seen.has(node)) return null;
  seen.add(node);
  if (Array.isArray(node)) return null;
  for (const key of keys) {
    const value = node[key];
    if (Array.isArray(value)) return value;
  }
  for (const value of Object.values(node)) {
    if (value && typeof value === 'object') {
      const found = findArrayByKeys(value, keys, depth + 1, seen);
      if (found) return found;
    }
  }
  return null;
}

function extractTrend(raw, map) {
  const data = unwrapData(raw);
  const containers = ['dayInfo', 'dayInfos', 'dailyInfo', 'dailyList', 'dayList', 'dailyData', 'days'];
  let items = null;
  if (data && typeof data === 'object' && !Array.isArray(data)) {
    items = findArrayByKeys(data, containers, 0, new Set());
    if (!items) {
      const wrapped = findArrayByKeys(data, ['trend', 'energyTrend', 'dailyTrend', 'trendData'], 0, new Set());
      if (wrapped) items = findArrayByKeys(wrapped, containers, 0, new Set()) || wrapped.filter((x) => x && typeof x === 'object');
    }
  }
  if (!items) {
    const wrapped = findArrayByKeys(raw, ['trend', 'energyTrend', 'dailyTrend', 'trendData'], 0, new Set());
    if (wrapped) items = findArrayByKeys(wrapped, containers, 0, new Set()) || wrapped.filter((x) => x && typeof x === 'object');
  }
  const dayItems = (items || []).filter((x) => x && typeof x === 'object' && !Array.isArray(x));
  const dateKeys = ['pt', 'date', 'day', 'dayKey', 'statDate', 'statisticDate', 'statisticsDate'];
  const energyKeys = ['sumElc', 'elc', 'energyKwh', 'energy', 'totalEnergy', 'dayElc', 'sumEnergy'];
  const dates = [];
  let total = 0;
  let hasTotal = false;
  for (const item of dayItems) {
    const date = pickText(flattenObject(item), dateKeys).value;
    if (date) dates.push(date);
    const e = pickNumber(flattenObject(item), energyKeys).value;
    if (e !== null) {
      total += e;
      hasTotal = true;
    }
  }
  dates.sort();
  const out = { dayCount: dayItems.length };
  if (dates.length) {
    out.firstDay = dates[0];
    out.lastDay = dates[dates.length - 1];
  }
  if (hasTotal) out.totalEnergyKwh = round(total, 2);
  return out;
}

/**
 * 从六个能耗接口的原始 envelope 提取主要数值。
 * 返回 {hasData, values, dataKeys}；缺失字段不出现。
 */
export function extractEnergy(kind, raw) {
  const dataKeys = dataKeysOf(raw);
  const rawMap = flattenObject(raw);
  const data = unwrapData(raw);
  const hasData = !(data === null || data === undefined || isHasDataFalse(raw, rawMap));
  if (!hasData) return { hasData: false, values: {}, dataKeys };
  const map = flattenObject(data);

  if (kind === 'config') {
    const values = {};
    const energyType = pickText(map, ENERGY_CONFIG_KEYS.energyType);
    if (energyType.value !== null) values.energyType = energyType.value;
    const dataSource = pickText(map, ENERGY_CONFIG_KEYS.dataSource);
    if (dataSource.value !== null) values.dataSource = dataSource.value;
    const ai = pickBool(map, ENERGY_CONFIG_KEYS.isAiSmartDriving, 'flag');
    if (ai.value !== null) values.isAiSmartDriving = ai.value;
    return { hasData: true, values, dataKeys };
  }
  if (kind === 'accumulate') {
    const values = pickNumbers(map, ENERGY_ACCUMULATE_KEYS);
    const updatedAt = parseUpdatedAt(map);
    if (updatedAt) values.updatedAt = updatedAt;
    return { hasData: true, values, dataKeys };
  }
  if (kind === 'summary') {
    return { hasData: true, values: pickNumbers(map, ENERGY_SUMMARY_KEYS), dataKeys };
  }
  if (kind === 'trend') {
    const values = extractTrend(raw, map);
    return { hasData: true, values, dataKeys };
  }
  if (kind === 'driving') {
    return { hasData: true, values: pickNumbers(map, ENERGY_DRIVING_KEYS), dataKeys };
  }
  if (kind === 'charging') {
    return { hasData: true, values: pickNumbers(map, ENERGY_CHARGING_KEYS), dataKeys };
  }
  return { hasData, values: {}, dataKeys };
}

export { round };
