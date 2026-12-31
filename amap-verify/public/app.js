'use strict';

const $ = (sel) => document.querySelector(sel);
let appState = null;
let lastQr = '';
let pollTimer = null;

function el(tag, className, text) {
  const node = document.createElement(tag);
  if (className) node.className = className;
  if (text !== undefined && text !== null) node.textContent = String(text);
  return node;
}

async function api(path, options = {}) {
  const res = await fetch(path, {
    method: options.method || 'GET',
    headers: options.body ? { 'Content-Type': 'application/json' } : undefined,
    body: options.body ? JSON.stringify(options.body) : undefined,
    cache: 'no-store',
  });
  let data = null;
  try { data = await res.json(); } catch {}
  return { status: res.status, data };
}

const PHASE_LABEL = {
  starting: '正在生成二维码…',
  waiting_scan: '等待扫码',
  scanned: '已扫码 · 请在手机确认',
  logged_in: '已登录高德',
  error: '启动失败',
};

function fmtTime(iso) {
  if (!iso) return '—';
  try {
    const d = new Date(iso);
    return d.toLocaleString('zh-CN', { hour12: false });
  } catch { return iso; }
}

function renderState(state) {
  if (!state) return;
  appState = state;
  const phase = state.phase || 'starting';
  const pill = $('#phase-pill');
  pill.textContent = PHASE_LABEL[phase] || phase;
  pill.className = 'pill';
  if (phase === 'logged_in') pill.classList.add('ok');
  else if (phase === 'scanned') pill.classList.add('warn');
  else if (phase === 'error') pill.classList.add('err');
  else if (phase === 'waiting_scan') pill.classList.add('soft');

  const qrState = $('#qr-state');
  qrState.textContent = phase === 'logged_in' ? '已登录' : phase === 'scanned' ? '待手机确认' : phase === 'error' ? '异常' : state.qrDataUrl ? '二维码已生成' : '生成中';
  qrState.className = 'pill soft' + (phase === 'logged_in' ? ' ok' : phase === 'scanned' ? ' warn' : phase === 'error' ? ' err' : '');

  const qrImg = $('#qr-img');
  const placeholder = $('#qr-placeholder');
  if (phase === 'logged_in') {
    qrImg.hidden = true;
    placeholder.hidden = false;
    placeholder.innerHTML = '';
    placeholder.appendChild(el('div', 'done-mark', '✓'));
    placeholder.appendChild(el('p', '', '高德账号已登录，会话仅保存在本机内存中。'));
    const mark = placeholder.querySelector('.done-mark');
    if (mark) { mark.style.cssText = 'width:54px;height:54px;border-radius:50%;background:#e2f5ec;color:#228360;display:grid;place-items:center;font-size:28px;font-weight:800;'; }
  } else if (state.qrDataUrl) {
    if (state.qrDataUrl !== lastQr) {
      lastQr = state.qrDataUrl;
      qrImg.src = state.qrDataUrl;
    }
    qrImg.hidden = false;
    placeholder.hidden = true;
  } else {
    qrImg.hidden = true;
    placeholder.hidden = false;
    placeholder.innerHTML = '';
    const sp = el('div', 'spinner');
    placeholder.appendChild(sp);
    let text = '正在打开高德官网生成二维码…';
    if (phase === 'error') text = state.error || '高德登录浏览器启动失败';
    else if (phase === 'scanned') text = '已扫码，请在手机高德上确认登录…';
    placeholder.appendChild(el('p', '', text));
  }

  $('#qr-text').textContent = phase === 'logged_in'
    ? '登录成功，可以继续下方探测或导入分享行程。'
    : (state.statusText || (phase === 'scanned' ? '已扫描，请在手机高德上确认登录' : '请使用高德地图 APP 扫码登录'));

  const sessionState = $('#session-state');
  sessionState.textContent = phase === 'logged_in' ? '已登录' : phase === 'scanned' ? '待确认' : '未登录';
  sessionState.className = 'pill soft' + (phase === 'logged_in' ? ' ok' : phase === 'scanned' ? ' warn' : '');

  $('#kv-phase').textContent = PHASE_LABEL[phase] || phase;
  $('#kv-user').textContent = state.loggedIn && state.user
    ? [state.user.nick, state.user.mobile].filter(Boolean).join(' · ') || '已登录（账号信息未返回）'
    : '尚未登录';
  $('#kv-cookies').textContent = state.loggedIn
    ? `${state.cookieCount} 个（名称：${(state.cookieNames || []).join('、') || '—'}；不显示值）`
    : '—';
  $('#kv-check').textContent = fmtTime(state.lastCheckAt);
  $('#kv-login-at').textContent = fmtTime(state.loginAt);

  const errBox = $('#state-error');
  if (state.error) {
    errBox.hidden = false;
    errBox.textContent = state.error;
  } else {
    errBox.hidden = true;
    errBox.textContent = '';
  }

  const loggedIn = Boolean(state.loggedIn);
  document.querySelectorAll('[data-probe], [data-history], #probe-btn').forEach((b) => { b.disabled = !loggedIn; });
  $('#state-note').textContent = loggedIn
    ? '登录态已生效。先点「检查登录态」，再读取搜索/路线历史；高德足迹接口尚未确认，可用自定义 GET 探测。'
    : '登录后，本页会显示 Cookie 名称（不显示值）并解锁下方探测接口。';
}

