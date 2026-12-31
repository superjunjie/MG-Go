/* MG Go 本机网页验证台 · 前端（无依赖、无外部资源；仅访问同源 /api/*） */
'use strict';

const $ = (selector, root = document) => root.querySelector(selector);
const $$ = (selector, root = document) => Array.from(root.querySelectorAll(selector));

const LOGIN_TEMPLATE_DEFAULT = [
  '{',
  '  "mobile": "{{phone}}",',
  '  "password": "{{password}}",',
  '  "deviceId": "{{deviceId}}",',
  '  "nonce": "{{nonce}}"',
  '}',
].join('\n');

const EXCHANGE_TEMPLATE_DEFAULT = [
  '{',
  '  "types": [1, 2],',
  '  "deviceId": "{{deviceId}}",',
  '  "token": "{{loginToken}}",',
  '  "brandCode": "2",',
  '  "nonce": "{{nonce}}"',
  '}',
].join('\n');

const ENERGY_FALLBACK = [
  { id: 'config', label: '配置', method: 'GET' },
  { id: 'accumulate', label: '累计数据', method: 'GET' },
  { id: 'summary', label: '月度总览', method: 'POST' },
  { id: 'trend', label: '能耗趋势', method: 'POST' },
  { id: 'driving', label: '驾驶行为', method: 'POST' },
  { id: 'charging', label: '充电行为', method: 'POST' },
];

const PHASE_LABELS = {
  idle: '未开始',
  logged_in: '已登录（待令牌交换）',
  exchanged: '已交换令牌（待查车辆）',
  vehicles: '已取得车辆',
  status: '已查询车况',
  energy: '已查询能耗',
};

const STEP_NAMES = { login: '登录', exchange: '令牌交换', vehicles: '车辆', status: '车况', energy: '能耗' };
const STATUS_LABEL = { pending: '未执行', ok: '成功', error: '失败' };
const TOKEN_LABELS = {
  loginToken: 'loginToken',
  swapToken: 'swapToken',
  saicUserId: 'saicUserId',
  zoneAccessToken: 'zoneAccessToken',
  zoneUserId: 'zoneUserId',
  userId: 'userId',
};

const ENERGY_VALUE_SPEC = {
  config: [
    ['energyType', 'energyType'],
    ['isAiSmartDriving', 'isAiSmartDriving'],
    ['dataSource', 'dataSource'],
  ],
  accumulate: [
    ['totalDistanceKm', '累计里程', 'km'],
    ['totalEnergyKwh', '累计耗电', 'kWh'],
    ['totalChargeKwh', '累计充电', 'kWh'],
    ['avgConsumptionKwhPer100Km', '平均电耗', 'kWh/100km'],
    ['updatedAt', '更新时间'],
  ],
  summary: [
    ['distanceKm', '行驶里程', 'km'],
    ['energyKwh', '总耗电', 'kWh'],
    ['avgConsumptionKwhPer100Km', '平均电耗', 'kWh/100km'],
    ['chargeKwh', '充电量', 'kWh'],
    ['chargeCount', '充电次数', '次'],
    ['avgSpeedKmh', '均速', 'km/h'],
    ['maxSpeedKmh', '最高速', 'km/h'],
    ['rapidAccelCount', '急加速', '次'],
    ['rapidDecelCount', '急减速', '次'],
    ['rapidTurnCount', '急转弯', '次'],
    ['activeDays', '活跃天数', '天'],
    ['aiDrivingKm', 'AI 里程', 'km'],
  ],
  trend: [
    ['dayCount', '天数', '天'],
    ['firstDay', '首日'],
    ['lastDay', '末日'],
    ['totalEnergyKwh', '合计耗电', 'kWh'],
  ],
  driving: [
    ['distanceKm', '里程', 'km'],
    ['avgSpeedKmh', '均速', 'km/h'],
    ['maxSpeedKmh', '最高速', 'km/h'],
    ['rapidAccelCount', '急加速', '次'],
    ['rapidDecelCount', '急减速', '次'],
    ['rapidTurnCount', '急转弯', '次'],
    ['overspeedCount', '超速', '次'],
    ['aiDrivingKm', 'AI 里程', 'km'],
    ['aiDrivingRatio', 'AI 占比'],
    ['energyKwh', '耗电', 'kWh'],
  ],
  charging: [
    ['chargeCount', '充电次数', '次'],
    ['chargedKwh', '充电量', 'kWh'],
    ['fastCount', '快充', '次'],
    ['slowCount', '慢充', '次'],
    ['chargeDays', '充电天数', '天'],
    ['avgPowerKw', '平均功率', 'kW'],
    ['maxPowerKw', '最大功率', 'kW'],
  ],
};

const STATUS_METRICS = [
  ['batteryPercent', '电量', '%'],
  ['rangeKm', '续航', 'km'],
  ['odometerKm', '总里程', 'km'],
  ['tireFrontLeft', '胎压 · 左前', 'bar'],
  ['tireFrontRight', '胎压 · 右前', 'bar'],
  ['tireRearLeft', '胎压 · 左后', 'bar'],
  ['tireRearRight', '胎压 · 右后', 'bar'],
  ['exteriorTempC', '车外温度', '℃'],
  ['interiorTempC', '车内温度', '℃'],
  ['isLocked', '门锁', ''],
  ['doorsClosed', '车门', ''],
  ['windowsClosed', '车窗', ''],
  ['trunkClosed', '后备箱', ''],
  ['isOnline', '在线', ''],
  ['isCharging', '充电', ''],
  ['acOn', '空调', ''],
  ['chargeStateRaw', '充电状态码', ''],
  ['powerModeRaw', '电源模式', ''],
  ['updatedAt', '更新时间', ''],
];

let appState = null;
let busy = false;
let energyEls = {};
const energyFull = new Set();

function el(tag, className, text) {
  const node = document.createElement(tag);
  if (className) node.className = className;
  if (text !== undefined && text !== null) node.textContent = String(text);
  return node;
}

