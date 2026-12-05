/* Windows operator adapter. The canvas and its visual components live in index.html. */
const host = window.chrome.webview;
const requests = new Map();
let nextRequest = 0;
host.addEventListener('message', ({data}) => {
  const request = requests.get(data.id);
  if (!request) return;
  requests.delete(data.id);
  if (data.error) request.reject(Object.assign(new Error(data.error), {uncertain: data.uncertain}));
  else request.resolve(data.result);
});

function callHost(action, args = {}) {
  const id = ++nextRequest;
  return new Promise((resolve, reject) => {
    requests.set(id, {resolve, reject});
    host.postMessage({id, action, ...args});
  });
}

const byId = id => document.getElementById(id);
const service = document.createElement('input');
service.className = 'inp';
service.placeholder = 'Адрес HTTP-сервиса 1С';
service.setAttribute('aria-label', service.placeholder);
service.value = initialServiceUrl;
byId('login').before(service);
service.hidden = Boolean(initialServiceUrl);
if (initialServiceUrl) {
  const change = document.createElement('button');
  change.className = 'btn ghost';
  change.textContent = 'Настроить подключение';
  change.onclick = () => {
    service.hidden = !service.hidden;
    if (!service.hidden) service.focus();
  };
  byId('pass').closest('.auth-card').append(change);
}

const loginButton = body(1).querySelector('[data-act=login]');
const warehouseCards = body(4).querySelector('.whcards');
const orderHead = body(5).querySelector('.thead');
const orderFields = body(8).querySelector('.grid2');
const orderSubmit = body(8).querySelector('[data-act=order-create]');
const search = document.createElement('div');
search.innerHTML = `<div class="grid2" style="margin-bottom:14px">
  <input class="inp" id="live-search" placeholder="Поиск товара по названию" aria-label="Поиск товара по названию">
  <select class="inp" id="live-product" aria-label="Товар"><option value="">Выберите товар</option></select>
</div>`;
byId('mapStats').after(search);
let connected = false;
let session = 0;
let loading = false;
let submitting = false;
let refreshQueued = false;
let openFormRequest = 0;
let lastUpdate = null;
let mapError = '';
let taskError = '';
let allCells = [];
let chosenAddress = null;
let chosenZone = null;
let cellDetails = null;
let cellError = '';
let cellRequest = 0;
let searchRequest = 0;
let stockRequest = 0;
let stockTimer;
let stock = new Map();
let selectedProduct = '';
let formProducts = [];

const notifyError = error => toast(error.message, true);
const updated = () => lastUpdate?.toLocaleTimeString('ru-RU', {hour:'2-digit', minute:'2-digit', second:'2-digit'});

doLogin = async function () {
  if (loginButton.disabled) return;
  loginButton.disabled = true;
  loginButton.textContent = 'Подключаемся…';
  try {
    const cells = await callHost('connect', {
      url: service.value.trim(), username: byId('login').value, password: byId('pass').value
    });
    byId('pass').value = '';
    connected = true;
    session++;
    applyCells(cells);
    S.user = byId('login').value.trim();
    go(3);
    void refresh();
  } catch (error) {
    service.hidden = false;
    notifyError(error);
  } finally {
    loginButton.disabled = false;
    loginButton.textContent = 'Войти';
  }
};

function disconnect() {
  connected = false;
  session++;
  chosenAddress = chosenZone = null;
  cellDetails = null;
  cellError = mapError = taskError = '';
  lastUpdate = null;
  dashboard.cells = dashboard.tasks = dashboard.operations = null;
  dashboard.updated.clear();
  dashboard.errors.clear();
  applyCells([]);
  D.orders = [];
  renderOrders();
  closeOrder();
  stock = new Map();
  selectedProduct = '';
  byId('live-search').value = '';
  byId('live-product').replaceChildren(new Option('Выберите товар', ''));
  byId('pass').value = '';
  void callHost('disconnect').catch(notifyError);
  go(1);
}