async function refreshState({ silent = true } = {}) {
  try {
    const { status, data } = await api('/api/state');
    if (status === 200 && data?.ok) {
      renderState(data.state);
      return true;
    }
    if (!silent) showToast(data?.error?.message || `读取状态失败（HTTP ${status}）`);
  } catch {
    if (!silent) showToast('无法连接本机服务，请确认 node amap-verify/server.mjs 仍在运行');
  }
  return false;
}

function showToast(message) {
  const node = $('#state-note');
  if (!node) return;
  const old = node.textContent;
  node.textContent = message;
  node.style.color = '#ab3029';
  setTimeout(() => {
    if (node.textContent === message) node.textContent = old;
    node.style.color = '';
  }, 3200);
}

function renderResult(boxSel, titleSel, jsonSel, title, payload, summaryNode) {
  const box = $(boxSel);
  box.hidden = false;
  $(titleSel).textContent = title;
  $(jsonSel).textContent = JSON.stringify(payload, null, 2);
  const summary = summaryNode || null;
  if (summary) summary.remove();
}

function setSummary(containerSel, chips) {
  const box = $(containerSel);
  if (!box) return;
  box.textContent = '';
  for (const chip of chips) {
    if (!chip || !chip.text) continue;
    box.appendChild(el('span', `chip ${chip.tone || ''}`, chip.text));
  }
}

function fmtDistance(meters) {
  const n = Number(meters);
  if (!Number.isFinite(n) || n <= 0) return null;
  return n >= 1000 ? `${(n / 1000).toFixed(1)} km` : `${Math.round(n)} m`;
}

function fmtDuration(seconds) {
  const n = Number(seconds);
  if (!Number.isFinite(n) || n <= 0) return null;
  if (n < 60) return `${Math.round(n)} 秒`;
  if (n < 3600) return `${Math.round(n / 60)} 分钟`;
  return `${Math.floor(n / 3600)} 小时 ${Math.round((n % 3600) / 60)} 分钟`;
}

async function runProbe(kind) {
  if (!appState?.loggedIn) return;
  const resultBox = $('#probe-result');
  const title = kind === 'check' ? '登录态检查' : kind === 'search' ? '搜索历史（type=301）' : kind === 'route' ? '路线历史（type=302,303,304）' : '自定义 GET 探测';
  $('#probe-title').textContent = title;
  $('#probe-json').textContent = '请求中…';
  resultBox.hidden = false;
  try {
    let res;
    if (kind === 'check') res = await api('/api/amap/checklogin', { method: 'POST', body: {} });
    else if (kind === 'search' || kind === 'route') res = await api('/api/amap/history', { method: 'POST', body: { kind } });
    else res = await api('/api/probe', { method: 'POST', body: { url: $('#probe-url').value.trim() } });
    const data = res.data || { ok: false, error: { message: `HTTP ${res.status}` } };
    if (data.json === null && data.text === null && data.error) {
      $('#probe-json').textContent = JSON.stringify(data, null, 2);
    } else {
      $('#probe-json').textContent = JSON.stringify(data, null, 2);
    }
    if (data.ok === false && data.error) $('#probe-title').textContent = title + ' · 失败';
    else if (kind === 'check' && data.json) {
      const logged = !/暂无登录/.test(String(data.json.data || ''));
      $('#probe-title').textContent = title + (logged ? ' · 已登录' : ' · 未登录');
    }
  } catch (e) {
    $('#probe-json').textContent = String(e.message || e);
  }
}