function showToast(message, kind = 'ok') {
  const region = $('#toast');
  if (!region) return;
  const node = el('div', `toast ${kind}`, message);
  region.appendChild(node);
  window.setTimeout(() => {
    node.classList.add('out');
    window.setTimeout(() => node.remove(), 280);
  }, 4200);
}

async function apiRequest(path, { method = 'GET', body = undefined } = {}) {
  const options = { method, headers: { Accept: 'application/json' } };
  if (method !== 'GET') {
    options.headers['Content-Type'] = 'application/json';
    options.body = JSON.stringify(body ?? {});
  }
  const response = await fetch(path, options);
  let data = null;
  try {
    data = await response.json();
  } catch {
    data = null;
  }
  return { status: response.status, data };
}

function setBusy(value) {
  busy = value;
  renderControls();
}

function selectedVehicle() {
  return appState?.selectedVehicle || null;
}

function renderControls() {
  if (!appState) return;
  const state = appState;
  const remaining = state.loginAttemptsRemaining;
  const allow = $('#login-allow').checked;
  const loginBtn = $('#login-btn');
  loginBtn.disabled = busy || remaining <= 0 || !allow;
  loginBtn.textContent = remaining <= 0 ? '登录机会已用完（请重启服务）' : '登录（发送 1 次真实 loginV2）';
  $('#login-phone').disabled = busy || remaining <= 0;
  $('#login-password').disabled = busy || remaining <= 0;
  $('#login-variant').disabled = busy || remaining <= 0;
  $('#login-custom-json').disabled = busy || remaining <= 0;
  $('#login-allow').disabled = busy || remaining <= 0;
  const note = $('#login-attempts-note');
  if (remaining > 0) {
    note.textContent = `剩余登录机会：${remaining} / ${state.loginAttemptsMax}。每次启动服务最多 1 次 loginV2 请求；用掉后需重启服务。`;
    note.className = 'hint';
  } else {
    note.textContent = '本次启动的登录机会已用完（0 / 1）。如需重试，请 Ctrl+C 停止服务后重新启动。';
    note.className = 'hint danger';
  }

  const loggedIn = Boolean(state.session.loggedIn);
  const exchanged = Boolean(state.session.exchanged);
  const hasVehicle = Boolean(state.selectedVehicleId);

  $('#exchange-btn').disabled = busy || !loggedIn;
  $('#exchange-variant').disabled = busy || !loggedIn;
  $('#exchange-custom-json').disabled = busy || !loggedIn;
  $('#exchange-note').textContent = !loggedIn
    ? '需先完成登录步骤'
    : exchanged
      ? '已有 zoneAccessToken；可重新交换（不消耗登录次数）'
      : '已登录，可执行令牌交换';

  $('#vehicles-btn').disabled = busy || !exchanged;
  $('#vehicles-note').textContent = exchanged ? '旧版为空/失败时自动回退 Zone' : '需先完成令牌交换';

  const imageReady = exchanged && hasVehicle;
  $('#vehicle-image-btn').disabled = busy || !imageReady;
  $('#vehicle-image-note').textContent = !exchanged
    ? '需先完成令牌交换'
    : !hasVehicle
      ? '需先查询车辆列表并选择车辆'
      : '只读：读取官方车图资源包链接';

  $('#status-btn').disabled = busy || !exchanged || !hasVehicle;
  const sv = state.selectedVehicle;
  $('#status-vehicle-label').textContent = sv
    ? `当前车辆 ${sv.vinMasked}${sv.modelName ? ` · ${sv.modelName}` : ''}`
    : '尚未选择车辆';

  const energyReady = exchanged && hasVehicle;
  $('#energy-all-btn').disabled = busy || !energyReady;
  $('#energy-note').textContent = !exchanged
    ? '需先完成令牌交换'
    : !hasVehicle
      ? '需先查询车辆列表并选择车辆'
      : 'pt 留空自动推导；charging 永不传 isAiSmartDriving';
  Object.values(energyEls).forEach((ui) => {
    ui.btn.disabled = busy || !energyReady;
  });
}

function syncVariantVisibility() {
  const loginVariant = $('#login-variant').value || 'default';
  const loginVariants = appState?.config?.loginVariants || [];
  const loginMeta = loginVariants.find((v) => v.id === loginVariant);
  $('#login-custom-wrap').classList.toggle('hidden', loginVariant !== 'custom');
  $('#login-variant-hint').textContent = loginMeta?.description || '';
  const exchangeVariant = $('#exchange-variant').value || 'default';
  $('#exchange-custom-wrap').classList.toggle('hidden', exchangeVariant !== 'custom');
}

function configChips(config) {
  if (!config) return [];
  return [
    ['Zone 预设', `${config.zonePreset}（${config.zonePresetKey}）`],
    ['x-token', config.tokenStyle],
    ['nonce 后缀', `${config.nonceLength} 位`],
    ['appKey', config.appKeyMasked],
    ['deviceId', config.deviceIdMasked],
    ['超时', `${Math.round(config.timeoutMs / 1000)}s`],
    ['登录字段', config.loginFieldDefault || 'mobile'],
    ['登录机会', `${config.loginAttemptsPerStart ?? 1} 次 / 启动`],
  ];
}