function applyCells(cells) {
  allCells = [...cells].sort((a,b) => a.zone.localeCompare(b.zone) || a.row-b.row || a.column-b.column);
  if (chosenAddress && !allCells.some(cell => cell.address === chosenAddress)) {
    chosenAddress = null;
    cellDetails = null;
  }
  if (chosenZone && !allCells.some(cell => cell.zone === chosenZone)) chosenZone = null;
  if (connected) {
    lastUpdate = new Date();
    dashboard.cells = allCells;
    dashboard.updated.set('cells', Date.now());
  }
  const total = allCells.length;
  const occupied = allCells.filter(c => c.occupied).length;
  const fill = total ? Math.round(100 * occupied / total) : 0;
  Object.assign(WHD[0], {total, occupied, fill});
  const preview = allCells.slice(0, 48).map(c => `<i class="${c.occupied ? 'on' : ''}"></i>`).join('');
  warehouseCards.innerHTML = (mapError ? `<div class="empty">${esc(mapError)}</div>` : '') +
    `<div class="whcard" data-act="pick-wh" data-i="0">
      <div class="mini">${preview}</div><h4>Склад</h4>
      <div class="pbar"><i style="width:${fill}%"></i></div>
      <div class="whmeta"><span>Ячеек: <b>${total}</b></span><span>Занято: <b>${fill}%</b></span></div>
      <button class="btn" style="margin-top:4px">Открыть карту ${ic('arrow')}</button>
    </div>`;
  renderMap();
  if (S.active === 3) renderDashboard();
}

renderMap = function () {
  const zones = [...new Set(allCells.map(c => c.zone))];
  const warehouse = WHD[0];
  const label = mapError
    ? `${mapError}${lastUpdate ? ' Последнее обновление: ' + updated() : ''}`
    : connected ? `${zones.length} секторов` : 'Подключитесь к 1С';
  byId('mapTitle').textContent = warehouse.name;
  byId('mapSub').textContent = label;
  byId('mapTabs').innerHTML = '<button class="tab on" type="button" data-act="refresh-live">Обновить</button>';
  byId('mapStats').innerHTML = [
    ['Всего ячеек', warehouse.total], ['Занято', warehouse.occupied],
    ['Свободно', warehouse.total - warehouse.occupied], ['Заполненность', warehouse.fill + '%']
  ].map(([label, amount]) => `<div class="stat"><small>${label}</small><b>${lastUpdate ? amount : '—'}</b></div>`).join('');
  mapArea().innerHTML = zones.map((zone, si) => {
    const cells = allCells.filter(c => c.zone === zone);
    const count = cells.filter(c => c.occupied).length;
    const rows = [...new Set(cells.map(c => c.row))];
    const tiles = rows.map(row => {
      const shelves = cells.filter(c => c.row === row);
      const columns = [...new Set(cells.map(c => c.column))];
      return `<div class="cells" style="grid-template-columns:repeat(${Math.min(columns.length, 8)},minmax(0,1fr))">${columns.map(column => {
        const c = shelves.find(item => item.column === column);
        if (!c) return '<span></span>';
        const quantity = stock.get(c.address);
        const description = `${c.address} · ${c.occupied ? 'Занята' : 'Свободна'}${quantity ? ' · ' + quantity + ' шт.' : ''}`;
        return `<button type="button" class="cell ${c.occupied ? '' : 'e'} ${c.address === chosenAddress ? 'sel' : ''}"
          data-act="live-cell" data-c="${cells.indexOf(c)}" aria-label="${esc(description)}" title="${esc(description)}"
          style="${quantity ? 'outline:2px solid var(--ok)' : ''}">${esc(c.address)}${c.occupied ? '<span class="bar" style="width:100%"></span>' : ''}</button>`;
      }).join('')}</div>`;
    }).join('');
    return `<div class="sector ${zone === chosenZone ? 'sel' : ''}" data-act="sector" data-s="${si}" style="grid-column:span 2">
      <div class="sec-title"><span>Сектор ${esc(zone)}</span><span>${esc(zone)}</span></div>${tiles}
      <div class="sec-foot"><span>Сектор ${esc(zone)}</span><span>${count} / ${cells.length} занято</span></div></div>`;
  }).join('') || `<div class="empty" style="grid-column:1/-1">${connected && lastUpdate ? 'В схеме склада пока нет ячеек' : 'Ожидание данных склада…'}</div>`;
  renderCell();
};

