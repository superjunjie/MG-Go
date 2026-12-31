// 高德本机验证台 · 纯函数库（无第三方依赖）。
// 安全约定：不发真实网络请求（除 resolveShareUrl/fetchJson 由调用方显式注入 fetchImpl）；
// 所有面向浏览器的摘要不包含 cookie / token / 完整手机号。

export const AMAP_HOSTS = ['amap.com', 'gaode.com', 'autonavi.com'];
export const SHARE_HOSTS = ['surl.amap.com', 'amap.com', 'www.amap.com', 'static3.amap.com', 'static8.autonavi.com'];

export function isAmapHost(host) {
  const h = String(host || '').toLowerCase().replace(/\.$/, '');
  return AMAP_HOSTS.some((base) => h === base || h.endsWith('.' + base));
}

/** 从用户粘贴文本中提取第一个 http(s) URL；支持裸短链 surl.amap.com/xxx。 */
export function extractShareUrl(text) {
  const raw = String(text ?? '').trim();
  if (!raw) return '';
  const m = raw.match(/https?:\/\/[^\s"'<>，。；、）)]+/i);
  if (m) return m[0].replace(/[.,;，。；）)]+$/, '');
  const bare = raw.match(/\b(?:surl\.amap\.com|www\.amap\.com|static3\.amap\.com)\/[^\s"'<>，。；、）)]+/i);
  return bare ? `https://${bare[0]}` : '';
}

/** 从 static3 行程报告页 URL 中提取 urlParameter（原始编码值，未解码）。 */
export function extractUrlParameter(url) {
  try {
    const parsed = new URL(url);
    return parsed.searchParams.get('urlParameter') || '';
  } catch {
    return '';
  }
}

/** 高德 naviType 编码（来自公开分享页 JS 与 MotoNav 解析经验）。 */
export function naviTypeLabel(code) {
  const n = Number(code);
  if (n === 2) return '驾车';
  if (n === 9) return '摩托车';
  if (n === 1 || n === 4) return '骑行/步行';
  if (n === 3) return '公交';
  return n ? `其他(${n})` : '未知';
}

/** 递归脱敏与截断：用于展示高德返回，不暴露 cookie/token/手机号/完整昵称。 */
export function sanitizeForDisplay(value, { maxDepth = 8, maxString = 600 } = {}) {
  const seen = new WeakSet();
  const walk = (v, depth) => {
    if (v === null || v === undefined) return v;
    if (typeof v === 'string') {
      return v.length > maxString ? v.slice(0, maxString) + `…[截断 ${v.length} 字]` : v;
    }
    if (typeof v === 'number' || typeof v === 'boolean') return v;
    if (depth > maxDepth) return '[层级过深]';
    if (Array.isArray(v)) {
      const arr = v.slice(0, 80).map((x) => walk(x, depth + 1));
      if (v.length > 80) arr.push(`…[其余 ${v.length - 80} 项未展示]`);
      return arr;
    }
    if (typeof v === 'object') {
      if (seen.has(v)) return '[循环引用]';
      seen.add(v);
      const out = {};
      for (const [k, val] of Object.entries(v)) {
        if (/^(cookie|set-cookie|token|access[_-]?token|refresh[_-]?token|session(id)?|ticket|password|passwd|secret|appkey|appsecret|sign|x-sign|authorization)$/i.test(k)) {
          out[k] = '[已隐藏]';
        } else if (/^(mobile|phone|phoneNumber|mobilePhone|ownerMobile)$/i.test(k) && typeof val === 'string' && val.length >= 7) {
          out[k] = maskPhone(val);
        } else if (/^(nickName|nickname|userName|nick)$/i.test(k) && typeof val === 'string' && val.length > 1) {
          out[k] = maskName(val);
        } else if (k === 'urlParameter' || k === 'param') {
          out[k] = '[已隐藏]';
        } else {
          out[k] = walk(val, depth + 1);
        }
      }
      return out;
    }
    return String(v);
  };
  return walk(value, 0);
}

export function maskPhone(value) {
  const s = String(value ?? '');
  if (s.length <= 4) return '****';
  if (s.length <= 7) return s.slice(0, 2) + '****';
  return s.slice(0, 3) + '****' + s.slice(-4);
}

export function maskName(value) {
  const s = String(value ?? '').trim();
  if (!s) return '';
  if (s.length <= 1) return s + '*';
  return s[0] + '*'.repeat(Math.max(1, Math.min(3, s.length - 1)));
}

/** 只返回安全的公开状态给浏览器（不含 cookie/二维码原始 token 以外的敏感值）。 */
export function publicState(state) {
  const s = state || {};
  return {
    ok: Boolean(s.ok),
    phase: s.phase || 'starting',
    error: s.error || null,
    qrDataUrl: s.qrDataUrl || '',
    qrUpdatedAt: s.qrUpdatedAt || null,
    statusText: s.statusText || '',
    scanned: Boolean(s.scanned),
    loggedIn: Boolean(s.loggedIn),
    user: s.user || null,
    cookieNames: Array.isArray(s.cookieNames) ? s.cookieNames : [],
    cookieCount: Number(s.cookieCount || 0),
    loginAt: s.loginAt || null,
    lastCheckAt: s.lastCheckAt || null,
    chromeReady: Boolean(s.chromeReady),
    note: s.note || '',
  };
}

/** 用高德页面同款 URL 解析分享短链（手工跟随 3xx，不自动跳外域）。 */
export async function resolveShareUrl(input, { fetchImpl = globalThis.fetch, timeoutMs = 15000 } = {}) {
  const url = extractShareUrl(input);
  if (!url) throw new Error('没有识别到高德分享链接（需要 https://surl.amap.com/... 或 static3.amap.com 行程报告链接）');
  let current = url;
  const chain = [];
  for (let i = 0; i < 6; i++) {
    let parsed;
    try { parsed = new URL(current); } catch { throw new Error('分享链接格式不合法'); }
    if (!isAmapHost(parsed.hostname)) throw new Error(`不是高德域名：${parsed.hostname}`);
    chain.push(`${parsed.hostname}${parsed.pathname}`);
    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), timeoutMs);
    let res;
    try {
      res = await fetchImpl(current, {
        method: 'GET',
        redirect: 'manual',
        signal: controller.signal,
        headers: {
          'User-Agent': 'Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 Mobile/15E148',
          Accept: 'text/html,application/xhtml+xml,*/*;q=0.8',
        },
      });
    } finally {
      clearTimeout(timer);
    }
    if (res.status >= 300 && res.status < 400) {
      const loc = res.headers.get('location');
      if (!loc) throw new Error('高德短链重定向缺少 Location');
      current = new URL(loc, current).toString();
      continue;
    }
    if (!res.ok) throw new Error(`打开高德分享页失败：HTTP ${res.status}`);
    const html = await res.text();
    return { inputUrl: url, finalUrl: current, chain, urlParameter: extractUrlParameter(current), htmlBytes: html.length };
  }
  throw new Error('高德分享链接重定向次数过多');
}

/** 解析高德分享链接类型：行程报告（urlParameter） / 足迹分享图（amapuri://footprint/locusDetail） / 未知。 */
export function detectShareKind(finalUrl) {
  const param = extractUrlParameter(finalUrl);
  if (param) return { kind: 'report', param };
  try {
    const parsed = new URL(finalUrl);
    const schema = parsed.searchParams.get('schema') || '';
    if (/amapuri:\/\/footprint\/locusDetail/i.test(schema) || /[?&]navi_id=/.test(finalUrl)) {
      return { kind: 'footprint-image', param: '', schema };
    }
  } catch {}
  return { kind: 'unknown', param: '' };
}

/** 清洗 info 接口返回：兼容 code=1 与 result=true；未知结构也原样返回，便于验证。 */
export function summarizeShareInfo(raw) {
  const code = raw && typeof raw === 'object' ? String(raw.code ?? '') : '';
  const ok = Boolean(raw && (raw.result === true || code === '1' || code === '200'));
  const data = raw && typeof raw === 'object' ? raw.data : null;
  let member = null;
  if (data && typeof data === 'object') {
    const members = Array.isArray(data.shareMembers) ? data.shareMembers : (Array.isArray(data.members) ? data.members : []);
    member = members[0] || data.member || data;
  }
  const findKey = (obj, keys, depth = 0) => {
    if (!obj || typeof obj !== 'object' || depth > 4) return undefined;
    for (const k of keys) if (obj[k] !== undefined && obj[k] !== null && obj[k] !== '') return obj[k];
    for (const v of Object.values(obj)) {
      if (v && typeof v === 'object') {
        const found = findKey(v, keys, depth + 1);
        if (found !== undefined) return found;
      }
    }
    return undefined;
  };
  const naviTypeRaw = findKey(member || data, ['naviType', 'navi_type']);
  return {
    ok,
    code: code || null,
    message: raw && typeof raw === 'object' ? (raw.message || raw.msg || '') : '',
    naviType: naviTypeRaw ?? null,
    naviTypeLabel: naviTypeRaw != null ? naviTypeLabel(naviTypeRaw) : '未知',
    startName: findKey(member || data, ['startName', 'start_name', 'startPoiName', 'startAddress']) ?? null,
    endName: findKey(member || data, ['endName', 'end_name', 'endPoiName', 'destName', 'destination']) ?? null,
    distance: findKey(member || data, ['distance', 'naviDistance', 'routeDistance', 'mileage']) ?? null,
    duration: findKey(member || data, ['duration', 'naviTime', 'travelTime', 'driveTime']) ?? null,
    memberKeys: member && typeof member === 'object' ? Object.keys(member).slice(0, 30) : [],
    dataKeys: data && typeof data === 'object' ? Object.keys(data).slice(0, 30) : [],
  };
}

/** 清洗路线还原响应：统计坐标点数量、首尾点与基本距离/时长；不把完整 polyline 全文发给浏览器。 */
export function summarizeRestoration(raw) {
  const code = raw && typeof raw === 'object' ? String(raw.code ?? '') : '';
  const ok = Boolean(raw && (raw.result === true || code === '1' || code === '200'));
  const data = raw && typeof raw === 'object' ? raw.data : null;
  const naviTypeRaw = data && typeof data === 'object' ? data.naviType : undefined;
  let restoration = data && typeof data === 'object' ? data.restorationInfo : null;
  if (typeof restoration === 'string') {
    try { restoration = JSON.parse(restoration); } catch { restoration = null; }
  }
  const points = [];
  let distanceMeters = null;
  let durationSeconds = null;
  const visit = (node, depth = 0) => {
    if (!node || typeof node !== 'object' || depth > 12) return;
    if (Array.isArray(node)) {
      // 高德 polyline 常见的 "lng,lat" 字符串
      if (node.length >= 2 && typeof node[0] === 'string' && /^-?\d+(\.\d+)?,-?\d+(\.\d+)?$/.test(node[0])) {
        for (const s of node) {
          if (typeof s === 'string') {
            const [lng, lat] = s.split(',').map(Number);
            if (Number.isFinite(lng) && Number.isFinite(lat)) points.push([lng, lat]);
          }
        }
        return;
      }
      for (const item of node) visit(item, depth + 1);
      return;
    }
    if (distanceMeters == null && typeof node.distance === 'number') distanceMeters = node.distance;
    if (durationSeconds == null && typeof node.duration === 'number') durationSeconds = node.duration;
    for (const [k, v] of Object.entries(node)) {
      if (k === 'polyline' && typeof v === 'string' && v.includes(';')) {
        const segs = v.split(';');
        for (const seg of segs) {
          const [lng, lat] = seg.split(',').map(Number);
          if (Number.isFinite(lng) && Number.isFinite(lat)) points.push([lng, lat]);
        }
      } else if (v && typeof v === 'object') {
        visit(v, depth + 1);
      }
    }
  };
  visit(restoration);
  return {
    ok,
    code: code || null,
    message: raw && typeof raw === 'object' ? (raw.message || raw.msg || '') : '',
    naviType: naviTypeRaw ?? null,
    naviTypeLabel: naviTypeRaw != null ? naviTypeLabel(naviTypeRaw) : '未知',
    pointCount: points.length,
    firstPoint: points[0] || null,
    lastPoint: points.length ? points[points.length - 1] : null,
    distanceMeters,
    durationSeconds,
    restorationKeys: restoration && typeof restoration === 'object' ? Object.keys(restoration).slice(0, 30) : [],
    parsed: restoration !== null,
  };
}

/** 从 Chrome 的 cookie 列表中筛选适用于目标主机的 cookie（仅服务端使用，不返回浏览器）。 */
export function cookiesForHost(cookies, host) {
  const h = String(host || '').toLowerCase();
  return (cookies || []).filter((c) => {
    const d = String(c.domain || '').toLowerCase().replace(/^\./, '');
    return d && (h === d || h.endsWith('.' + d));
  });
}

/** 探测 URL 白名单：只允许高德域名 GET。 */
export function normalizeProbeUrl(input) {
  const raw = String(input ?? '').trim();
  if (!raw) throw new Error('请输入要探测的高德接口路径或 URL');
  let u;
  if (raw.startsWith('/')) {
    u = new URL(raw, 'https://www.amap.com/');
  } else {
    try { u = new URL(raw); } catch { throw new Error('URL 不合法'); }
  }
  if (u.protocol !== 'https:') throw new Error('只允许 HTTPS 高德接口');
  if (!isAmapHost(u.hostname)) throw new Error(`只允许探测高德域名（*.amap.com / *.gaode.com），收到：${u.hostname}`);
  return u.toString();
}

/** 高德行程报告接口（公开分享页同款）。 */
export const SHARE_ENDPOINTS = Object.freeze({
  info: 'https://m5.amap.com/ws/share/lbs/info',
  restoration: 'https://m5.amap.com/ws/share/lbs/route/restoration',
});

export async function fetchShareReport({ finalUrl, fetchImpl = globalThis.fetch, timeoutMs = 15000 }) {
  const { kind, param } = detectShareKind(finalUrl);
  if (kind === 'footprint-image') {
    return {
      kind,
      ok: false,
      error: '这是高德“足迹分享图”二维码链接（amapuri://footprint/locusDetail?navi_id=…），只会在高德 APP 内打开足迹详情，不返回网页可读的轨迹 JSON。请在高德 APP 的该行程页改用「分享 → 复制链接 / 行程报告」，把生成的报告链接（static3.amap.com/...?urlParameter=… 或 surl.amap.com 短链）发来；当前分享图只能读到时间、里程、时长、起终点等元数据。',
    };
  }
  if (kind !== 'report' || !param) {
    return { kind, ok: false, error: '该链接不是高德“行程报告”分享链接（缺少 urlParameter）；可能为实时路线分享/普通地点分享，当前仅验证行程报告。' };
  }
  const decoded = decodeURIComponent(param);
  const post = async (url) => {
    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), timeoutMs);
    try {
      const body = new URLSearchParams({ param: decoded });
      if (url === SHARE_ENDPOINTS.info) body.set('from', '0');
      const res = await fetchImpl(url, {
        method: 'POST',
        signal: controller.signal,
        headers: {
          'Content-Type': 'application/x-www-form-urlencoded',
          'User-Agent': 'Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 Mobile/15E148',
          Referer: 'https://static3.amap.com/',
        },
        body: body.toString(),
      });
      const text = await res.text();
      let json = null;
      try { json = JSON.parse(text); } catch {}
      return { status: res.status, json, textPreview: text.slice(0, 800) };
    } finally {
      clearTimeout(timer);
    }
  };
  const infoRaw = await post(SHARE_ENDPOINTS.info);
  const restRaw = await post(SHARE_ENDPOINTS.restoration);
  return {
    kind,
    ok: true,
    info: infoRaw.json ? summarizeShareInfo(infoRaw.json) : null,
    restoration: restRaw.json ? summarizeRestoration(restRaw.json) : null,
    http: { info: infoRaw.status, restoration: restRaw.status },
    raw: {
      info: sanitizeForDisplay(infoRaw.json ?? infoRaw.textPreview),
      restoration: sanitizeForDisplay(restRaw.json ?? restRaw.textPreview),
    },
  };
}