function renderConfig(config) {
  if (!config) return;
  const chips = $('#config-chips');
  chips.textContent = '';
  for (const [label, value] of configChips(config)) {
    const chip = el('span', 'config-chip');
    chip.append(document.createTextNode(`${label} `), el('b', '', value));
    chips.appendChild(chip);
  }

  // 登录变体下拉
  const loginSelect = $('#login-variant');
  const previousLogin = loginSelect.value;
  const loginVariants = config.loginVariants || [];
  if (loginSelect.options.length !== loginVariants.length) {
    loginSelect.textContent = '';
    for (const variant of loginVariants) {
      const option = el('option', '', variant.label || variant.id);
      option.value = variant.id;
      loginSelect.appendChild(option);
    }
    if (loginVariants.some((v) => v.id === previousLogin)) loginSelect.value = previousLogin;
    else loginSelect.value = config.defaultLoginVariant || 'default';
  }

  const exchangeSelect = $('#exchange-variant');
  const previousExchange = exchangeSelect.value;
  const exchangeVariants = config.exchangeVariants || [];
  if (exchangeSelect.options.length !== exchangeVariants.length) {
    exchangeSelect.textContent = '';
    for (const variant of exchangeVariants) {
      const option = el('option', '', variant.label || variant.id);
      option.value = variant.id;
      exchangeSelect.appendChild(option);
    }
    if (exchangeVariants.some((v) => v.id === previousExchange)) exchangeSelect.value = previousExchange;
    else exchangeSelect.value = config.defaultExchangeVariant || 'default';
  }

  // 能耗条目
  const kinds = Array.isArray(config.energyKinds) && config.energyKinds.length
    ? config.energyKinds
    : ENERGY_FALLBACK;
  buildEnergyGrid(kinds);

  const monthInput = $('#energy-month');
  if (!monthInput.value && config.currentMonth) monthInput.value = config.currentMonth;
  syncVariantVisibility();
}

function buildEnergyGrid(kinds) {
  const grid = $('#energy-grid');
  if (!grid) return;
  const same =
    grid.childElementCount === kinds.length &&
    kinds.every((k) => energyEls[k.id]);
  if (same) return;
  grid.textContent = '';
  energyEls = {};
  energyFull.clear();
  for (const meta of kinds) {
    const label = meta.label || meta.id;
    const method = (meta.method || 'POST').toUpperCase();
    const item = el('div', 'energy-item');
    item.dataset.kind = meta.id;
    const head = el('div', 'energy-head');
    const title = el('span', 'energy-title');
    title.append(document.createTextNode(`${label} `), el('span', 'mono', meta.id));
    head.append(title, el('span', `energy-method ${method.toLowerCase()}`, method));
    const btn = el('button', 'btn btn-ghost btn-small', '执行');
    btn.type = 'button';
    btn.disabled = true;
    btn.addEventListener('click', () => runEnergy(meta.id));
    head.appendChild(btn);
    const status = el('div', 'energy-status', '未执行');
    const extracted = el('div', 'energy-extracted');
    const metaLine = el('div', 'energy-meta', '');
    const body = el('div', 'result-area');
    item.append(head, status, extracted, metaLine, body);
    grid.appendChild(item);
    energyEls[meta.id] = { item, btn, status, extracted, metaLine, body };
  }
}

function buildTokenChips(tokens, keys = Object.keys(TOKEN_LABELS)) {
  const wrap = el('div', 'token-list');
  for (const key of keys) {
    if (!tokens || !(key in tokens)) continue;
    const info = tokens[key] || { present: false, length: 0, prefix: '' };
    const chip = el('div', `token-chip${info.present ? ' present' : ''}`);
    const name = el('span', 'token-name');
    name.append(el('span', 'dot'), document.createTextNode(TOKEN_LABELS[key] || key));
    const value = el(
      'span',
      'token-value',
      info.present ? `已取得 · ${info.length} 位 · ${info.prefix}` : '未取得',
    );
    chip.append(name, value);
    wrap.appendChild(chip);
  }
  return wrap;
}

function renderPhase(state) {
  const label = PHASE_LABELS[state.phase] || state.phase || '未开始';
  $('#phase-label').textContent = `阶段：${label}`;
  const attempts = $('#attempts-badge');
  attempts.textContent = `登录机会 ${state.loginAttemptsRemaining} / ${state.loginAttemptsMax}`;
  attempts.classList.toggle('empty', state.loginAttemptsRemaining <= 0);
}

function aggregateEnergyStatus(energySteps) {
  const states = Object.values(energySteps || {}).map((s) => s.status);
  if (states.length === 0 || states.every((s) => s === 'pending')) return 'pending';
  if (states.every((s) => s === 'ok')) return 'ok';
  if (states.some((s) => s === 'error')) return 'error';
  if (states.some((s) => s === 'ok')) return 'ok';
  return 'pending';
}

function renderSteps(state) {
  const statuses = {
    login: state.steps.login?.status || 'pending',
    exchange: state.steps.exchange?.status || 'pending',
    vehicles: state.steps.vehicles?.status || 'pending',
    status: state.steps.status?.status || 'pending',
    energy: aggregateEnergyStatus(state.steps.energy),
  };
  const active = {
    login: statuses.login === 'pending' && state.loginAttemptsRemaining > 0,
    exchange: statuses.exchange === 'pending' && state.steps.login?.status === 'ok',
    vehicles: statuses.vehicles === 'pending' && state.steps.exchange?.status === 'ok',
    status: statuses.status === 'pending' && Boolean(state.selectedVehicleId),
    energy: statuses.energy === 'pending' && Boolean(state.selectedVehicleId),
  };
  for (const key of Object.keys(STEP_NAMES)) {
    const node = $(`#steps [data-step="${key}"]`);
    if (!node) continue;
    node.classList.remove('done', 'error', 'active');
    let status = statuses[key];
    let text = STATUS_LABEL[status] || status;
    if (key === 'energy') {
      const states = Object.values(state.steps.energy || {}).map((s) => s.status);
      const okCount = states.filter((s) => s === 'ok').length;
      const errCount = states.filter((s) => s === 'error').length;
      if (states.some((s) => s !== 'pending')) {
        status = errCount > 0 ? 'error' : okCount === states.length ? 'ok' : 'pending';
        text = errCount > 0 ? `成功 ${okCount} / 失败 ${errCount}` : `成功 ${okCount} / 6`;
      } else if (key === 'login' && state.loginAttemptsRemaining <= 0) {
        text = '机会已用完';
      }
    }
    if (status === 'ok') node.classList.add('done');
    else if (status === 'error') node.classList.add('error');
    else if (active[key]) node.classList.add('active');
    const stateEl = $('.step-state', node);
    if (stateEl) stateEl.textContent = text;
  }
  // 卡片徽标
  const setBadge = (id, status, text) => {
    const badge = $(id);
    if (!badge) return;
    badge.className = `badge ${status === 'ok' ? 'badge-ok' : status === 'error' ? 'badge-error' : 'badge-pending'}`;
    badge.textContent = text || STATUS_LABEL[status] || '未执行';
  };
  setBadge('#login-badge', state.steps.login?.status || 'pending');
  setBadge('#exchange-badge', state.steps.exchange?.status || 'pending');
  setBadge('#vehicles-badge', state.steps.vehicles?.status || 'pending');
  setBadge('#status-badge', state.steps.status?.status || 'pending');
  const energyAgg = aggregateEnergyStatus(state.steps.energy);
  setBadge(
    '#energy-badge',
    energyAgg,
    energyAgg === 'pending' ? '未执行' : energyAgg === 'ok' ? '全部成功' : '部分失败',
  );
}