function renderCell() {
  const info = byId('cellInfo');
  if (chosenAddress) {
    const details = cellDetails
      ? cellDetails.map(c => `<b>${esc(c.name)}</b> · ${c.quantity} шт.`).join('<br>') || 'Ячейка свободна'
      : cellError ? '' : 'Загружаем содержимое…';
    info.innerHTML = `<span class="code">${esc(chosenAddress)}</span>
      <span style="flex:1">${details}${cellError ? '<br>' + esc(cellError) : ''}</span>
      <button class="btn" data-act="live-cell-order">${ic('plus')} Выдать задание</button>`;
  } else if (chosenZone) {
    const cells = allCells.filter(c => c.zone === chosenZone);
    info.innerHTML = `<span class="code">${esc(chosenZone)}</span>
      <span><b>Сектор «${esc(chosenZone)}»</b> · ${cells.length} ячеек · занято ${cells.filter(c => c.occupied).length}</span>`;
  } else {
    info.innerHTML = '<span class="mut">Выберите сектор или ячейку на карте склада</span>';
  }
}

async function refreshCell(address) {
  const request = ++cellRequest;
  const currentSession = session;
  try {
    const details = await callHost('cell', {address});
    if (session !== currentSession || request !== cellRequest || chosenAddress !== address) return;
    cellDetails = details;
    cellError = '';
  } catch (error) {
    if (session !== currentSession || request !== cellRequest || chosenAddress !== address) return;
    cellError = error.message;
  }
  renderCell();
}

pick = function (si, ci) {
  chosenZone = [...new Set(allCells.map(c => c.zone))][si];
  chosenAddress = allCells.filter(c => c.zone === chosenZone)[ci]?.address ?? null;
  cellDetails = null;
  cellError = '';
  renderMap();
  if (chosenAddress) void refreshCell(chosenAddress);
};

byId('live-search').addEventListener('input', () => {
  const request = ++searchRequest;
  const currentSession = session;
  clearTimeout(stockTimer);
  selectedProduct = '';
  stock = new Map();
  renderMap();
  byId('live-product').replaceChildren(new Option('Выберите товар', ''));
  const query = byId('live-search').value.trim();
  if (!query || !connected) return;
  stockTimer = setTimeout(async () => {
    try {
      const products = await callHost('products', {query});
      if (request !== searchRequest || session !== currentSession) return;
      byId('live-product').replaceChildren(
        new Option(products.length ? 'Выберите товар' : 'Товары не найдены', ''),
        ...products.map(p => new Option(p.name, p.id))
      );
      if (products.length === 1) {
        byId('live-product').value = products[0].id;
        byId('live-product').dispatchEvent(new Event('change'));
      }
    } catch (error) {
      if (request === searchRequest && session === currentSession) notifyError(error);
    }
  }, 275);
});
byId('live-product').addEventListener('change', () => {
  selectedProduct = byId('live-product').value;
  stock = new Map();
  renderMap();
  if (selectedProduct) void refreshStock(selectedProduct);
});
async function refreshStock(productId) {
  const request = ++stockRequest;
  const currentSession = session;
  try {
    const positions = await callHost('stock', {productId});
    if (request !== stockRequest || session !== currentSession || selectedProduct !== productId) return;
    stock = new Map(positions.map(p => [p.address, p.quantity]));
    renderMap();
  } catch (error) {
    if (request === stockRequest && session === currentSession && selectedProduct === productId) notifyError(error);
  }
}

