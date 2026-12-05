/* Windows operator adapter for the screens in index.html. */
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
service.addEventListener('keydown', event => {
  if (event.key === 'Enter') void doLogin();
});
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
const hideOrder = closeOrder;
closeOrder = function () {
  const id = S.selOrder;
  hideOrder();
  if (id && S.active === 5) {
    const row = [...byId('ordList').querySelectorAll('[data-id]')].find(item => item.dataset.id === id);
    (row ?? byId('ordTabs').querySelector('[aria-pressed=true]'))?.focus({preventScroll:true});
  }
};

function handleDialogKeys(dialog, close) {
  dialog.addEventListener('keydown', event => {
    if (event.key === 'Escape') {
      event.preventDefault();
      close();
    } else if (event.key === 'Tab') {
      const fields = [...dialog.querySelectorAll('button:not(:disabled), textarea')];
      const edge = event.shiftKey ? fields[0] : fields.at(-1);
      if (event.target !== edge) return;
      event.preventDefault();
      (event.shiftKey ? fields.at(-1) : fields[0])?.focus();
    }
  });
}
handleDialogKeys(byId('ordModal'), closeOrder);

const orderFields = body(8).querySelector('.grid2');
const orderSubmit = body(8).querySelector('[data-act=order-create]');
body(8).querySelector('h2').textContent = 'Новое задание';
orderSubmit.textContent = 'Создать задание';
const search = document.createElement('div');
search.className = 'map-search';
search.innerHTML = `<label class="fl" for="live-product">Товар на карте</label>
  <div class="map-search-actions">
    <select id="live-product"></select>
    <button class="btn ghost" type="button" data-act="clear-product" hidden>Сбросить</button>
  </div>`;
byId('mapStats').after(search);
mapArea().classList.add('live-map');
const stockPanel = document.createElement('aside');
stockPanel.className = 'stock-panel';
stockPanel.setAttribute('aria-labelledby', 'stock-title');
stockPanel.innerHTML = `<h3 id="stock-title">Остатки по адресам</h3>
  <p id="stock-status" role="status"></p><ul id="stock-list" class="scroll"></ul>`;
const mapAreaFrame = mapArea().parentElement;
const mapAndStock = document.createElement('div');
mapAndStock.className = 'map-and-stock';
mapAreaFrame.before(mapAndStock);
mapAndStock.append(mapAreaFrame, stockPanel);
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
let cellUpdated = null;
let cellRequest = 0;
let stockRequest = 0;
let stock = null;
let stockUpdated = null;
let stockKnownAddresses = new Set();
let stockError = '';
let catalog = null;
let catalogPending = null;
let submissionNotice = '';
const demoAddresses = ['A-1-1', 'A-1-2'];
let selectedProduct = '';
const mapProduct = byId('live-product');
const mapChoice = mountChoice(mapProduct, {searchable:true, placeholder:'Название товара или артикул', onOpen:loadMapProducts});

const notifyError = error => toast(error.message, true);
const updated = date => date?.toLocaleTimeString('ru-RU', {hour:'2-digit', minute:'2-digit', second:'2-digit'});

// Keep focus on the same logical control when a server snapshot changes.
function renderControls(container, markup) {
  if (container.innerHTML === markup || container.renderedMarkup === markup) return;
  const focused = document.activeElement;
  const key = container.contains(focused) ? focused.dataset.focusKey : null;
  container.renderedMarkup = markup;
  container.innerHTML = markup;
  if (key) [...container.querySelectorAll('[data-focus-key]')]
    .find(element => element.dataset.focusKey === key)?.focus({preventScroll:true});
}

function statusText(element, text) {
  if (element.textContent !== text) element.textContent = text;
}