function renderTokens(session) {
  const container = $('#exchange-tokens');
  if (!container) return;
  container.textContent = '';
  const tokens = session
    ? {
        loginToken: session.loginToken,
        swapToken: session.swapToken,
        saicUserId: session.saicUserId,
        zoneAccessToken: session.zoneAccessToken,
        zoneUserId: session.zoneUserId,
      }
    : null;
  container.appendChild(buildTokenChips(tokens, ['loginToken', 'swapToken', 'saicUserId', 'zoneAccessToken', 'zoneUserId']));
}

async function selectVehicle(vehicleId) {
  if (busy || !appState) return;
  if (appState.selectedVehicleId === vehicleId) return;
  setBusy(true);
  try {
    const { status, data } = await apiRequest('/api/select-vehicle', {
      method: 'POST',
      body: { vehicleId },
    });
    if (data?.state) {
      clearVehicleDerivedViews();
      applyState(data.state);
    }
    if (!data?.ok) showToast(data?.error?.message || `切换车辆失败（HTTP ${status}）`, 'error');
    else showToast(`已选择车辆 ${data.state?.selectedVehicle?.vinMasked || vehicleId}；车况/能耗需重新查询`, 'ok');
  } catch {
    showToast('无法连接本机服务，请确认服务仍在运行', 'error');
  } finally {
    setBusy(false);
  }
}

function renderVehicles(state) {
  const container = $('#vehicles-list');
  if (!container) return;
  container.textContent = '';
  if (!state.vehicles || state.vehicles.length === 0) {
    const hint = el(
      'div',
      'empty-hint',
      state.steps.vehicles?.status === 'error'
        ? '未取得车辆。展开下方结果查看旧版/Zone 的脱敏响应与诊断。'
        : '尚未查询车辆。完成登录与令牌交换后点击「查询车辆列表」。',
    );
    container.appendChild(hint);
    return;
  }
  for (const vehicle of state.vehicles) {
    const label = el('label', `vehicle-item${vehicle.id === state.selectedVehicleId ? ' selected' : ''}`);
    const radio = document.createElement('input');
    radio.type = 'radio';
    radio.name = 'vehicle-choice';
    radio.value = vehicle.id;
    radio.checked = vehicle.id === state.selectedVehicleId;
    radio.addEventListener('change', () => {
      if (radio.checked) selectVehicle(vehicle.id);
    });
    const main = el('div', 'vehicle-main');
    main.appendChild(el('div', 'vehicle-vin', vehicle.vinMasked || '—'));
    const modelText = [vehicle.modelName, vehicle.seriesName].filter(Boolean).join(' · ');
    if (modelText) main.appendChild(el('div', 'vehicle-model', modelText));
    const meta = el('div', 'vehicle-meta');
    meta.append(el('span', 'tag', vehicle.relationLabel || '已绑定'));
    if (vehicle.plateMasked) meta.appendChild(el('span', 'tag', `车牌 ${vehicle.plateMasked}`));
    meta.appendChild(
      el('span', `tag ${vehicle.source === 'zone' ? 'tag-teal' : 'tag-orange'}`, vehicle.source === 'zone' ? 'Zone' : '旧版 legacy'),
    );
    main.appendChild(meta);
    label.append(radio, main);
    container.appendChild(label);
  }
}

function renderDiagnosis(state) {
  $('#diagnosis-text').textContent = state.diagnosisText || '（暂无诊断摘要）';
}

function safeJson(value) {
  try {
    return JSON.stringify(value, null, 2);
  } catch {
    return String(value);
  }
}

function detailsBlock(title, content) {
  const details = document.createElement('details');
  const summary = document.createElement('summary');
  summary.textContent = title;
  const pre = document.createElement('pre');
  pre.textContent = content;
  details.append(summary, pre);
  return details;
}

function appendDetails(box, request, response) {
  const stack = el('div', 'details-stack');
  if (request) {
    stack.appendChild(detailsBlock('请求摘要（已脱敏）', safeJson(request)));
  }
  if (response !== null && response !== undefined) {
    const text = typeof response === 'object' && typeof response.text === 'string' ? response.text : safeJson(response);
    stack.appendChild(detailsBlock('脱敏原始响应', text || '（空响应）'));
  }
  if (stack.childElementCount > 0) box.appendChild(stack);
}

function makeResultBox(step, { compact = false } = {}) {
  const ok = step.status === 'ok';
  const box = el('div', `result-box ${ok ? 'ok' : 'error'}`);
  const title = el('div', 'result-title');
  title.appendChild(el('span', '', ok ? '成功' : '失败'));
  if (step.httpStatus !== undefined && step.httpStatus !== null) {
    title.appendChild(el('span', 'tag', `HTTP ${step.httpStatus}`));
  }
  if (step.code) title.appendChild(el('span', 'tag', `code ${step.code}`));
  if (step.errorKind) title.appendChild(el('span', 'tag', step.errorKind));
  if (step.elapsedMs) title.appendChild(el('span', 'tag', `${step.elapsedMs} ms`));
  box.appendChild(title);
  box.appendChild(el('div', 'result-text', step.diagnosis || step.message || (ok ? '成功' : '失败')));
  if (!compact) appendDetails(box, step.request, step.response);
  return box;
}

