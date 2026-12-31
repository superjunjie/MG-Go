// 协议基础：Banma/Zone 签名、nonce、表单编码、登录/交换载荷构造、能耗参数构造。
// 与 App（lib/services/mg/mg_signer.dart、mg_client.dart）保持同一套签名与字段约定：
// - Banma：sort([data, path, timestamp, appType]).join('')，HMAC-SHA256，
//   Base64URL 无填充；path 为不含 /app-mp 的相对路径。
// - Zone：nonce + "\n" + timestamp + "\n" + METHOD + "\n" + path + "\n" + appKey，
//   HMAC-SHA256，标准 Base64（44 字符）。
// - 登录默认字段用 mobile（不是 mobilePhone）；nonce 自动追加。

import { createHmac, randomInt, randomUUID } from 'node:crypto';
import {
  BANMA_API_PREFIX,
  BANMA_CONFIG,
  BANMA_PATHS,
  LEGACY_MP_CONFIG,
  ZONE_HEADER_VALUES,
  ZONE_PATHS,
} from './config.mjs';

export class InputError extends Error {
  constructor(message) {
    super(message);
    this.name = 'InputError';
    this.code = 'INVALID_INPUT';
  }
}

export class TemplateError extends Error {
  constructor(message) {
    super(message);
    this.name = 'TemplateError';
    this.code = 'INVALID_TEMPLATE';
  }
}

export class PayloadError extends Error {
  constructor(message) {
    super(message);
    this.name = 'PayloadError';
    this.code = 'INVALID_PAYLOAD';
  }
}

// ---------------------------------------------------------------------------
// Banma
// ---------------------------------------------------------------------------

/** 归一化 Banma 签名/请求路径：去掉 /app-mp 前缀与多余前导 /。 */
export function banmaNormalizePath(path) {
  let p = String(path ?? '').trim();
  if (p.startsWith(`${BANMA_API_PREFIX}/`)) {
    p = p.slice(BANMA_API_PREFIX.length + 1);
  } else if (p === BANMA_API_PREFIX) {
    p = '';
  } else if (p.startsWith('app-mp/')) {
    p = p.slice('app-mp/'.length);
  }
  while (p.startsWith('/')) p = p.slice(1);
  return p;
}


/** Banma 签名材料：按 UTF-16 码元排序后拼接（JS 默认 sort 与 Java/Dart 一致）。 */
export function banmaMessage({ path, timestamp, data, appType = BANMA_CONFIG.appType }) {
  return [String(data), String(path), String(timestamp), String(appType)].sort().join('');
}

/**
 * Banma 生产签名：相对 path（自动归一化）+ Base64URL 无填充。
 * 固定向量见 test.mjs 与 docs/PROTOCOL.md。
 */
export function banmaSign({ path, timestamp, data, appType = BANMA_CONFIG.appType, privateKey = BANMA_CONFIG.privateKey }) {
  const msg = banmaMessage({
    path: banmaNormalizePath(path),
    timestamp,
    data,
    appType,
  });
  return createHmac('sha256', privateKey).update(msg, 'utf8').digest('base64url');
}

/** Banma nonce：privateKey + UUID v4；仅放进请求体 data，不写日志。 */
export function makeBanmaNonce({ uuid } = {}) {
  const id = uuid === undefined ? randomUUID() : String(uuid);
  return `${BANMA_CONFIG.privateKey}${id}`;
}

/** 表单编码：data=<URL 编码的紧凑 JSON>（application/x-www-form-urlencoded）。 */
export function formEncode(dataJson) {
  return new URLSearchParams({ data: dataJson }).toString();
}

// ---------------------------------------------------------------------------
// Zone
// ---------------------------------------------------------------------------

/** Zone 签名材料：nonce\ntimestamp\nMETHOD\npath\nappKey（METHOD 统一大写）。 */
export function zoneMaterial({ nonce, timestamp, method, path, appKey }) {
  return `${nonce}\n${timestamp}\n${String(method).toUpperCase()}\n${path}\n${appKey}`;
}

/** Zone 签名：标准 Base64 的 HMAC-SHA256（44 字符，无换行）。 */
export function zoneSign({ nonce, timestamp, method, path, appKey, appSecret }) {
  const msg = zoneMaterial({ nonce, timestamp, method, path, appKey });
  return createHmac('sha256', appSecret).update(msg, 'utf8').digest('base64');
}

/**
 * Zone nonce：timestamp + 16~20 位小写字母数字。
 * randomInt 可注入用于测试（默认 node:crypto.randomInt）。
 */