orderHead.innerHTML = '<span>№</span><span>Операция</span><span>Товар</span><span>Кол.</span><span>Маршрут</span><span>Факт</span><span>Статус</span>';
renderOrders = function () {
  const filters = [['active','Активные'], ['done','Выполненные']];
  byId('ordTabs').innerHTML = filters.map(([key,label]) =>
    `<button class="tab ${S.ordTab === key ? 'on' : ''}" data-act="ord-tab" data-v="${key}">${label} (${D.orders.filter(o => o.status === key).length})</button>`
  ).join('');
  byId('ordSub').textContent = taskError || (S.ordTab === 'done' ? 'Выполненные задания 1С' : 'Активные задания 1С');
  const orders = D.orders.filter(o => o.status === S.ordTab);
  byId('ordList').innerHTML = orders.length ? orders.map(o =>
    `<div class="row" data-act="ord-open" data-id="${esc(o.id)}">
      <span class="mut" title="${esc(o.id)}">№${esc(o.id)}</span><span class="b">${esc(o.type)}</span>
      <span>${esc(o.product)}</span><span>${o.qty}</span><span class="mut">${esc(route(o))}</span>
      <span class="mut">${o.actual ?? '—'}</span><span><i class="badge ${ST[o.status][0]}">${ST[o.status][1]}</i></span>
    </div>`
  ).join('') : '<div class="empty">Заданий в этой категории нет</div>';
};
const route = o => [o.from, o.to].filter(Boolean).join(' → ') || '—';
openOrder = function (id) {
  const o = D.orders.find(order => order.id === id);
  if (!o) return;
  S.selOrder = id;
  byId('ordModal').innerHTML = `<div class="modal" role="dialog" aria-label="Складское задание">
    <div class="mhead"><div><h3>Задание</h3><span class="mut">${esc(o.id)}</span></div>
    <button class="xbtn" data-act="om-close" aria-label="Закрыть">${ic('x')}</button></div>
    <div class="grid2">
      <div><label class="fl">Операция</label>${esc(o.type)}</div><div><label class="fl">Товар</label>${esc(o.product)}</div>
      <div><label class="fl">План</label>${o.qty} шт.</div><div><label class="fl">Факт</label>${o.actual == null ? '—' : o.actual + ' шт.'}</div>
      <div><label class="fl">Откуда</label>${esc(o.from || '—')}</div><div><label class="fl">Куда</label>${esc(o.to || '—')}</div>
    </div><div class="mfoot"><button class="btn ghost" data-act="om-close">Закрыть</button></div></div>`;
  byId('ordModal').classList.add('show');
};

const orderField = (id, label, element) => `<div><label for="${id}" class="fl">${label}</label>${element}</div>`;
const option = (value, label) => `<option value="${esc(value)}">${esc(label)}</option>`;
orderFields.innerHTML = [
  orderField('live-type', 'Операция', '<select id="live-type" class="inp"><option value="PUTAWAY">Размещение</option><option value="MOVE">Перемещение</option><option value="PICK">Отбор</option></select>'),
  orderField('live-order-product', 'Товар', '<select id="live-order-product" class="inp"></select>'),
  orderField('live-qty', 'Количество', '<input id="live-qty" class="inp" type="number" min="1" max="999999999" step="1" placeholder="0">'),
  orderField('live-from', 'Откуда', '<select id="live-from" class="inp"></select>'),
  orderField('live-to', 'Куда', '<select id="live-to" class="inp"></select>')
].join('');
const taskFormTools = document.createElement('div');
taskFormTools.className = 'tabs';
taskFormTools.style.marginBottom = '14px';
taskFormTools.innerHTML = `<button class="btn ghost" type="button" data-act="voice-task">Заполнить голосом</button>
  <button class="btn ghost" type="button" data-act="placement-task">Подобрать адрес</button>`;