function renderStepBox(container, step, { tokens = null, compact = false } = {}) {
  if (!container || !step) return;
  container.textContent = '';
  const box = makeResultBox(step, { compact });
  if (tokens) {
    const list = buildTokenChips(tokens, Object.keys(tokens));
    if (list.childElementCount > 0) box.appendChild(list);
  }
  container.appendChild(box);
}

function renderVehiclesStep(container, step) {
  if (!container || !step) return;
  container.textContent = '';
  container.appendChild(makeResultBox(step, { compact: true }));
  const attempts = [
    ['旧版 findBoundVehicleList', step.legacy],
    ['Zone currentVehicle', step.zone],
  ];
  for (const [title, attempt] of attempts) {
    if (!attempt) continue;
    const ok = Boolean(attempt.ok);
    const box = el('div', `result-box ${ok ? 'ok' : 'error'}`);
    const head = el('div', 'result-title');
    head.appendChild(el('span', '', title));
    head.appendChild(el('span', 'tag', ok ? '成功' : '失败'));
    if (attempt.httpStatus !== undefined && attempt.httpStatus !== null) {
      head.appendChild(el('span', 'tag', `HTTP ${attempt.httpStatus}`));
    }
    if (attempt.code) head.appendChild(el('span', 'tag', `code ${attempt.code}`));
    if (attempt.errorKind) head.appendChild(el('span', 'tag', attempt.errorKind));
    if (attempt.vehicleCount !== undefined) head.appendChild(el('span', 'tag', `车辆 ${attempt.vehicleCount}`));
    box.appendChild(head);
    if (attempt.message) box.appendChild(el('div', 'result-text', attempt.message));
    if (attempt.request || attempt.response) appendDetails(box, attempt.request, attempt.response);
    container.appendChild(box);
  }
}

function renderVehicleImageStep(container, step, { compact = false } = {}) {
  if (!container || !step) return;
  container.textContent = '';
  if (step.status === 'pending') return;
  const box = makeResultBox(step, { compact });
  if (step.status === 'ok' && step.url) {
    const row = el('div', 'image-link-row');
    const input = document.createElement('input');
    input.type = 'text';
    input.readOnly = true;
    input.className = 'image-url-input';
    input.value = step.url;
    input.setAttribute('aria-label', '车图资源包链接');
    const open = el('a', 'btn btn-primary', '打开链接');
    open.href = step.url;
    open.target = '_blank';
    open.rel = 'noopener noreferrer';
    const copy = el('button', 'btn btn-secondary', '复制链接');
    copy.type = 'button';
    copy.addEventListener('click', async () => {
      try {
        await navigator.clipboard.writeText(step.url);
        showToast('已复制车图资源链接', 'ok');
      } catch {
        input.select();
        try {
          document.execCommand('copy');
          showToast('已复制车图资源链接', 'ok');
        } catch {
          showToast('复制失败，请手动选择链接复制', 'warn');
        }
      }
    });
    row.append(input, open, copy);
    box.appendChild(row);
    if (step.host) {
      box.appendChild(el('div', 'hint', `资源主机：${step.host}（请在浏览器下载 zip 后解压查看）`));
    }
  }
  container.appendChild(box);
}

function describeStepStatus(step) {
  if (!step || step.status === 'pending') return '未执行';
  const bits = [step.status === 'ok' ? '成功' : '失败'];
  if (step.httpStatus !== undefined && step.httpStatus !== null) bits.push(`HTTP ${step.httpStatus}`);
  if (step.code) bits.push(`code ${step.code}`);
  return bits.join(' · ');
}

// ---------- 车况 ----------

function formatMetricValue(key, value) {
  if (value === undefined || value === null || value === '') return null;
  switch (key) {
    case 'tireFrontLeft':
    case 'tireFrontRight':
    case 'tireRearLeft':
    case 'tireRearRight':
      return typeof value === 'number' ? value : String(value);
    case 'isLocked':
      return value ? '已锁' : '未锁';
    case 'doorsClosed':
      return value ? '已关' : '未关';
    case 'windowsClosed':
      return value ? '已关' : '未关';
    case 'trunkClosed':
      return value ? '已关' : '未关';
    case 'isOnline':
      return value ? '在线' : '离线';
    case 'isCharging':
      return value ? '充电中' : '未充电';
    case 'acOn':
      return value ? '开启' : '关闭';
    case 'updatedAt': {
      const d = new Date(value);
      if (!Number.isNaN(d.getTime())) {
        const p = (n) => String(n).padStart(2, '0');
        return `${d.getFullYear()}-${p(d.getMonth() + 1)}-${p(d.getDate())} ${p(d.getHours())}:${p(d.getMinutes())}:${p(d.getSeconds())}`;
      }
      return String(value);
    }
    default:
      return typeof value === 'number' ? String(value) : String(value);
  }
}

function renderStatusMetrics(step) {
  const grid = $('#status-metrics');
  if (!grid) return;
  grid.textContent = '';
  if (!step || step.status !== 'ok' || !step.extracted) return;
  const values = step.extracted;
  const tires = values.tires || {};
  const flat = {
    ...values,
    tireFrontLeft: tires.frontLeftBar,
    tireFrontRight: tires.frontRightBar,
    tireRearLeft: tires.rearLeftBar,
    tireRearRight: tires.rearRightBar,
  };
  for (const [key, label, unit] of STATUS_METRICS) {
    const formatted = formatMetricValue(key, flat[key]);
    const card = el('div', `metric${formatted === null ? ' missing' : ''}`);
    card.appendChild(el('div', 'metric-label', label));
    const valueEl = el('div', 'metric-value');
    if (formatted === null) {
      valueEl.textContent = '未识别';
    } else {
      valueEl.textContent = formatted;
      if (unit) valueEl.appendChild(el('span', 'unit', unit));
    }
    card.appendChild(valueEl);
    grid.appendChild(card);
  }
}

function renderStatusStep(step) {
  renderStatusMetrics(step);
  const container = $('#status-result');
  if (!container) return;
  container.textContent = '';
  if (!step) return;
  container.appendChild(makeResultBox(step));
  if (step.dataKeys && step.dataKeys.length) {
    const info = el('div', 'hint', `data 顶层字段：${step.dataKeys.join('、')}`);
    container.appendChild(info);
  }
}