export function makeZoneNonce(timestamp, length = 16, randomIntFn = randomInt, chars = 'abcdefghijklmnopqrstuvwxyz0123456789') {
  const n = Math.min(20, Math.max(16, Number.isFinite(length) ? Math.trunc(length) : 16));
  let out = String(timestamp);
  for (let i = 0; i < n; i += 1) {
    const idx = randomIntFn(chars.length);
    out += chars[idx];
  }
  return out;
}

/** x-token 头取值：raw 原样；bearer 时若已有 Bearer 前缀则不重复拼接。 */
export function authorizeZoneToken(token, style = 'raw') {
  const value = String(token ?? '').trim();
  if (!value) return '';
  if (style === 'bearer') {
    if (/^bearer\s+/i.test(value)) return value;
    return `Bearer ${value}`;
  }
  return value;
}

/** 构造 Zone 请求头（车辆/车况/能耗统一带齐 App 的富客户端头）。 */
export function buildZoneHeaders({
  method,
  path,
  timestamp,
  nonce,
  sign,
  token,
  appKey,
  deviceId,
  includeVin = null,
}) {
  const headers = {
    'x-timestamp': timestamp,
    'x-nonce': nonce,
    'x-appKey': appKey,
    'x-sign': sign,
    'x-token': token,
    'x-v': ZONE_HEADER_VALUES.xVersion,
    't-devicetype': ZONE_HEADER_VALUES.deviceType,
    't-devicename': ZONE_HEADER_VALUES.deviceName,
    'x-source': ZONE_HEADER_VALUES.source,
    'Content-Type': ZONE_HEADER_VALUES.jsonContentType,
    't-brand': ZONE_HEADER_VALUES.brand,
    't-channel': ZONE_HEADER_VALUES.channel,
    't-tenantcode': ZONE_HEADER_VALUES.tenantCode,
    'sdk-version-name': ZONE_HEADER_VALUES.sdkVersionName,
    'sdk-version-code': ZONE_HEADER_VALUES.sdkVersionCode,
    't-usertype': ZONE_HEADER_VALUES.userType,
    't-osversion': ZONE_HEADER_VALUES.osVersion,
    't-deviceversion': ZONE_HEADER_VALUES.deviceVersion,
    't-devicescreen': ZONE_HEADER_VALUES.deviceScreen,
    't-platform': ZONE_HEADER_VALUES.platform,
    't-deviceid': deviceId,
    path,
  };
  if (includeVin) headers.vin = includeVin;
  return headers;
}

// ---------------------------------------------------------------------------
// 登录 / 令牌交换载荷
// ---------------------------------------------------------------------------

/**
 * 登录字段变体：
 * - default：App 当前默认（账号字段 mobile，已由真实 delta 探测确认）；
 * - compat：兼容候选字段（用于进一步排查字段名/加密/风控）；
 * - custom：用户自定义 JSON 模板（占位符 {{phone}} {{password}} {{deviceId}} {{nonce}}）。
 */
export const LOGIN_VARIANTS = Object.freeze([
  Object.freeze({
    id: 'default',
    label: '默认（App 对齐：mobile）',
    description:
      'mobile / password / brandCode / appType / deviceId / platformType / appVersion + 自动 nonce',
  }),
  Object.freeze({
    id: 'compat',
    label: '兼容候选字段',
    description:
      '同时发送 account/mobilePhone/mobile/phone/userName/loginName 与 password/passwd/pwd；仅用于排查，可能触发风控',
  }),
  Object.freeze({
    id: 'custom',
    label: '自定义 JSON 模板',
    description: '占位符：{{phone}} {{password}} {{deviceId}} {{nonce}}；未含 nonce 时自动追加',
  }),
]);

export const EXCHANGE_VARIANTS = Object.freeze([
  Object.freeze({
    id: 'default',
    label: '默认（App 对齐）',
    description: 'types:[1,2] / deviceId / token(loginToken) / brandCode / 自动 nonce',
  }),
  Object.freeze({
    id: 'custom',
    label: '自定义 JSON 模板',
    description: '占位符：{{loginToken}} {{deviceId}} {{nonce}}；未含 nonce 时自动追加',
  }),
]);

const LOGIN_PLACEHOLDERS = Object.freeze(['phone', 'password', 'deviceId', 'nonce']);
const EXCHANGE_PLACEHOLDERS = Object.freeze(['loginToken', 'deviceId', 'nonce']);

