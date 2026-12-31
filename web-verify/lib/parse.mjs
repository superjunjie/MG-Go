// 上游响应字段的宽容解析（纯函数）：登录/令牌交换/车辆列表。
// 与 App 的 mg_client.dart 解析候选键保持一致，且对非对象/缺字段不抛异常。

function toText(value) {
  if (value === null || value === undefined) return '';
  if (typeof value === 'string') return value.trim();
  if (typeof value === 'number' || typeof value === 'boolean') return String(value);
  return '';
}

function firstText(maps, keys) {
  for (const key of keys) {
    for (const map of maps) {
      if (!map || typeof map !== 'object') continue;
      const text = toText(map[key]);
      if (text) return text;
    }
  }
  return '';
}

function firstRaw(maps, keys) {
  for (const key of keys) {
    for (const map of maps) {
      if (!map || typeof map !== 'object') continue;
      const value = map[key];
      if (value === null || value === undefined) continue;
      if (typeof value === 'string' && !value.trim()) continue;
      return value;
    }
  }
  return undefined;
}

const NESTED_KEYS = [
  'data',
  'result',
  'loginData',
  'login_data',
  'userInfo',
  'user_info',
  'user',
  'account',
  'tokenInfo',
  'token_info',
  'serviceToken',
  'service_token',
  'outsideServiceToken',
  'zone',
  'zoneInfo',
  'zone_info',
  'zoneAuth',
  'zone_auth',
  'zoneSession',
  'zone_session',
  'zoneTokenInfo',
  'zone_token_info',
];

/** 展平响应中的嵌套 Map（data/result/loginData/zone 等），用于字段容错。 */
export function collectMaps(root) {
  const out = [];
  const visit = (node, depth) => {
    if (node === null || typeof node !== 'object' || Array.isArray(node) || depth > 4) return;
    out.push(node);
    for (const key of NESTED_KEYS) {
      const child = node[key];
      if (child !== null && typeof child === 'object' && !Array.isArray(child)) {
        visit(child, depth + 1);
      }
    }
  };
  visit(root, 0);
  return out;
}

export function epochToDate(value) {
  if (typeof value !== 'number' || !Number.isFinite(value) || value <= 0) return null;
  const ms = value > 100000000000 ? Math.round(value) : Math.round(value * 1000);
  return new Date(ms);
}

export function parseDateValue(value) {
  if (value === null || value === undefined) return null;
  if (value instanceof Date) return Number.isNaN(value.getTime()) ? null : value;
  if (typeof value === 'number') return epochToDate(value);
  if (typeof value === 'string') {
    const s = value.trim();
    if (!s) return null;
    if (/^\d+(\.\d+)?$/.test(s)) return epochToDate(Number(s));
    const d = new Date(s);
    return Number.isNaN(d.getTime()) ? null : d;
  }
  return null;
}

/** 从 JWT 的 exp 推断过期时间（不校验签名；仅用于时效提示）。 */
export function jwtExpiry(token) {
  if (typeof token !== 'string') return null;
  const parts = token.split('.');
  if (parts.length !== 3) return null;
  try {
    const json = Buffer.from(parts[1], 'base64url').toString('utf8');
    const payload = JSON.parse(json);
    if (payload && typeof payload === 'object' && typeof payload.exp === 'number') {
      return epochToDate(payload.exp);
    }
  } catch {
    // 忽略非 JWT / 非法 payload
  }
  return null;
}

const LOGIN_TOKEN_KEYS = ['token', 'loginToken', 'login_token', 'tocToken', 'toc_token', 'accessToken', 'access_token'];
const USER_ID_KEYS = ['user_id', 'userId', 'userid', 'uid'];
const MOBILE_KEYS = ['mobile', 'mobilePhone', 'phone', 'phoneNumber', 'mobile_phone'];
const NICKNAME_KEYS = ['nick_name', 'nickname', 'nickName', 'userName', 'user_name'];
const EXPIRY_KEYS = ['expiry_time', 'expiryTime', 'expire_time', 'expireTime', 'expiresAt', 'expires_at', 'expiration'];