async function runShare() {
  const url = $('#share-url').value.trim();
  if (!url) {
    showToast('请先粘贴高德行程分享链接');
    return;
  }
  const box = $('#share-result');
  box.hidden = false;
  $('#share-title').textContent = '正在验证并还原…';
  setSummary('#share-summary', []);
  $('#share-json').textContent = '请求中…';
  $('#share-btn').disabled = true;
  try {
    const { status, data } = await api('/api/share', { method: 'POST', body: { url } });
    const payload = data || { ok: false, error: { message: `HTTP ${status}` } };
    $('#share-json').textContent = JSON.stringify(payload, null, 2);
    const chips = [];
    if (payload.ok === false) {
      $('#share-title').textContent = '行程报告验证失败';
      chips.push({ text: payload.error?.message || payload.error || '无法读取该分享链接', tone: 'err' });
      if (payload.resolved) chips.push({ text: '链接已解析', tone: '' });
    } else {
      $('#share-title').textContent = '行程报告验证结果';
      const info = payload.info || {};
      const rest = payload.restoration || {};
      chips.push({ text: `导航类型：${info.naviTypeLabel || rest.naviTypeLabel || '未知'}${info.naviType != null ? `（${info.naviType}）` : ''}`, tone: (info.naviType === 2 || rest.naviType === 2) ? 'ok' : 'warn' });
      if (info.startName) chips.push({ text: `起点：${info.startName}`, tone: '' });
      if (info.endName) chips.push({ text: `终点：${info.endName}`, tone: '' });
      const dist = fmtDistance(rest.distanceMeters ?? info.distance);
      if (dist) chips.push({ text: `里程：${dist}`, tone: '' });
      const dur = fmtDuration(rest.durationSeconds ?? info.duration);
      if (dur) chips.push({ text: `时长：${dur}`, tone: '' });
      if (rest.pointCount != null) chips.push({ text: `轨迹点：${rest.pointCount}`, tone: rest.pointCount > 0 ? 'ok' : 'warn' });
      if (rest.firstPoint && rest.lastPoint) {
        chips.push({ text: `起止坐标：${rest.firstPoint[0].toFixed(5)},${rest.firstPoint[1].toFixed(5)} → ${rest.lastPoint[0].toFixed(5)},${rest.lastPoint[1].toFixed(5)}`, tone: '' });
      }
      if (!info.ok && info.code) chips.push({ text: `info code=${info.code}${info.message ? '：' + info.message : ''}`, tone: 'err' });
    }
    setSummary('#share-summary', chips);
  } catch (e) {
    $('#share-title').textContent = '行程报告验证失败';
    $('#share-json').textContent = String(e.message || e);
    setSummary('#share-summary', [{ text: String(e.message || e), tone: 'err' }]);
  } finally {
    $('#share-btn').disabled = false;
  }
}

function bind() {
  $('#refresh-btn').addEventListener('click', () => refreshState({ silent: false }));
  $('#regenerate-btn').addEventListener('click', async () => {
    $('#qr-state').textContent = '正在重新生成…';
    const btn = $('#regenerate-btn');
    btn.disabled = true;
    try {
      const { data } = await api('/api/refresh', { method: 'POST', body: {} });
      if (data?.state) renderState(data.state);
      if (data?.error) showToast(data.error.message || '重新生成失败');
    } catch { showToast('无法连接本机服务'); }
    finally { btn.disabled = false; }
  });
  $('#logout-btn').addEventListener('click', async () => {
    const btn = $('#logout-btn');
    btn.disabled = true;
    try {
      const { data } = await api('/api/logout', { method: 'POST', body: {} });
      if (data?.state) renderState(data.state);
    } catch { showToast('无法连接本机服务'); }
    finally { btn.disabled = false; }
  });
  document.querySelectorAll('[data-probe]').forEach((b) => b.addEventListener('click', () => runProbe(b.dataset.probe)));
  document.querySelectorAll('[data-history]').forEach((b) => b.addEventListener('click', () => runProbe(b.dataset.history)));
  $('#probe-btn').addEventListener('click', () => runProbe('custom'));
  $('#probe-url').addEventListener('keydown', (e) => { if (e.key === 'Enter') { e.preventDefault(); runProbe('custom'); } });
  $('#share-btn').addEventListener('click', runShare);
  $('#share-url').addEventListener('keydown', (e) => { if (e.key === 'Enter') { e.preventDefault(); runShare(); } });
  document.querySelectorAll('[data-copy]').forEach((btn) => {
    btn.addEventListener('click', async () => {
      const target = document.querySelector(btn.dataset.copy);
      if (!target) return;
      try {
        await navigator.clipboard.writeText(target.textContent || '');
        btn.textContent = '已复制';
      } catch {
        const range = document.createRange();
        range.selectNodeContents(target);
        const sel = window.getSelection();
        sel.removeAllRanges();
        sel.addRange(range);
        btn.textContent = '已选中';
      }
      setTimeout(() => { btn.textContent = '复制 JSON'; }, 1600);
    });
  });
}

bind();
refreshState();
pollTimer = setInterval(() => refreshState(), 1600);
window.addEventListener('beforeunload', () => { if (pollTimer) clearInterval(pollTimer); });