function clearVehicleDerivedViews() {
  const imageResult = $('#vehicle-image-result');
  if (imageResult) imageResult.textContent = '';
  $('#status-metrics').textContent = '';
  $('#status-result').textContent = '';
  energyFull.clear();
  for (const [kind, ui] of Object.entries(energyEls)) {
    ui.item.classList.remove('ok', 'error');
    ui.status.textContent = '未执行';
    ui.status.className = 'energy-status';
    ui.extracted.textContent = '';
    ui.metaLine.textContent = '';
    ui.body.textContent = '';
    ui.btn.textContent = '执行';
  }
}

// ---------- 能耗 ----------

function buildValueChips(values, spec) {
  const wrap = el('div', 'energy-extracted');
  if (!values) return wrap;
  for (const [key, label, unit] of spec) {
    const raw = values[key];
    if (raw === undefined || raw === null || raw === '') continue;
    let text;
    if (typeof raw === 'boolean') text = raw ? 'true' : 'false';
    else if (key === 'updatedAt' || key === 'firstDay' || key === 'lastDay') text = String(raw);
    else text = String(raw);
    const chip = el('span', 'value-chip');
    chip.append(document.createTextNode(`${label} `), el('b', '', text));
    if (unit) chip.appendChild(document.createTextNode(` ${unit}`));
    wrap.appendChild(chip);
  }
  return wrap;
}

function renderEnergyFull(kind, step) {
  const ui = energyEls[kind];
  if (!ui || !step) return;
  const ok = step.status === 'ok';
  ui.item.classList.toggle('ok', ok);
  ui.item.classList.toggle('error', !ok);
  const metaBits = [ok ? '成功' : '失败'];
  if (step.httpStatus !== undefined && step.httpStatus !== null) metaBits.push(`HTTP ${step.httpStatus}`);
  if (step.code) metaBits.push(`code ${step.code}`);
  if (step.errorKind) metaBits.push(step.errorKind);
  ui.status.textContent = metaBits.join(' · ');
  ui.status.className = `energy-status ${ok ? 'ok' : 'error'}`;

  ui.extracted.textContent = '';
  if (ok) {
    if (step.hasData === false) {
      ui.extracted.appendChild(el('span', 'value-chip', 'data 为空（正常空态）'));
    } else {
      const chips = buildValueChips(step.extracted, ENERGY_VALUE_SPEC[kind] || []);
      while (chips.firstChild) ui.extracted.appendChild(chips.firstChild);
      if (ui.extracted.childElementCount === 0) {
        ui.extracted.appendChild(el('span', 'value-chip', '未识别到常见主字段（请展开原始 JSON）'));
      }
    }
  }
  const meta = step.meta || {};
  const metaParts = [];
  if (meta.month) metaParts.push(`month=${meta.month}`);
  if (meta.mm) metaParts.push(`mm=${meta.mm}`);
  if (meta.pt) metaParts.push(`pt=${meta.pt}`);
  ui.metaLine.textContent = metaParts.join(' · ');

  ui.body.textContent = '';
  const box = makeResultBox(step);
  if (step.dataKeys && step.dataKeys.length) {
    box.appendChild(el('div', 'hint', `data 顶层字段：${step.dataKeys.join('、')}`));
  }
  ui.body.appendChild(box);
  ui.btn.textContent = ok ? '重新执行' : '重试';
}

function applyEnergyFromState(state) {
  for (const [kind, ui] of Object.entries(energyEls)) {
    const step = state.steps.energy?.[kind];
    if (!step || step.status === 'pending') continue;
    if (energyFull.has(kind)) continue;
    renderEnergyFull(kind, step);
    energyFull.add(kind);
  }
}

// ---------- 整体状态应用 ----------

function renderPriorStepSummaries(state) {
  const loginContainer = $('#login-result');
  if (loginContainer.childElementCount === 0 && state.steps.login?.status !== 'pending') {
    const step = state.steps.login;
    renderStepBox(loginContainer, step, { tokens: step.tokens || null, compact: true });
  }
  const exchangeContainer = $('#exchange-result');
  if (exchangeContainer.childElementCount === 0 && state.steps.exchange?.status !== 'pending') {
    renderStepBox(exchangeContainer, state.steps.exchange, { compact: true });
  }
  const vehiclesContainer = $('#vehicles-result');
  if (vehiclesContainer.childElementCount === 0 && state.steps.vehicles?.status !== 'pending') {
    renderVehiclesStep(vehiclesContainer, state.steps.vehicles);
  }
  const statusContainer = $('#status-result');
  if (statusContainer.childElementCount === 0 && state.steps.status?.status !== 'pending') {
    renderStatusStep(state.steps.status);
  }
  const imageContainer = $('#vehicle-image-result');
  if (imageContainer && imageContainer.childElementCount === 0 && state.steps.vehicleImage?.status !== 'pending') {
    renderVehicleImageStep(imageContainer, state.steps.vehicleImage, { compact: true });
  }
  applyEnergyFromState(state);
}

function applyState(state) {
  if (!state) return;
  appState = state;
  renderConfig(state.config);
  renderPhase(state);
  renderSteps(state);
  renderTokens(state.session);
  renderVehicles(state);
  renderDiagnosis(state);
  renderPriorStepSummaries(state);
  renderControls();
  syncVariantVisibility();
}

async function refreshState({ initial = false, silent = false } = {}) {
  try {
    const { status, data } = await apiRequest('/api/state');
    if (status === 200 && data?.ok && data.state) {
      applyState(data.state);
      if (!silent && !initial) showToast('已刷新状态', 'ok');
      return true;
    }
    if (!silent) showToast(data?.error?.message || `读取状态失败（HTTP ${status}）`, 'error');
  } catch {
    if (!silent) {
      showToast('无法连接本机服务：请确认已运行 node web-verify/server.mjs', 'error');
      $('#diagnosis-text').textContent = '无法连接本机服务。请确认终端中的 node web-verify/server.mjs 仍在运行，然后点击「刷新状态」。';
    }
  }
  return false;
}