function escapeJsonString(value) {
  if (value === undefined || value === null) {
    throw new TemplateError('自定义模板占位符缺少可用取值');
  }
  // 占位符设计为放在 JSON 字符串引号内；这里只做字符串内容转义，不添加外层引号。
  return JSON.stringify(String(value)).slice(1, -1);
}

/** 渲染自定义 JSON 模板（占位符必须以字符串形式放在引号内；返回值必须是 JSON 对象）。 */
export function renderCustomTemplate(template, values, allowedKeys) {
  if (typeof template !== 'string' || !template.trim()) {
    throw new TemplateError('自定义 JSON 模板不能为空');
  }
  const allowed = allowedKeys || Object.keys(values || {});
  const allowedSet = new Set(allowed);
  const source = String(template);
  const rendered = source.replace(/\{\{\s*([A-Za-z0-9_]+)\s*\}\}/g, (_m, name) => {
    if (!allowedSet.has(name)) {
      throw new TemplateError(
        `自定义模板包含不支持的占位符：{{${name}}}（支持：${allowed.map((k) => `{{${k}}}`).join(' ')}）`,
      );
    }
    return escapeJsonString(values[name]);
  });
  if (/\{\{[^}]*\}\}/.test(rendered)) {
    throw new TemplateError(
      `自定义模板包含无法识别的占位符（支持：${allowed.map((k) => `{{${k}}}`).join(' ')}）`,
    );
  }
  let parsed;
  try {
    parsed = JSON.parse(rendered);
  } catch {
    throw new TemplateError(
      '自定义 JSON 模板解析失败：请检查 JSON 语法，并确保占位符位于字符串引号内（例如 "mobile":"{{phone}}"）',
    );
  }
  if (parsed === null || typeof parsed !== 'object' || Array.isArray(parsed)) {
    throw new TemplateError('自定义 JSON 模板必须是 JSON 对象');
  }
  return parsed;
}

/**
 * 构造 loginV2 请求体：
 * - 默认：{mobile, password, brandCode:'2', appType:'MG', deviceId, platformType:'android', appVersion:'2.3.1', nonce}
 * - 兼容：account/mobilePhone/mobile/phone/userName/loginName + password/passwd/pwd + 公共字段 + nonce
 * - 自定义：按模板替换占位符；若模板不含 nonce 键则自动追加 nonce。
 * 注意：手机号不要用 mobilePhone 作为唯一账号字段（旧默认已由真实探测证明会得到 14034 手机号为空）。
 */
export function buildLoginPayload({
  variant = 'default',
  phone,
  password,
  deviceId,
  nonce,
  customJson = '',
} = {}) {
  const v = variant || 'default';
  const phoneText = String(phone ?? '').trim();
  const passwordText = String(password ?? '');
  const deviceText = String(deviceId ?? '').trim();
  if (!phoneText) throw new PayloadError('手机号不能为空');
  if (!passwordText) throw new PayloadError('密码不能为空');
  if (!deviceText) throw new PayloadError('deviceId 不能为空');
  const nonceText = nonce === undefined || nonce === null || nonce === ''
    ? makeBanmaNonce()
    : String(nonce);

  if (v === 'default') {
    return {
      mobile: phoneText,
      password: passwordText,
      brandCode: BANMA_CONFIG.brandCode,
      appType: BANMA_CONFIG.appId,
      deviceId: deviceText,
      platformType: 'android',
      appVersion: BANMA_CONFIG.versionCode,
      nonce: nonceText,
    };
  }
  if (v === 'compat') {
    return {
      account: phoneText,
      mobilePhone: phoneText,
      mobile: phoneText,
      phone: phoneText,
      userName: phoneText,
      loginName: phoneText,
      password: passwordText,
      passwd: passwordText,
      pwd: passwordText,
      brandCode: BANMA_CONFIG.brandCode,
      appType: BANMA_CONFIG.appId,
      deviceId: deviceText,
      platformType: 'android',
      appVersion: BANMA_CONFIG.versionCode,
      nonce: nonceText,
    };
  }
  if (v === 'custom') {
    const obj = renderCustomTemplate(
      customJson,
      { phone: phoneText, password: passwordText, deviceId: deviceText, nonce: nonceText },
      LOGIN_PLACEHOLDERS,
    );
    if (!Object.prototype.hasOwnProperty.call(obj, 'nonce')) obj.nonce = nonceText;
    return obj;
  }
  throw new PayloadError(`未知登录字段变体：${v}`);
}

