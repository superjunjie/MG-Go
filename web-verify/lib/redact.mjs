// 脱敏工具（服务端专用）：所有返回浏览器的请求摘要/原始响应/诊断文本都必须先经过这里。
// 约定：
// - token / password / sign / cookie / userId / secret 一律替换为「[已隐藏]」；
// - VIN / 车牌 / 手机号 / 设备号 / 昵称做部分遮挡；
// - 其余字符串做兜底模式脱敏（Bearer、JWT、token=、手机号、VIN 形态）。
// 注意：本模块不包含任何签名密钥，也不向浏览器输出完整 token。

export const HIDDEN = '[已隐藏]';

/** 规范化键名：小写并去掉分隔符，便于匹配 snake_case / camelCase / kebab-case。 */
function canon(key) {
  return String(key ?? '').toLowerCase().replace(/[^a-z0-9]/g, '');
}

/** VIN 部分遮罩：保留前 3 位与后 4 位（与 App 当前隐私实现一致：LSJ******0001）。 */
export function maskVin(value) {
  const s = String(value ?? '').trim();
  if (!s) return '';
  if (s.length <= 8) return '****';
  return `${s.slice(0, 3)}******${s.slice(-4)}`;
}

/** 手机号部分遮罩：138****0707。 */
export function maskPhone(value) {
  const s = String(value ?? '').replace(/\s+/g, '');
  if (!s) return '';
  if (s.length >= 8) return `${s.slice(0, 3)}****${s.slice(-4)}`;
  if (s.length >= 4) return `${s.slice(0, 1)}****${s.slice(-1)}`;
  if (s.length >= 2) return `${s.slice(0, 1)}****`;
  return '****';
}

/** 车牌部分遮罩：保留前 2 个字符（省份简称 + 字母）。 */
export function maskPlate(value) {
  const s = String(value ?? '').trim().replace(/[·\s]/g, '');
  if (!s) return '';
  const chars = Array.from(s);
  if (chars.length <= 2) return '****';
  return `${chars.slice(0, 2).join('')}******`;
}

/** 昵称 / 用户名遮罩：仅保留首字符。 */
export function maskName(value) {
  const s = String(value ?? '').trim();
  if (!s) return '';
  if (s.length <= 1) return '*';
  return `${Array.from(s)[0]}**`;
}

/** 密钥 / appKey / 设备号等中等敏感值：保留前 4 后 4；过短则全遮。 */
export function maskSecret(value) {
  const s = String(value ?? '').trim();
  if (!s) return '';
  if (s.length <= 12) return '****';
  return `${s.slice(0, 4)}…${s.slice(-4)}`;
}

export function maskDeviceId(value) {
  return maskSecret(value);
}

/** 会话里展示 token 信息：只返回是否存在 / 长度 / 前缀掩码，绝不返回完整 token。 */
export function maskTokenInfo(value) {
  if (typeof value !== 'string' || value.length === 0) {
    return { present: false, length: 0, prefix: '' };
  }
  return {
    present: true,
    length: value.length,
    prefix: value.length >= 12 ? `${value.slice(0, 4)}…` : '****',
  };
}

const HIDDEN_KEYS = new Set([
  'sign',
  'xsign',
  'signature',
  'appsign',
  'session',
  'sessionid',
  'uid',
  'ticket',
  'privatekey',
]);

/** 键名是否属于必须整体隐藏的敏感字段。 */
export function isHiddenKey(key) {
  const k = canon(key);
  if (!k) return false;
  if (HIDDEN_KEYS.has(k)) return true;
  if (k.includes('token')) return true;
  if (k.includes('password') || k.includes('passwd') || k === 'pwd') return true;
  if (k.includes('secret')) return true;
  if (k.includes('cookie')) return true;
  if (k.includes('authorization')) return true;
  if (k.includes('credential')) return true;
  if (k.includes('jwt')) return true;
  if (k.includes('userid')) return true;
  return false;
}