export function parseLoginFields(raw) {
  const empty = { loginToken: '', userId: '', phone: '', nickname: '', expiresAt: null };
  if (!raw || typeof raw !== 'object' || Array.isArray(raw)) return empty;
  const maps = collectMaps(raw);
  const loginToken = firstText(maps, LOGIN_TOKEN_KEYS);
  const userId = firstText(maps, USER_ID_KEYS);
  const phone = firstText(maps, MOBILE_KEYS);
  const nickname = firstText(maps, NICKNAME_KEYS);
  let expiresAt = parseDateValue(firstRaw(maps, EXPIRY_KEYS));
  if (!expiresAt) expiresAt = jwtExpiry(loginToken);
  return { loginToken, userId, phone, nickname, expiresAt };
}

const SWAP_TOKEN_KEYS = ['swapToken', 'swap_token', 'swap', 'g25Token', 'g25_token'];
const SAIC_USER_KEYS = ['saicUserId', 'saic_user_id', 'saicUserid', 'saic_userid'];
const ZONE_USER_KEYS = ['zoneUserId', 'zone_user_id', 'zoneUserid', 'zone_userid'];
const ZONE_TOKEN_KEYS = ['zoneAccessToken', 'zone_access_token', 'zoneToken', 'zone_token', 'zoneJwt', 'zone_jwt'];
const ZONE_CONTAINERS = ['zone', 'zoneInfo', 'zone_info', 'zoneAuth', 'zone_auth', 'zoneSession', 'zone_session', 'zoneTokenInfo', 'zone_token_info'];
const NESTED_ZONE_TOKEN_KEYS = ['accessToken', 'access_token', 'token', 'zoneAccessToken', 'zone_access_token', 'jwt'];

function lookupZoneToken(maps) {
  const direct = firstText(maps, ZONE_TOKEN_KEYS);
  if (direct) return direct;
  for (const map of maps) {
    for (const key of ZONE_CONTAINERS) {
      const child = map[key];
      if (child && typeof child === 'object' && !Array.isArray(child)) {
        const nested = firstText([child], NESTED_ZONE_TOKEN_KEYS);
        if (nested) return nested;
      }
    }
  }
  return '';
}

export function parseExchangeFields(raw) {
  const empty = {
    swapToken: '',
    saicUserId: '',
    zoneAccessToken: '',
    zoneUserId: '',
    userId: '',
    expiresAt: null,
  };
  if (!raw || typeof raw !== 'object' || Array.isArray(raw)) return empty;
  const maps = collectMaps(raw);
  const swapToken = firstText(maps, SWAP_TOKEN_KEYS);
  const saicDirect = firstText(maps, SAIC_USER_KEYS);
  const zoneAccessToken = lookupZoneToken(maps);
  const zoneUserId = firstText(maps, ZONE_USER_KEYS);
  const userId = firstText(maps, USER_ID_KEYS);
  let expiresAt = parseDateValue(firstRaw(maps, EXPIRY_KEYS));
  if (!expiresAt) expiresAt = jwtExpiry(zoneAccessToken);
  return {
    swapToken,
    // 个别响应只回 userId；旧版 mp 的 userid 无法进一步确认时以此兜底。
    saicUserId: saicDirect || userId,
    zoneAccessToken,
    zoneUserId,
    userId,
    expiresAt,
  };
}

// ---------------------------------------------------------------------------
// 车辆列表
// ---------------------------------------------------------------------------

function hasVin(map) {
  if (!map || typeof map !== 'object') return false;
  for (const key of ['vin', 'VIN', 'vinCode']) {
    const value = map[key];
    if (typeof value === 'string' && value.trim()) return true;
    if (typeof value === 'number') return true;
  }
  return false;
}

/** 提取车辆记录（data 列表/单对象/data.result.list/data.list/result.list 等多形态）。 */
export function extractVehicleRecords(raw) {
  const out = [];
  if (!raw || typeof raw !== 'object') return out;
  if (Array.isArray(raw)) {
    for (const item of raw) if (item && typeof item === 'object' && !Array.isArray(item)) out.push(item);
    return out;
  }
  const addFrom = (node, depth) => {
    if (node === null || node === undefined || depth > 5) return;
    if (Array.isArray(node)) {
      for (const item of node) {
        if (item && typeof item === 'object' && !Array.isArray(item)) out.push(item);
      }
      return;
    }
    if (typeof node !== 'object') return;
    if (hasVin(node)) {
      out.push(node);
      return;
    }
    for (const key of ['result', 'list', 'records', 'vehicles', 'rows', 'items', 'data', 'vehicleList', 'vehicle_list']) {
      if (!Object.prototype.hasOwnProperty.call(node, key)) continue;
      const before = out.length;
      addFrom(node[key], depth + 1);
      if (out.length > before) return;
    }
  };
  addFrom(raw.data, 0);
  if (out.length === 0) addFrom(raw.result, 0);
  if (out.length === 0 && hasVin(raw)) out.push(raw);
  return out;
}