/** 构造 getOutSideServiceToken 请求体（默认与 App 对齐）。 */
export function buildExchangePayload({
  variant = 'default',
  loginToken,
  deviceId,
  nonce,
  customJson = '',
} = {}) {
  const v = variant || 'default';
  const tokenText = String(loginToken ?? '').trim();
  const deviceText = String(deviceId ?? '').trim();
  if (!tokenText) throw new PayloadError('loginToken 不能为空（请先完成登录）');
  if (!deviceText) throw new PayloadError('deviceId 不能为空');
  const nonceText = nonce === undefined || nonce === null || nonce === ''
    ? makeBanmaNonce()
    : String(nonce);

  if (v === 'default') {
    return {
      types: [1, 2],
      deviceId: deviceText,
      token: tokenText,
      brandCode: BANMA_CONFIG.brandCode,
      nonce: nonceText,
    };
  }
  if (v === 'custom') {
    const obj = renderCustomTemplate(
      customJson,
      { loginToken: tokenText, deviceId: deviceText, nonce: nonceText },
      EXCHANGE_PLACEHOLDERS,
    );
    if (!Object.prototype.hasOwnProperty.call(obj, 'nonce')) obj.nonce = nonceText;
    return obj;
  }
  throw new PayloadError(`未知令牌交换变体：${v}`);
}

// ---------------------------------------------------------------------------
// 能耗参数（mm / pt / body）
// ---------------------------------------------------------------------------

export const ENERGY_KINDS = Object.freeze([
  'config',
  'accumulate',
  'summary',
  'trend',
  'driving',
  'charging',
]);

export const ENERGY_KIND_META = Object.freeze({
  config: Object.freeze({ id: 'config', label: '配置', method: 'GET' }),
  accumulate: Object.freeze({ id: 'accumulate', label: '累计数据', method: 'GET' }),
  summary: Object.freeze({ id: 'summary', label: '月度总览', method: 'POST' }),
  trend: Object.freeze({ id: 'trend', label: '能耗趋势', method: 'POST' }),
  driving: Object.freeze({ id: 'driving', label: '驾驶行为', method: 'POST' }),
  charging: Object.freeze({ id: 'charging', label: '充电行为', method: 'POST' }),
});

const MONTH_KINDS = new Set(['summary', 'trend', 'driving', 'charging']);

/** 规范化月份：接受 YYYY-MM / YYYYMM（宽容 /），返回 {month:'YYYY-MM', mm:'YYYYMM', year, mon}。 */
export function normalizeMonth(month) {
  const raw = String(month ?? '').trim();
  const compact = raw.replace(/[-/]/g, '');
  if (!/^\d{6}$/.test(compact)) {
    throw new InputError('月份格式应为 YYYY-MM（例如 2026-12）');
  }
  const year = Number(compact.slice(0, 4));
  const mon = Number(compact.slice(4, 6));
  if (mon < 1 || mon > 12) throw new InputError('月份超出范围（01-12）');
  return {
    month: `${compact.slice(0, 4)}-${compact.slice(4, 6)}`,
    mm: compact,
    year,
    mon,
  };
}

function pad2(n) {
  return String(n).padStart(2, '0');
}

/** 本地时间格式化为 YYYY-MM-DDTHH:mm:ss（与 App controller 的 pt 规则一致）。 */
export function formatLocalPt(date) {
  const d = date instanceof Date ? date : new Date(date);
  return `${d.getFullYear()}-${pad2(d.getMonth() + 1)}-${pad2(d.getDate())}T${pad2(d.getHours())}:${pad2(d.getMinutes())}:${pad2(d.getSeconds())}`;
}

/**
 * 解析 pt：
 * - 显式传入且非空：校验 YYYY-MM-DDTHH:mm:ss 后原样使用；
 * - 为空：当前月取 now 的本地时间；历史月取该月最后一天 23:59:59（与 App 的月度窗口一致）。
 */
export function resolvePt({ month, pt, now = new Date() } = {}) {
  const explicit = String(pt ?? '').trim();
  if (explicit) {
    if (!/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}$/.test(explicit)) {
      throw new InputError('pt 格式应为 YYYY-MM-DDTHH:mm:ss');
    }
    return explicit;
  }
  const m = normalizeMonth(month);
  const current = now instanceof Date ? now : new Date(now);
  if (current.getFullYear() === m.year && current.getMonth() + 1 === m.mon) {
    return formatLocalPt(current);
  }
  const lastDay = new Date(m.year, m.mon, 0, 23, 59, 59);
  return formatLocalPt(lastDay);
}