doLogin = async function () {
  if (loginButton.disabled) return;
  loginButton.disabled = true;
  loginButton.textContent = 'Подключаемся…';
  try {
    const cells = await callHost('connect', {
      url: service.value.trim(), username: byId('login').value, password: byId('pass').value
    });
    byId('pass').value = '';
    clearTimeout(toastT);
    byId('toast').classList.remove('show');
    byId('toast').textContent = '';
    connected = true;
    session++;
    applyCells(cells);
    S.user = byId('login').value.trim();
    go(3);
    void refresh(true);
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
  cellError = mapError = taskError = submissionNotice = '';
  cellUpdated = null;
  lastUpdate = null;
  dashboard.cells = dashboard.tasks = dashboard.operations = null;
  dashboard.updated.clear();
  dashboard.errors.clear();
  applyCells([]);
  D.orders = [];
  renderOrders();
  closeOrder();
  catalog = catalogPending = null;
  mapProduct.replaceChildren(new Option('', ''));
  mapChoice.refresh();
  mapProduct.dispatchEvent(new Event('change'));
  byId('pass').value = '';
  void callHost('disconnect').catch(notifyError);
  go(1);
}

function applyCells(cells) {
  allCells = [...cells].sort((a,b) => a.zone.localeCompare(b.zone) || a.row-b.row || a.column-b.column);
  if (chosenAddress && !allCells.some(cell => cell.address === chosenAddress)) {
    chosenAddress = null;
    cellDetails = null;
    cellUpdated = null;
    cellError = '';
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
  renderControls(warehouseCards, (mapError ? `<div class="empty">${esc(mapError)}</div>` : '') +
    `<div class="whcard" data-act="pick-wh" data-i="0">
      <div class="mini">${preview}</div><h4>Склад</h4>
      <div class="pbar"><i style="width:${fill}%"></i></div>
      <div class="whmeta"><span>Ячеек: <b>${total}</b></span><span>Занято: <b>${fill}%</b></span></div>
      <button class="btn" data-focus-key="warehouse" style="margin-top:4px">Открыть карту ${ic('arrow')}</button>
    </div>`);
  renderMap();
  if (S.active === 3) renderDashboard();
  if (S.active === 10) renderTools();
}

renderMap = function () {
  const zones = Map.groupBy(allCells, cell => cell.zone);
  const warehouse = WHD[0];
  const label = mapError
    ? `${mapError}${lastUpdate ? ' Последнее обновление: ' + updated(lastUpdate) : ''}`
    : connected ? `${zones.size} секторов` : 'Подключитесь к 1С';
  byId('mapTitle').textContent = warehouse.name;
  byId('mapSub').textContent = label;
  renderControls(byId('mapTabs'), '<button class="tab on" type="button" data-act="refresh-live">Обновить</button>');
  byId('mapStats').innerHTML = [
    ['Всего ячеек', warehouse.total], ['Занято', warehouse.occupied],
    ['Свободно', warehouse.total - warehouse.occupied], ['Заполненность', warehouse.fill + '%']
  ].map(([label, amount]) => `<div class="stat"><small>${label}</small><b>${lastUpdate ? amount : '—'}</b></div>`).join('');
  renderControls(mapArea(), [...zones].map(([zone, cells], si) => {
    const count = cells.filter(c => c.occupied).length;
    const rows = Map.groupBy(cells, cell => cell.row);
    const columns = [...new Set(cells.map(c => c.column))].sort((a,b) => a-b);
    const tiles = [...rows.values()].map(shelves => {
      const positions = new Map(shelves.map(cell => [cell.column, cell]));
      return `<div class="cells">${columns.map(column => {
        const c = positions.get(column);
        if (!c) return '<span></span>';
        const quantity = stock?.get(c.address);
        const description = `${c.address} · ${c.occupied ? 'Занята' : 'Свободна'}${quantity ? ' · ' + quantity + ' шт.' + (stockError ? ' · устарело' : '') : ''}`;
        return `<button type="button" class="cell ${c.occupied ? '' : 'e'} ${c.address === chosenAddress ? 'sel' : ''}"
          data-act="live-cell" data-address="${esc(c.address)}" data-focus-key="cell:${esc(c.address)}" aria-pressed="${c.address === chosenAddress}" aria-label="${esc(description)}" title="${esc(description)}"
          style="${quantity ? 'box-shadow:inset 0 0 0 2px var(--ok)' : ''}">${esc(c.address)}${c.occupied ? '<span class="bar" style="width:100%"></span>' : ''}</button>`;
      }).join('')}</div>`;
    }).join('');
    return `<div class="sector ${zone === chosenZone ? 'sel' : ''}" data-act="sector" data-s="${si}">
      <div class="sec-title"><button type="button" class="zone-button" data-act="sector" data-s="${si}" data-focus-key="zone:${esc(zone)}" aria-pressed="${zone === chosenZone}">Сектор ${esc(zone)}</button><span>${esc(zone)}</span></div>${tiles}
      <div class="sec-foot"><span>Сектор ${esc(zone)}</span><span>${count} / ${cells.length} занято</span></div></div>`;
  }).join('') || `<div class="empty" style="grid-column:1/-1">${connected && lastUpdate ? 'В схеме склада пока нет ячеек' : 'Ожидание данных склада…'}</div>`);
  renderCell();
  renderStock();
};

function renderCell() {
  const info = byId('cellInfo');
  if (chosenAddress) {
    const details = cellDetails
      ? cellDetails.map(c => `<b>${esc(c.name)}</b> · ${c.quantity} шт.`).join('<br>') || 'Ячейка свободна'
      : cellError ? '' : 'Загружаем содержимое…';
    const warning = cellError && (cellUpdated
      ? `Данные ячейки устарели. Последнее обновление: ${updated(cellUpdated)}. ${cellError}`
      : `Содержимое ячейки неизвестно. ${cellError}`);
    renderControls(info, `<span class="code">${esc(chosenAddress)}</span>
      <span style="flex:1">${details}${warning ? '<br>' + esc(warning) : ''}</span>
      <button class="btn" data-act="live-cell-order" data-focus-key="cell-order">${ic('plus')} Выдать задание</button>`);
  } else if (chosenZone) {
    const cells = allCells.filter(c => c.zone === chosenZone);
    renderControls(info, `<span class="code">${esc(chosenZone)}</span>
      <span><b>Сектор «${esc(chosenZone)}»</b> · ${cells.length} ячеек · занято ${cells.filter(c => c.occupied).length}</span>`);
  } else {
    renderControls(info, '<span class="mut">Выберите сектор или ячейку на карте склада</span>');
  }
}

async function refreshCell(address) {
  const request = ++cellRequest;
  const currentSession = session;
  try {
    const details = await callHost('cell', {address});
    if (session !== currentSession || request !== cellRequest || chosenAddress !== address) return;
    cellDetails = details;
    cellUpdated = new Date();
    cellError = '';
  } catch (error) {
    if (session !== currentSession || request !== cellRequest || chosenAddress !== address) return;
    cellError = error.message;
  }
  renderCell();
}

function selectCell(address, reveal = false) {
  const cell = allCells.find(item => item.address === address);
  if (!cell) return;
  if (chosenAddress !== address) {
    cellDetails = null;
    cellUpdated = null;
    cellError = '';
  }
  chosenAddress = address;
  chosenZone = cell.zone;
  renderMap();
  if (reveal) {
    const tile = [...mapArea().querySelectorAll('[data-address]')]
      .find(button => button.dataset.address === address);
    tile?.scrollIntoView({block:'nearest'});
  }
  void refreshCell(address);
}

pick = function (si) {
  chosenZone = [...new Set(allCells.map(c => c.zone))][si];
  chosenAddress = null;
  cellDetails = null;
  cellUpdated = null;
  cellError = '';
  renderMap();
};

function renderStock() {
  const known = new Set(allCells.map(cell => cell.address));
  const addresses = new Set([
    ...(stock?.keys() ?? []),
    ...demoAddresses.filter(address => known.has(address)),
    ...(chosenAddress ? [chosenAddress] : []),
  ]);
  const status = !selectedProduct ? 'Выберите товар, чтобы увидеть его остатки.'
    : stockError ? (stockUpdated
      ? `Остатки устарели. Последнее обновление: ${updated(stockUpdated)}. ${stockError}`
      : `Количество неизвестно. ${stockError}`)
    : !stock ? 'Загружаем остатки…'
    : `${stock.size ? 'Доступные ячейки' : 'В доступных ячейках остатков нет'} · обновлено ${updated(stockUpdated)}`;
  statusText(byId('stock-status'), status);
  renderControls(byId('stock-list'), selectedProduct ? [...addresses]
    .sort((a,b) => a.localeCompare(b, 'ru', {numeric:true}))
    .map(address => {
      const quantity = stock?.get(address) ?? (stockKnownAddresses.has(address) ? 0 : null);
      const amount = quantity === null ? 'Неизвестно' : `${quantity} шт.${stockError ? ' · устарело' : ''}`;
      const label = `${esc(address)} <span>${amount}</span>`;
      return `<li>${known.has(address)
        ? `<button type="button" data-act="stock-cell" data-address="${esc(address)}"
             data-focus-key="stock:${esc(address)}" aria-pressed="${chosenAddress === address}">${label}</button>`
        : `<div>${label}</div>`}</li>`;
    }).join('') : '');
}

function resetStock(productId) {
  stockRequest++;
  selectedProduct = productId;
  stock = stockUpdated = null;
  stockKnownAddresses.clear();
  stockError = '';
  renderMap();
}

function loadCatalog(force = false) {
  if (catalogPending) return catalogPending;
  if (catalog && !force) return Promise.resolve(catalog);
  const currentSession = session;
  catalogPending = callHost('products', {query:''}).then(products => {
    if (session === currentSession) catalog = products;
    return products;
  }).finally(() => {
    if (session === currentSession) catalogPending = null;
  });
  return catalogPending;
}

function populateChoice(select, choice, items, value = select.value, emptyMessage = '') {
  select.replaceChildren(new Option('', ''), ...items.map(item => new Option(item.name, item.id)));
  select.value = items.some(item => item.id === value) ? value : '';
  choice.refresh(emptyMessage);
}

async function loadMapProducts(force = false) {
  if (!connected) return;
  const currentSession = session;
  if (!catalog) mapChoice.refresh('Загружаем товары…');
  try {
    const products = await loadCatalog(force);
    if (session !== currentSession) return;
    if (force || mapProduct.options.length <= 1) {
      populateChoice(mapProduct, mapChoice, products, mapProduct.value, 'В каталоге пока нет товаров');
      if (mapProduct.value !== selectedProduct) mapProduct.dispatchEvent(new Event('change'));
    }
  } catch (error) {
    if (session === currentSession) {
      mapChoice.refresh('Каталог недоступен. Закройте список и откройте его снова.');
      if (force) notifyError(error);
    }
  }
}

mapProduct.addEventListener('change', () => {
  search.querySelector('[data-act=clear-product]').hidden = !mapProduct.value;
  resetStock(mapProduct.value);
  if (selectedProduct) void refreshStock(selectedProduct);
});

async function refreshStock(productId) {
  const request = ++stockRequest;
  const currentSession = session;
  try {
    const positions = await callHost('stock', {productId});
    if (request !== stockRequest || session !== currentSession || selectedProduct !== productId) return;
    stock = new Map(positions.map(p => [p.address, p.quantity]));
    stockKnownAddresses = new Set(allCells.map(cell => cell.address));
    stockUpdated = new Date();
    stockError = '';
  } catch (error) {
    if (request !== stockRequest || session !== currentSession || selectedProduct !== productId) return;
    stockError = error.message;
  }
  renderMap();
}

const taskNotice = document.createElement('p');
taskNotice.className = 'dashnotice';
taskNotice.setAttribute('role','status');
byId('ordTabs').before(taskNotice);
orderHead.innerHTML = '<span>№</span><span>Операция</span><span>Товар</span><span>Кол.</span><span>Маршрут</span><span>Факт</span><span>Статус</span>';
renderOrders = function () {
  const filters = [['active','Активные'], ['done','Выполненные']];
  renderControls(byId('ordTabs'), filters.map(([key,label]) =>
    `<button class="tab ${S.ordTab === key ? 'on' : ''}" data-act="ord-tab" data-v="${key}" data-focus-key="tab:${key}" aria-pressed="${S.ordTab === key}">${label} (${D.orders.filter(o => o.status === key).length})</button>`
  ).join(''));
  statusText(taskNotice, submissionNotice);
  byId('ordSub').textContent = taskError || (S.ordTab === 'done' ? 'Выполненные задания 1С' : 'Активные задания 1С');
  const orders = D.orders.filter(o => o.status === S.ordTab);
  renderControls(byId('ordList'), orders.length ? orders.map(o =>
    `<button type="button" class="row live-order-row" data-act="ord-open" data-id="${esc(o.id)}" data-focus-key="order:${esc(o.id)}">
      <span class="mut" title="${esc(o.id)}">№${esc(o.id)}</span><span class="b">${esc(o.type)}</span>
      <span>${esc(o.product)}</span><span>${o.qty}</span><span class="mut">${esc(route(o))}</span>
      <span class="mut">${o.actual ?? '—'}</span><span><i class="badge ${ST[o.status][0]}">${ST[o.status][1]}</i></span>
    </button>`
  ).join('') : '<div class="empty">Заданий в этой категории нет</div>');
};
const route = o => [o.from, o.to].filter(Boolean).join(' → ') || '—';
openOrder = function (id) {
  const o = D.orders.find(order => order.id === id);
  if (!o) { closeOrder(); return; }
  S.selOrder = id;
  const modal = byId('ordModal');
  const opening = !modal.classList.contains('show');
  renderControls(modal, `<div class="modal" role="dialog" aria-modal="true" aria-label="Складское задание">
    <div class="mhead"><div><h3>Задание</h3><span class="mut">${esc(o.id)}</span></div>
    <button class="xbtn" data-act="om-close" data-focus-key="order-close-icon" aria-label="Закрыть">${ic('x')}</button></div>
    <div class="grid2">
      <div><label class="fl">Операция</label>${esc(o.type)}</div><div><label class="fl">Товар</label>${esc(o.product)}</div>
      <div><label class="fl">План</label>${o.qty} шт.</div><div><label class="fl">Факт</label>${o.actual == null ? '—' : o.actual + ' шт.'}</div>
      <div><label class="fl">Откуда</label>${esc(o.from || '—')}</div><div><label class="fl">Куда</label>${esc(o.to || '—')}</div>
    </div><div class="mfoot"><button class="btn ghost" data-act="om-close" data-focus-key="order-close">Закрыть</button></div></div>`);
  modal.classList.add('show');
  if (opening) modal.querySelector('button').focus();

};

const orderField = (id, label, element) => `<div><label for="${id}" class="fl">${label}</label>${element}</div>`;
orderFields.innerHTML = [
  orderField('live-type', 'Операция', '<select id="live-type" class="inp"><option value="PUTAWAY">Размещение</option><option value="MOVE">Перемещение</option><option value="PICK">Отбор</option></select>'),
  orderField('live-order-product', 'Товар', '<select id="live-order-product" class="inp"></select>'),
  orderField('live-qty', 'Количество', '<input id="live-qty" class="inp" type="number" min="1" max="999999999" step="1" placeholder="0">'),
  orderField('live-from', 'Откуда', '<select id="live-from" class="inp"></select>'),
  orderField('live-to', 'Куда', '<select id="live-to" class="inp"></select>')
].join('');
const typeChoice = mountChoice(byId('live-type'));
const productChoice = mountChoice(byId('live-order-product'), {
  searchable:true, placeholder:'Название товара или артикул', onOpen:() => void loadFormProducts(),
});
const fromChoice = mountChoice(byId('live-from'), {searchable:true, placeholder:'Адрес ячейки', normalize:normalizeAddress});
const toChoice = mountChoice(byId('live-to'), {searchable:true, placeholder:'Адрес ячейки', normalize:normalizeAddress});
const purchaseWarehouse = byId('nf-wh');
const fixedWarehouse = document.createElement('input');
fixedWarehouse.className = 'inp';
fixedWarehouse.id = purchaseWarehouse.id;
fixedWarehouse.value = purchaseWarehouse.value;
fixedWarehouse.readOnly = true;
fixedWarehouse.setAttribute('aria-label', 'Склад');
purchaseWarehouse.replaceWith(fixedWarehouse);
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
  <textarea class="inp" id="voice-command" placeholder="Разместить десять коробок упаковочных в А один один"></textarea>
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
  if (voiceDialog.classList.contains('show') && S.active === 8) {
    taskFormTools.querySelector('[data-act=voice-task]').focus();
  }
  voiceRevision++;
  voiceDialog.classList.remove('show');
  byId('voice-error').textContent = '';
}
function showVoice() {
  byId('voice-command').value = '';
  voiceDialog.classList.add('show');
  byId('voice-command').focus();
}
handleDialogKeys(voiceDialog, hideVoice);
voiceDialog.addEventListener('keydown', event => {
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
    if (!catalog?.some(product => product.id === draft.productId)) {
      throw new Error('Товар отсутствует в списке. Откройте форму заново.');
    }
    byId('live-type').value = draft.type;
    byId('live-order-product').value = draft.productId;
    byId('live-qty').value = draft.quantity;
    byId('live-from').value = draft.from ?? '';
    byId('live-to').value = draft.to ?? '';
    syncTaskChoices();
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

function syncTaskChoices() {
  for (const choice of [typeChoice, productChoice, fromChoice, toChoice]) choice.sync();
}

async function loadFormProducts() {
  if (!connected || byId('live-order-product').options.length > 1) return;
  const request = openFormRequest;
  const currentSession = session;
  const product = byId('live-order-product');
  productChoice.refresh('Загружаем товары…');
  try {
    const products = await loadCatalog();
    if (request !== openFormRequest || currentSession !== session) return;
    populateChoice(product, productChoice, products, product.value || selectedProduct, 'В каталоге пока нет товаров');
    orderSubmit.disabled = !products.length;
  } catch (_) {
    if (request !== openFormRequest || currentSession !== session) return;
    productChoice.refresh('Каталог недоступен. Закройте список и откройте его снова.');
  }
}

function openForm(address, placement = false) {
  hideVoice();
  openFormRequest++;
  orderSubmit.disabled = true;
  const cells = allCells.map(cell => ({id:cell.address, name:cell.address}));
  populateChoice(byId('live-order-product'), productChoice, [], '', 'Загружаем товары…');
  populateChoice(byId('live-from'), fromChoice, cells, address, 'В схеме склада пока нет ячеек');
  populateChoice(byId('live-to'), toChoice, cells, address, 'В схеме склада пока нет ячеек');
  byId('live-type').value = 'PUTAWAY';
  byId('live-qty').value = '';
  syncTaskChoices();
  updateAddressFields();
  go(8);
  (placement ? productChoice : typeChoice).trigger.focus();
  void loadFormProducts();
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
    submissionNotice = '';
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
      submissionNotice = error.message;
      renderOrders();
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
        if (S.active === 10) renderTools();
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

const toolsCell = byId('tools-cell');
const toolsChoice = mountChoice(toolsCell, {searchable:true, placeholder:'Например, A-1-2', normalize:normalizeAddress});
let toolsAddresses = '';

function renderTools() {
  statusText(byId('tools-status'), mapError
    ? `Схема склада временно недоступна.${lastUpdate ? ' Последнее обновление: ' + updated(lastUpdate) : ''}`
    : `Ячеек на складе: ${allCells.length}`);
  const addresses = allCells.map(cell => cell.address);
  const signature = JSON.stringify(addresses);
  if (signature !== toolsAddresses) {
    toolsAddresses = signature;
    populateChoice(toolsCell, toolsChoice, addresses.map(address => ({id:address, name:address})),
      toolsCell.value, 'В схеме склада пока нет ячеек');
  }
  const empty = allCells.filter(cell => !cell.occupied);
  statusText(byId('tools-empty-count'), String(empty.length));
  renderControls(byId('tools-empty'), empty.map(({address}) =>
    `<button class="btn ghost" type="button" data-act="tools-cell" data-address="${esc(address)}"
      data-focus-key="tools:${esc(address)}">${esc(address)} ${ic('arrow')}</button>`
  ).join('') || '<p>По схеме склада пустых ячеек нет.</p>');
}

function openMapCell(address) {
  if (!address) return;
  go(7);
  selectCell(address, true);
}
toolsCell.addEventListener('change', () => openMapCell(toolsCell.value));

for (const frame of [3,4,5,6,7,8,9,10]) {
  const others = body(frame).querySelector('.others');
  others.insertAdjacentHTML('beforeend',
    `<button type="button" class="nav ${frame === 10 ? 'on' : ''}" data-nav="10"
      ${frame === 10 ? 'aria-current="page"' : ''}>${ic('grid')}<span>Инструменты оператора</span></button>`);
}
const simulation = document.createElement('button');
simulation.className = 'btn ghost';
simulation.textContent = 'Виртуальный склад';
simulation.style.cssText = 'position:absolute;left:16px;bottom:16px';
simulation.onclick = () => void callHost('simulation').catch(notifyError);
body(1).append(simulation);

const guarded = new Set(['pick-wh','ord-add','ord-open','order-create','form-new','form-create','live-cell','live-cell-order']);
world.addEventListener('click', event => {
  const target = event.target.closest('[data-act], [data-nav]');
  if (!target) return;
  const action = target.dataset.act;
  const nav = target.dataset.nav;
  const consume = () => {
    event.preventDefault();
    event.stopImmediatePropagation();
  };
  if (nav && S.selOrder) closeOrder();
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
    openForm(action === 'live-cell-order' ? chosenAddress : null);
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
      toChoice.sync();
      toChoice.trigger.focus();
    }
  } else if (action === 'ord-open') {
    consume();
    openOrder(target.dataset.id);
  } else if (action === 'live-cell') {
    consume();
    selectCell(target.dataset.address);
  } else if (action === 'stock-cell') {
    consume();
    selectCell(target.dataset.address, true);
  } else if (action === 'refresh-live') {
    consume();
    if (S.active === 7) void loadMapProducts(true);
    void refresh();
  } else if (action === 'clear-product') {
    consume();
    mapProduct.value = '';
    mapProduct.dispatchEvent(new Event('change'));
    mapChoice.trigger.focus();
  } else if (action === 'tools-cell' || action === 'tools-placement' || action === 'tools-simulation') {
    consume();
    if (action === 'tools-cell') openMapCell(target.dataset.address);
    else if (action === 'tools-placement') openForm(null, true);
    else void callHost('simulation').catch(notifyError);
  }
}, true);

applyCells([]);
setInterval(() => void refresh(), 5000);