const PLATE_KEYS = new Set([
  'plate',
  'platenumber',
  'licenseplate',
  'licenceplate',
  'licensplate',
  'vehicleno',
  'vehiclenumber',
  'vehicleplatenumber',
  'carplate',
  'carnumber',
  'carno',
  'plateno',
  'hphm',
  'vehiclenumberplate',
]);

/** 键名属于需要部分遮罩的字段时返回遮罩类型，否则返回 null。 */
function maskKindForKey(key) {
  const k = canon(key);
  if (!k) return null;
  if (k === 'vin' || k === 'vincode' || k === 'vehiclevin' || k === 'vinmasked') {
    return k === 'vinmasked' ? null : 'vin';
  }
  if (PLATE_KEYS.has(k)) return 'plate';
  if (k.includes('mobile') || k.includes('phone')) return 'phone';
  if (
    k === 'nickname' ||
    k === 'username' ||
    k === 'usernickname' ||
    k === 'displayname'
  ) {
    return 'name';
  }
  if (
    k === 'deviceid' ||
    k === 'tdeviceid' ||
    k === 'uuid' ||
    k === 'deviceuuid' ||
    k === 'xdeviceid'
  ) {
    return 'device';
  }
  if (k === 'appkey' || k === 'xappkey') return 'secret';
  return null;
}

function applyMask(kind, value) {
  switch (kind) {
    case 'vin':
      return maskVin(value);
    case 'plate':
      return maskPlate(value);
    case 'phone':
      return maskPhone(value);
    case 'name':
      return maskName(value);
    case 'device':
      return maskDeviceId(value);
    case 'secret':
      return maskSecret(value);
    default:
      return value;
  }
}

/** 文本兜底脱敏：处理不方便按 JSON 键处理的字符串（错误消息、非 JSON 响应等）。 */
export function redactText(input) {
  let s = String(input ?? '');
  if (!s) return s;

  // Bearer / Basic 令牌
  s = s.replace(/\b(Bearer|Basic)\s+[A-Za-z0-9._~+/=-]+/gi, (_m, scheme) => `${scheme} ${HIDDEN}`);

  // JWT 形态
  s = s.replace(/\beyJ[A-Za-z0-9_-]{6,}\.[A-Za-z0-9_-]{6,}\.[A-Za-z0-9_-]*/g, HIDDEN);

  // key=value / key: value 形态（含 URL 编码与 JSON 引号键）
  const sensitiveKeys =
    'x-token|x-sign|x-appkey|access_token|refresh_token|loginToken|login_token|swapToken|swap_token|zoneAccessToken|zone_access_token|accessToken|refreshToken|password|passwd|pwd|token|sign|secret|appSecret|app_secret|cookie|authorization|userid|userId|saicUserId|zoneUserId';
  s = s.replace(
    new RegExp(
      `(["']?)(?<![A-Za-z0-9_])((?:${sensitiveKeys}))\\1\\s*([:=])\\s*("[^"]*"|'[^']*'|[^\\s,&;}"']+)`,
      'gi',
    ),
    (_m, _q, key, sep) => `${key}${sep}${HIDDEN}`,
  );

  // 手机号（11 位大陆手机号）
  s = s.replace(/(?<!\d)1[3-9]\d{9}(?!\d)/g, (m) => maskPhone(m));

  // VIN（17 位大写字母数字，排除 I/O/Q）
  s = s.replace(/\b[A-HJ-NPR-Z0-9]{17}\b/g, (m) => maskVin(m));

  // 长十六进制串（appSecret / 设备号 / 签名原料等）
  s = s.replace(/\b[0-9a-fA-F]{32,}\b/g, '****');

  return s;
}