function firstField(obj, keys) {
  if (!obj || typeof obj !== 'object') return null;
  for (const key of keys) {
    const value = obj[key];
    if (value === null || value === undefined) continue;
    if (typeof value === 'string' && value.trim()) return value.trim();
    if (typeof value === 'number') return String(value);
  }
  return null;
}

/** 将上游车辆记录标准化为内部结构；仅保留只读展示所需字段。 */
export function normalizeVehicle(record, source) {
  if (!record || typeof record !== 'object') return null;
  const vin = firstField(record, ['vin', 'VIN', 'vinCode']);
  if (!vin) return null;
  const isZone = source === 'zone';
  const modelName = isZone
    ? firstField(record, ['modelName', 'model_name', 'vehicleModelName', 'vehicle_model_name', 'model', 'vehicleModel', 'materialName', 'carModel'])
    : firstField(record, ['modelName', 'model_name', 'vehicleModel', 'vehicle_model', 'name']);
  const seriesName = isZone
    ? firstField(record, ['seriesName', 'series_name', 'vehicleSeriesName', 'vehicle_series_name', 'series'])
    : firstField(record, ['seriesName', 'series_name', 'vehicleSeriesName']);
  const plateNumber = isZone
    ? firstField(record, ['plateNumber', 'plate_number', 'vehicleNo', 'vehicle_no', 'licensePlate', 'license_plate'])
    : firstField(record, ['plateNumber', 'plate_number', 'vehicleNo', 'vehicle_no', 'licensePlate']);
  const relation = isZone
    ? firstField(record, ['relation', 'vehicleRelation', 'vehicle_relation', 'relationType'])
    : firstField(record, ['relation', 'relationType']);
  return {
    vin: vin.trim(),
    modelName,
    seriesName,
    plateNumber,
    relation,
    source: isZone ? 'zone' : 'legacy',
  };
}

export function parseVehicles(raw, source) {
  const records = extractVehicleRecords(raw);
  const seen = new Set();
  const out = [];
  for (const record of records) {
    const vehicle = normalizeVehicle(record, source);
    if (!vehicle || !vehicle.vin) continue;
    if (seen.has(vehicle.vin)) continue;
    seen.add(vehicle.vin);
    out.push(vehicle);
  }
  return out;
}

/** 取 envelope.data（若存在）；否则原样返回。 */
export function unwrapData(raw) {
  if (raw && typeof raw === 'object' && !Array.isArray(raw) && Object.prototype.hasOwnProperty.call(raw, 'data')) {
    return raw.data;
  }
  return raw;
}

/**
 * 解析旧版 mp 车图资源响应中的 `data.url`（参考 morelive：
 * `let data = object["data"] as? [String: Any]; return data.mgString("url")`）。
 * 只取 data.url；缺失/空/非字符串返回空串（由调用方判定为 protocol 错误）。
 * 宽容：若 data 下还有一层 result/url 包装也尝试读取。
 */
export function parseVehicleImageUrl(raw) {
  if (!raw || typeof raw !== 'object' || Array.isArray(raw)) return '';
  const data = raw.data;
  if (!data || typeof data !== 'object' || Array.isArray(data)) return '';
  const read = (obj) => {
    if (!obj || typeof obj !== 'object' || Array.isArray(obj)) return '';
    const value = obj.url;
    if (typeof value === 'string') return value.trim();
    if (typeof value === 'number') return String(value);
    return '';
  };
  const direct = read(data);
  if (direct) return direct;
  for (const key of ['result', 'data']) {
    const nested = read(data[key]);
    if (nested) return nested;
  }
  return '';
}

export { toText, firstText };