/**
 * 构造能耗/驾驶/充电请求规格（不发送请求；便于单测）。
 * 返回 {kind, method, path, body, meta:{month,mm,pt,code}}。
 * - config/accumulate：GET，无 body；
 * - summary/trend：POST {vin, code:'NHSJ', mm, pt}；
 * - driving：POST {vin, code:'NHSJ', mm, pt} + 可选 updateTime / isAiSmartDriving；
 * - charging：POST {vin, code:'NHSJ', mm, pt} + 可选 updateTime；永不包含 isAiSmartDriving。
 */
export function buildEnergySpec({
  kind,
  vin,
  month,
  pt,
  code,
  updateTime,
  isAiSmartDriving,
  now = new Date(),
} = {}) {
  const k = String(kind ?? '').trim();
  if (!ENERGY_KINDS.includes(k)) throw new InputError('未知能耗接口类型');
  const vinText = String(vin ?? '').trim();
  if (!vinText) throw new InputError('车辆 VIN 不能为空');
  const codeText = String(code ?? '').trim() || 'NHSJ';
  const encodedVin = encodeURIComponent(vinText);
  const encodedCode = encodeURIComponent(codeText);

  if (k === 'config') {
    return {
      kind: k,
      method: 'GET',
      path: `${ZONE_PATHS.energyConfigPrefix}/${encodedCode}/${encodedVin}`,
      body: null,
      meta: { month: null, mm: null, pt: null, code: codeText },
    };
  }
  if (k === 'accumulate') {
    return {
      kind: k,
      method: 'GET',
      path: `${ZONE_PATHS.energyAccumulatePrefix}/${encodedVin}`,
      body: null,
      meta: { month: null, mm: null, pt: null, code: null },
    };
  }

  // 月度接口：必须提供 month（支持 YYYY-MM / YYYYMM）。
  const normalized = normalizeMonth(month);
  const resolvedPt = resolvePt({ month: normalized.month, pt, now });
  const useCode = k === 'driving' || k === 'charging' ? codeText : 'NHSJ';
  const body = {
    vin: vinText,
    code: useCode,
    mm: normalized.mm,
    pt: resolvedPt,
  };
  const updateText = String(updateTime ?? '').trim();
  if (updateText) body.updateTime = updateText;
  if (k === 'driving' && typeof isAiSmartDriving === 'boolean') {
    body.isAiSmartDriving = isAiSmartDriving;
  }
  let path;
  if (k === 'summary') path = ZONE_PATHS.energySummary;
  else if (k === 'trend') path = ZONE_PATHS.energyTrend;
  else if (k === 'driving') path = ZONE_PATHS.drivingBehavior;
  else path = ZONE_PATHS.chargingBehavior;

  return {
    kind: k,
    method: 'POST',
    path,
    body,
    meta: {
      month: normalized.month,
      mm: normalized.mm,
      pt: resolvedPt,
      code: useCode,
    },
  };
}

// ---------------------------------------------------------------------------
// 旧版 mp 官方车图资源（GET + query data=；无 sign）
// ---------------------------------------------------------------------------

/** RFC3986 百分号编码（unreserved 仅 A-Za-z0-9-._~；用于旧版 mp GET 的 data= query）。 */
export function encodeRfc3986(value) {
  return encodeURIComponent(String(value ?? '')).replace(
    /[!'()*]/g,
    (ch) => `%${ch.charCodeAt(0).toString(16).toUpperCase()}`,
  );
}

/**
 * 构造旧版 mp 车图资源请求体（query `data` 的 JSON）：
 * `{vin, ostype:"IOS", appVersion:"2.0", appId:"MG", timestamp, token}`。
 * 与参考实现 LiveAPIClient.vehicleImageResource / call 对齐（GET + data query）。
 */
export function buildVehicleImagePayload({ vin, swapToken, timestamp } = {}) {
  const v = String(vin ?? '').trim();
  const token = String(swapToken ?? '').trim();
  const ts = String(timestamp ?? '').trim();
  if (!v) throw new InputError('车辆 VIN 不能为空');
  if (!token) throw new InputError('缺少 swapToken（请先完成令牌交换）');
  if (!ts) throw new InputError('timestamp 不能为空');
  return {
    vin: v,
    ostype: LEGACY_MP_CONFIG.imageOstype,
    appVersion: LEGACY_MP_CONFIG.imageAppVersion,
    appId: LEGACY_MP_CONFIG.appId,
    timestamp: ts,
    token,
  };
}

export { BANMA_PATHS };
export const MONTH_ENERGY_KINDS = MONTH_KINDS;