orderFields.before(taskFormTools);
const adviceBox = document.createElement('div');
adviceBox.className = 'total';
adviceBox.hidden = true;
adviceBox.setAttribute('aria-live', 'polite');
orderFields.after(adviceBox);
const voiceDialog = document.createElement('div');
voiceDialog.className = 'modal-wrap';
voiceDialog.innerHTML = `<div class="modal" role="dialog" aria-modal="true" aria-labelledby="voice-title">
  <div class="mhead"><h3 id="voice-title">Голосовой ввод</h3><button class="xbtn" data-act="close-voice" aria-label="Закрыть">${ic('x')}</button></div>
  <label class="fl" for="voice-command">Нажмите Win + H и продиктуйте команду или введите её вручную.</label>
  <textarea class="inp" id="voice-command" placeholder="Разместить десять коробок в А один один"></textarea>
  <p class="dashnotice" id="voice-error" role="status"></p>
  <div class="mfoot"><button class="btn" data-act="apply-voice">Заполнить форму</button><button class="btn ghost" data-act="close-voice">Отмена</button></div>
</div>`;
body(8).append(voiceDialog);
let suggestion = null;
let adviceRevision = 0;
let readingVoice = false;
let voiceRevision = 0;

function resetAdvice() {
  adviceRevision++;
  suggestion = null;
  adviceBox.hidden = true;
}

const updateAddressFields = () => {
  const type = byId('live-type').value;
  byId('live-from').parentElement.hidden = type === 'PUTAWAY';
  byId('live-to').parentElement.hidden = type === 'PICK';
  taskFormTools.querySelector('[data-act=placement-task]').hidden = type !== 'PUTAWAY';
  resetAdvice();
};
byId('live-type').addEventListener('change', updateAddressFields);
byId('live-order-product').addEventListener('change', resetAdvice);
byId('live-qty').addEventListener('input', resetAdvice);
updateAddressFields();

function hideVoice() {
  voiceRevision++;
  voiceDialog.classList.remove('show');
  byId('voice-error').textContent = '';
}
function showVoice() {
  byId('voice-command').value = '';
  voiceDialog.classList.add('show');
  byId('voice-command').focus();
}
voiceDialog.addEventListener('keydown', event => {
  if (event.key === 'Escape') hideVoice();
  if (event.key === 'Enter' && event.ctrlKey) {
    event.preventDefault();
    void applyVoice();
  }
});
voiceDialog.addEventListener('click', event => {
  if (event.target === voiceDialog) hideVoice();
});

async function applyVoice() {
  if (readingVoice) return;
  const text = byId('voice-command').value.trim();
  if (!text) {
    byId('voice-error').textContent = 'Произнесите или введите команду.';
    return;
  }
  const revision = voiceRevision;
  readingVoice = true;
  const apply = voiceDialog.querySelector('[data-act=apply-voice]');
  apply.disabled = true;
  try {
    const draft = await callHost('voiceTask', {text});
    if (revision !== voiceRevision || S.active !== 8) return;
    if (!formProducts.some(product => product.id === draft.productId)) {
      throw new Error('Товар отсутствует в списке. Откройте форму заново.');
    }
    byId('live-type').value = draft.type;
    byId('live-order-product').value = draft.productId;
    byId('live-qty').value = draft.quantity;
    byId('live-from').value = draft.from ?? '';
    byId('live-to').value = draft.to ?? '';
    updateAddressFields();
    hideVoice();
    toast('Проверьте заполненные поля перед созданием задания.');
  } catch (error) {
    if (revision === voiceRevision) byId('voice-error').textContent = error.message;
  } finally {
    readingVoice = false;
    apply.disabled = false;
  }
}