// ---------- 用户动作 ----------

async function handleLogin() {
  if (busy || !appState) return;
  const phone = $('#login-phone').value.trim();
  const password = $('#login-password').value;
  if (!appState.loginAttemptsRemaining) {
    showToast('本次启动的登录机会已用完；请重启服务后再试。', 'warn');
    return;
  }
  if (!$('#login-allow').checked) {
    showToast('请先勾选「允许本次真实登录」；默认关闭。', 'warn');
    return;
  }
  if (!phone || !password) {
    showToast('请输入手机号和密码', 'warn');
    return;
  }
  const variant = $('#login-variant').value || 'default';
  const body = { phone, password, variant, allowLiveLogin: true };
  if (variant === 'custom') body.customJson = $('#login-custom-json').value;
  setBusy(true);
  try {
    const { status, data } = await apiRequest('/api/login', { method: 'POST', body });
    if (data?.step) {
      if (data.state) applyState(data.state);
      renderStepBox($('#login-result'), data.step, {
        tokens: data.step.tokens || null,
        compact: false,
      });
      $('#login-password').value = '';
      $('#login-allow').checked = false;
      renderControls();
      showToast(
        data.ok ? '登录成功，请继续「令牌交换」' : '登录未成功；已消耗本次唯一登录机会，请查看诊断与脱敏响应',
        data.ok ? 'ok' : 'error',
      );
    } else {
      if (data?.state) applyState(data.state);
      showToast(data?.error?.message || `登录请求未被发送（HTTP ${status}）`, 'error');
    }
  } catch {
    showToast('无法连接本机服务，请确认服务仍在运行', 'error');
  } finally {
    setBusy(false);
  }
}

async function handleExchange() {
  if (busy || !appState) return;
  if (!appState.session.loggedIn) {
    showToast('请先完成登录步骤', 'warn');
    return;
  }
  const variant = $('#exchange-variant').value || 'default';
  const body = { variant };
  if (variant === 'custom') body.customJson = $('#exchange-custom-json').value;
  setBusy(true);
  try {
    const { status, data } = await apiRequest('/api/exchange', { method: 'POST', body });
    if (data?.state) applyState(data.state);
    if (data?.step) {
      renderStepBox($('#exchange-result'), data.step, { compact: false });
      showToast(
        data.ok ? '令牌交换成功，可继续查询车辆' : '令牌交换未成功；请查看诊断与脱敏响应',
        data.ok ? 'ok' : 'error',
      );
    } else {
      showToast(data?.error?.message || `请求未发送（HTTP ${status}）`, 'error');
    }
  } catch {
    showToast('无法连接本机服务，请确认服务仍在运行', 'error');
  } finally {
    setBusy(false);
  }
}

async function handleVehicles() {
  if (busy || !appState) return;
  if (!appState.session.exchanged) {
    showToast('请先完成令牌交换', 'warn');
    return;
  }
  setBusy(true);
  try {
    const { status, data } = await apiRequest('/api/vehicles', { method: 'POST', body: {} });
    if (data?.state) applyState(data.state);
    if (data?.step) {
      renderVehiclesStep($('#vehicles-result'), data.step);
      showToast(
        data.ok ? `取得 ${data.step.count} 辆车辆；请选择 VIN` : '未取得车辆；请查看旧版/Zone 的脱敏响应与诊断',
        data.ok ? 'ok' : 'error',
      );
    } else {
      showToast(data?.error?.message || `请求未发送（HTTP ${status}）`, 'error');
    }
  } catch {
    showToast('无法连接本机服务，请确认服务仍在运行', 'error');
  } finally {
    setBusy(false);
  }
}

async function handleVehicleImage() {
  if (busy || !appState) return;
  if (!appState.session.exchanged) {
    showToast('请先完成令牌交换', 'warn');
    return;
  }
  if (!appState.selectedVehicleId) {
    showToast('请先查询车辆列表并选择车辆', 'warn');
    return;
  }
  setBusy(true);
  try {
    const { status, data } = await apiRequest('/api/vehicle-image', { method: 'POST', body: {} });
    if (data?.state) applyState(data.state);
    if (data?.step) {
      renderVehicleImageStep($('#vehicle-image-result'), data.step);
      showToast(data.ok ? '已取得官方车图资源链接' : '未取得车图资源；请查看结果与脱敏响应', data.ok ? 'ok' : 'error');
    } else {
      showToast(data?.error?.message || `请求未发送（HTTP ${status}）`, 'error');
    }
  } catch {
    showToast('无法连接本机服务，请确认服务仍在运行', 'error');
  } finally {
    setBusy(false);
  }
}

async function handleStatus() {
  if (busy || !appState) return;
  if (!appState.selectedVehicleId) {
    showToast('请先查询车辆列表并选择车辆', 'warn');
    return;
  }
  setBusy(true);
  try {
    const { status, data } = await apiRequest('/api/status', { method: 'POST', body: {} });
    if (data?.state) applyState(data.state);
    if (data?.step) {
      renderStatusStep(data.step);
      showToast(data.ok ? '车况查询成功' : '车况查询未成功；请查看脱敏响应与诊断', data.ok ? 'ok' : 'error');
    } else {
      showToast(data?.error?.message || `请求未发送（HTTP ${status}）`, 'error');
    }
  } catch {
    showToast('无法连接本机服务，请确认服务仍在运行', 'error');
  } finally {
    setBusy(false);
  }
}