/** 递归脱敏任意 JSON 值（返回新对象，不修改入参）。 */
export function sanitizeValue(value, { key = null, depth = 0 } = {}) {
  if (depth > 40) return '[嵌套过深]';
  if (key !== null && isHiddenKey(key)) return HIDDEN;

  const maskKind = key === null ? null : maskKindForKey(key);

  if (value === null || value === undefined) return value;
  if (Array.isArray(value)) {
    return value.map((item) => sanitizeValue(item, { key, depth: depth + 1 }));
  }
  if (typeof value === 'object') {
    if (maskKind && typeof value !== 'object') {
      return applyMask(maskKind, value);
    }
    const out = {};
    for (const [k, v] of Object.entries(value)) {
      out[k] = sanitizeValue(v, { key: k, depth: depth + 1 });
    }
    return out;
  }
  if (maskKind === 'phone' || maskKind === 'vin' || maskKind === 'plate' || maskKind === 'secret') {
    return applyMask(maskKind, value);
  }
  if (maskKind === 'name') return applyMask(maskKind, value);
  if (maskKind === 'device') return applyMask(maskKind, value);

  if (typeof value === 'string') return redactText(value);
  return value;
}

/** 请求头脱敏（仅用于展示；实际发送使用原始头）。 */
export function sanitizeHeaders(headers) {
  const out = {};
  if (!headers || typeof headers !== 'object') return out;
  for (const [name, rawValue] of Object.entries(headers)) {
    const lower = String(name).toLowerCase();
    const value = rawValue === undefined || rawValue === null ? '' : String(rawValue);
    if (
      lower === 'cookie' ||
      lower === 'set-cookie' ||
      lower === 'authorization' ||
      lower === 'sign' ||
      lower === 'x-sign' ||
      lower === 'token' ||
      lower === 'x-token' ||
      lower === 'userid' ||
      lower.includes('token') ||
      lower.includes('cookie') ||
      lower.includes('authorization') ||
      lower.includes('secret') ||
      lower === 'sign' ||
      lower === 'appsecret'
    ) {
      out[name] = HIDDEN;
    } else if (lower === 'x-appkey' || lower === 'appkey') {
      out[name] = maskSecret(value);
    } else if (lower === 't-deviceid' || lower === 'uuid' || lower === 'x-deviceid') {
      out[name] = maskDeviceId(value);
    } else if (lower === 'vin') {
      out[name] = maskVin(value);
    } else if (lower === 'path') {
      out[name] = redactText(value);
    } else {
      out[name] = redactText(value);
    }
  }
  return out;
}

/** 请求摘要（返回浏览器）。body 传对象时会递归脱敏；字符串则做文本脱敏。 */
export function sanitizeRequestSummary({ method, url, headers, body = null } = {}) {
  let safeBody = null;
  if (body !== null && body !== undefined) {
    if (typeof body === 'string') {
      safeBody = redactText(body);
    } else {
      safeBody = sanitizeValue(body);
    }
  }
  return {
    method: String(method ?? '').toUpperCase(),
    url: redactText(String(url ?? '')),
    headers: sanitizeHeaders(headers),
    body: safeBody,
  };
}

/**
 * 脱敏原始响应：
 * - 返回 { isJson, text, json }，其中 text 是可直接展示的「脱敏后原始响应」字符串；
 * - JSON 响应先 parse 再递归脱敏，避免破坏结构；非 JSON 做文本兜底脱敏。
 */
export function sanitizeRawResponseText(rawText) {
  const raw = String(rawText ?? '');
  if (!raw.trim()) {
    return { isJson: false, text: '', json: null };
  }
  try {
    const parsed = JSON.parse(raw);
    const safe = sanitizeValue(parsed);
    return { isJson: true, text: JSON.stringify(safe, null, 2), json: safe };
  } catch {
    return { isJson: false, text: redactText(raw), json: null };
  }
}

/** 错误消息 / 诊断文案脱敏：去换行/折叠空白 + 截断，不泄露 URL、token、VIN、手机号。 */
export function sanitizeMessage(message, { maxLength = 300 } = {}) {
  if (message === null || message === undefined) return '';
  let s = String(message).replace(/\s+/g, ' ').trim();
  if (!s) return '';
  s = redactText(s);
  s = s
    .replace(/<[^>]+>/g, ' ')
    .replace(/\s+/g, ' ')
    .trim();
  if (s.length > maxLength) s = `${s.slice(0, maxLength - 1)}…`;
  return s;
}