async function requestPlacement() {
  const productId = byId('live-order-product').value;
  const quantity = byId('live-qty').valueAsNumber;
  if (!productId || !Number.isInteger(quantity) || quantity < 1 || quantity > 999999999) {
    toast('Выберите товар и укажите количество.', true);
    return;
  }
  const revision = ++adviceRevision;
  suggestion = null;
  adviceBox.hidden = false;
  adviceBox.textContent = 'Подбираем адрес по остаткам и открытым заданиям…';
  try {
    const result = await callHost('placement', {productId, quantity});
    if (revision !== adviceRevision) return;
    if (!result) {
      adviceBox.textContent = 'Партия целиком не помещается ни в одну ячейку.';
      return;
    }
    suggestion = result.address;
    adviceBox.innerHTML = `<div><b>${esc(result.address)}</b><br>
      ${esc(result.basis)}<br>${esc(result.reason)}<br>Посещений по модели: ${result.visits} · невыполненных заданий: ${result.missed}</div>
      <button class="btn ghost" type="button" data-act="apply-placement">Выбрать</button>`;
  } catch (error) {
    if (revision === adviceRevision) adviceBox.textContent = error.message;
  }
}

async function openForm(address) {
  hideVoice();
  const request = ++openFormRequest;
  const currentSession = session;
  const product = byId('live-order-product');
  orderSubmit.disabled = true;
  product.innerHTML = option('', 'Загружаем товары…');
  const addressOptions = option('', 'Выберите ячейку') + allCells.map(c => option(c.address, c.address)).join('');
  byId('live-from').innerHTML = addressOptions;
  byId('live-to').innerHTML = addressOptions;
  byId('live-from').value = address || '';
  byId('live-to').value = address || '';
  byId('live-type').value = 'PUTAWAY';
  byId('live-qty').value = '';
  updateAddressFields();
  go(8);
  try {
    const products = await callHost('products', {query:''});
    if (request !== openFormRequest || currentSession !== session) return;
    formProducts = products;
    product.innerHTML = option('', 'Выберите товар') + formProducts.map(p => option(p.id,p.name)).join('');
    if (formProducts.some(p => p.id === selectedProduct)) product.value = selectedProduct;
    orderSubmit.disabled = !formProducts.length;
  } catch (error) {
    if (request !== openFormRequest || currentSession !== session) return;
    product.innerHTML = option('', 'Не удалось загрузить товары');
    notifyError(error);
  }
}

createOrder = async function () {
  if (submitting || orderSubmit.disabled) return;
  const type = byId('live-type').value;
  const productId = byId('live-order-product').value;
  const quantity = byId('live-qty').valueAsNumber;
  const from = type === 'PUTAWAY' ? null : byId('live-from').value;
  const to = type === 'PICK' ? null : byId('live-to').value;
  if (!productId || !Number.isInteger(quantity) || quantity < 1 || quantity > 999999999 ||
      from === '' || to === '' || (from && from === to)) {
    toast('Проверьте товар, количество и адреса ячеек.', true);
    return;
  }
  submitting = orderSubmit.disabled = true;
  const currentSession = session;
  try {
    const task = await callHost('createTask', {type, productId, quantity, from, to});
    if (currentSession !== session) return;
    D.orders = [task, ...D.orders.filter(o => o.id !== task.id)];
    dashboard.tasks = D.orders;
    S.ordTab = 'active';
    renderOrders();
    go(5);
    toast(`Задание ${task.id} создано`);
    void refresh(true);
  } catch (error) {
    if (currentSession !== session) return;
    notifyError(error);
    if (error.uncertain) {
      go(5);
      void refresh(true);
    }
  } finally {
    submitting = false;
    orderSubmit.disabled = false;
  }
};