async function runEnergy(kind) {
  if (busy || !appState) return;
  if (!appState.selectedVehicleId || !appState.session.exchanged) {
    showToast('请先完成登录、令牌交换并选择车辆', 'warn');
    return;
  }
  const month = $('#energy-month').value;
  if (!month) {
    showToast('请选择月份（YYYY-MM）', 'warn');
    return;
  }
  setBusy(true);
  try {
    const { status, data } = await apiRequest(`/api/energy/${kind}`, {
      method: 'POST',
      body: { month },
    });
    if (data?.step) {
      energyFull.add(kind);
      if (data.state) applyState(data.state);
      renderEnergyFull(kind, data.step);
      showToast(
        data.ok ? `${kind} 执行成功` : `${kind} 执行未成功；请查看诊断与脱敏响应`,
        data.ok ? 'ok' : 'error',
      );
    } else {
      if (data?.state) applyState(data.state);
      showToast(data?.error?.message || `请求未发送（HTTP ${status}）`, 'error');
    }
  } catch {
    showToast('无法连接本机服务，请确认服务仍在运行', 'error');
  } finally {
    setBusy(false);
  }
}

async function runAllEnergy() {
  if (busy || !appState) return;
  if (!appState.selectedVehicleId || !appState.session.exchanged) {
    showToast('请先完成登录、令牌交换并选择车辆', 'warn');
    return;
  }
  const month = $('#energy-month').value;
  if (!month) {
    showToast('请选择月份（YYYY-MM）', 'warn');
    return;
  }
  setBusy(true);
  try {
    for (const meta of ENERGY_FALLBACK) {
      const kind = meta.id;
      try {
        const { status, data } = await apiRequest(`/api/energy/${kind}`, {
          method: 'POST',
          body: { month },
        });
        if (data?.step) {
          energyFull.add(kind);
          if (data.state) applyState(data.state);
          renderEnergyFull(kind, data.step);
        } else {
          if (data?.state) applyState(data.state);
          showToast(`${kind}：${data?.error?.message || `请求未发送（HTTP ${status}）`}`, 'error');
        }
      } catch {
        showToast(`${kind}：无法连接本机服务`, 'error');
        break;
      }
    }
    showToast('六个能耗接口已依次执行（不自动重试）；请查看各项状态与诊断', 'ok');
  } finally {
    setBusy(false);
  }
}

async function handleCopyDiagnosis() {
  let text = appState?.diagnosisText || $('#diagnosis-text').textContent || '';
  try {
    const { data } = await apiRequest('/api/state');
    if (data?.state?.diagnosisText) {
      text = data.state.diagnosisText;
      applyState(data.state);
    }
  } catch {
    // 使用现有文本
  }
  if (!text) {
    showToast('暂无可复制的诊断摘要', 'warn');
    return;
  }
  let copied = false;
  try {
    if (navigator.clipboard && typeof navigator.clipboard.writeText === 'function') {
      await navigator.clipboard.writeText(text);
      copied = true;
    }
  } catch {
    copied = false;
  }
  if (!copied) {
    try {
      const ta = document.createElement('textarea');
      ta.value = text;
      ta.setAttribute('readonly', 'readonly');
      ta.className = 'hidden';
      document.body.appendChild(ta);
      ta.select();
      copied = document.execCommand('copy');
      ta.remove();
    } catch {
      copied = false;
    }
  }
  showToast(copied ? '诊断摘要已复制（已脱敏）' : '复制失败：请手动选中诊断摘要文本复制', copied ? 'ok' : 'warn');
}

async function handleReset() {
  if (busy || !appState) return;
  const confirmed = window.confirm('清空当前会话与车辆？\n\n登录次数不会返还；如需再次真实登录，请 Ctrl+C 停止服务后重新启动。');
  if (!confirmed) return;
  setBusy(true);
  try {
    const { status, data } = await apiRequest('/api/reset', { method: 'POST', body: {} });
    if (data?.state) {
      clearAllResultViews();
      $('#login-allow').checked = false;
      $('#login-password').value = '';
      energyFull.clear();
      applyState(data.state);
      showToast('已清空会话与车辆；登录次数保持不变', 'ok');
    } else {
      showToast(data?.error?.message || `清空失败（HTTP ${status}）`, 'error');
    }
  } catch {
    showToast('无法连接本机服务，请确认服务仍在运行', 'error');
  } finally {
    setBusy(false);
  }
}

function clearAllResultViews() {
  for (const id of ['#login-result', '#exchange-result', '#vehicles-result', '#status-result']) {
    const node = $(id);
    if (node) node.textContent = '';
  }
  $('#status-metrics').textContent = '';
  energyFull.clear();
  for (const ui of Object.values(energyEls)) {
    ui.item.classList.remove('ok', 'error');
    ui.status.textContent = '未执行';
    ui.status.className = 'energy-status';
    ui.extracted.textContent = '';
    ui.metaLine.textContent = '';
    ui.body.textContent = '';
    ui.btn.textContent = '执行';
  }
}

function bindEvents() {
  $('#login-allow').addEventListener('change', renderControls);
  $('#login-variant').addEventListener('change', () => {
    syncVariantVisibility();
    renderControls();
  });
  $('#exchange-variant').addEventListener('change', syncVariantVisibility);
  $('#login-btn').addEventListener('click', handleLogin);
  $('#exchange-btn').addEventListener('click', handleExchange);
  $('#vehicles-btn').addEventListener('click', handleVehicles);
  $('#vehicle-image-btn').addEventListener('click', handleVehicleImage);
  $('#status-btn').addEventListener('click', handleStatus);
  $('#energy-all-btn').addEventListener('click', runAllEnergy);
  $('#copy-diagnosis-btn').addEventListener('click', handleCopyDiagnosis);
  $('#reset-btn').addEventListener('click', handleReset);
  $('#refresh-state-btn').addEventListener('click', () => refreshState({ silent: false }));
  for (const id of ['#login-phone', '#login-password']) {
    const input = $(id);
    if (input) {
      input.addEventListener('keydown', (event) => {
        if (event.key === 'Enter') {
          event.preventDefault();
          handleLogin();
        }
      });
    }
  }
  $('#login-allow').checked = false;
}

async function init() {
  $('#login-custom-json').value = LOGIN_TEMPLATE_DEFAULT;
  $('#exchange-custom-json').value = EXCHANGE_TEMPLATE_DEFAULT;
  bindEvents();
  syncVariantVisibility();
  await refreshState({ initial: true, silent: true });
}

if (document.readyState === 'loading') {
  document.addEventListener('DOMContentLoaded', init);
} else {
  init();
}