async function refresh(afterMutation = false) {
  if (!connected) return;
  if (loading) {
    refreshQueued ||= afterMutation;
    return;
  }
  const currentSession = session;
  loading = true;
  try {
    await Promise.all([
      callHost('cells').then(cells => {
        if (currentSession !== session) return;
        mapError = '';
        dashboard.errors.delete('cells');
        applyCells(cells);
      }, error => {
        if (currentSession !== session) return;
        mapError = error.message;
        dashboard.errors.set('cells', 'Схема склада временно недоступна.');
        renderMap();
      }),
      callHost('tasks').then(tasks => {
        if (currentSession !== session || refreshQueued) return;
        taskError = '';
        D.orders = tasks;
        dashboard.tasks = tasks;
        dashboard.updated.set('tasks', Date.now());
        dashboard.errors.delete('tasks');
        renderOrders();
        if (S.selOrder) openOrder(S.selOrder);
      }, error => {
        if (currentSession !== session) return;
        taskError = error.message;
        dashboard.errors.set('tasks', 'Задания временно недоступны.');
        renderOrders();
      }),
      callHost('operations').then(operations => {
        if (currentSession !== session) return;
        dashboard.operations = operations;
        dashboard.updated.set('operations', Date.now());
        dashboard.errors.delete('operations');
      }, () => {
        if (currentSession !== session) return;
        dashboard.errors.set('operations', 'Журнал операций временно недоступен.');
      }),
      chosenAddress ? refreshCell(chosenAddress) : null,
      selectedProduct ? refreshStock(selectedProduct) : null,
    ]);
  } finally {
    loading = false;
    if (S.active === 3) renderDashboard();
    if (refreshQueued || currentSession !== session) {
      refreshQueued = false;
      void refresh();
    }
  }
}

body(6).querySelector('.head p').textContent = 'Локальные черновики закупок на время работы приложения';
const createDraft = createForm;
createForm = function () {
  const previous = D.forms.length;
  createDraft();
  if (D.forms.length > previous) {
    D.forms[0].status = 'Черновик';
    renderForms();
  }
};

for (const frame of [3,4,5,6,7,8,9]) {
  const others = body(frame).querySelector('.others');
  others.insertAdjacentHTML('beforeend',
    `<button type="button" class="nav" data-act="workbench" style="background:none;border:0;text-align:left;width:100%">${ic('grid')}Инструменты оператора</button>`);
}
const simulation = document.createElement('button');
simulation.className = 'btn ghost';
simulation.textContent = 'Виртуальный склад';
simulation.style.cssText = 'position:absolute;left:16px;bottom:16px';
simulation.onclick = () => void callHost('simulation').catch(notifyError);
body(1).append(simulation);

const guarded = new Set(['pick-wh','ord-add','ord-open','order-create','form-new','form-create','workbench','live-cell','live-cell-order']);
world.addEventListener('click', event => {
  const target = event.target.closest('[data-act], [data-nav]');
  if (!target) return;
  const action = target.dataset.act;
  const nav = target.dataset.nav;
  const consume = () => {
    event.preventDefault();
    event.stopImmediatePropagation();
  };
  if (submitting && (nav || action === 'ord-back' || action === 'ord-add' || action === 'order-create')) {
    consume();
    return;
  }
  if (nav === '1') {
    consume();
    disconnect();
  } else if (!connected && (nav || guarded.has(action))) {
    consume();
    toast('Войдите в 1С.', true);
    go(1);
  } else if (action === 'ord-add' || action === 'live-cell-order') {
    consume();
    void openForm(action === 'live-cell-order' ? chosenAddress : null);
  } else if (action === 'voice-task' || action === 'close-voice' || action === 'apply-voice') {
    consume();
    if (action === 'voice-task') showVoice();
    if (action === 'close-voice') hideVoice();
    if (action === 'apply-voice') void applyVoice();
  } else if (action === 'placement-task' || action === 'apply-placement') {
    consume();
    if (action === 'placement-task') void requestPlacement();
    if (action === 'apply-placement' && suggestion) {
      byId('live-to').value = suggestion;
      resetAdvice();
    }
  } else if (action === 'ord-open') {
    consume();
    openOrder(target.dataset.id);
  } else if (action === 'live-cell') {
    consume();
    pick(Number(target.closest('.sector').dataset.s), Number(target.dataset.c));
  } else if (action === 'refresh-live') {
    consume();
    void refresh();
  } else if (action === 'workbench') {
    consume();
    void callHost('workbench').catch(notifyError);
  }
}, true);

applyCells([]);
setInterval(refresh, 5000);
