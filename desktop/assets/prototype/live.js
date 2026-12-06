/* Operator adapter for the screens in index.html. */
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
const orderHead = body(5).querySelector('.thead');
body(5).querySelector('.content').classList.add('tasks-content');
body(7).querySelector('.content').classList.add('map-content');
body(8).querySelector('.content').classList.add('task-content');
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
      const last = fields[fields.length - 1];
      const edge = event.shiftKey ? fields[0] : last;
      if (event.target !== edge) return;
      event.preventDefault();
      (event.shiftKey ? last : fields[0])?.focus();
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
byId('mapStats').after(search);
mapArea().classList.add('live-map');
const stockPanel = document.createElement('aside');
stockPanel.className = 'stock-panel';
stockPanel.setAttribute('aria-labelledby', 'stock-title');
stockPanel.innerHTML = `<details id="stock-details" open>
  <summary id="stock-title">Остатки товара</summary>
  <p id="stock-status" role="status"></p><ul id="stock-list"></ul></details>`;
// Keep product lookup data available until its panel has a new location.
stockPanel.hidden = true;
document.querySelector('.warehouse-plan').after(stockPanel);
let connected = false;
let session = 0;
const pendingRefreshes = new Map();
let manualRefresh = null;
let rollbackRunning = false;
let submitting = false;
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
let stockError = '';
const pendingStock = new Map();
let catalog = null;
let catalogPending = null;
let submissionNotice = '';
let selectedProduct = '';
const mapSearch = mountProductSearch(search, {
  prefix:'map', page:7, id:'live-product', label:'Товар на карте',
  amount:mapProductAmount,
  onChange(id) {
    resetStock(id);
    if (id) void refreshStock(id);
  },
});
const dashboardSearch = mountProductSearch(byId('analytics-product-search'), {
  prefix:'analytics', page:3, id:'analytics-query', label:'Товар',
  amount:catalogAmount,
  onChange:renderAnalytics,
});
const mapProduct = mapSearch.select;
const mapChoice = mapSearch.choice;
const loadMapProducts = mapSearch.load;
const chooseMapProduct = mapSearch.choose;

const notifyError = error => toast(error.message, true);
const updated = date => date?.toLocaleTimeString('ru-RU', {hour:'2-digit', minute:'2-digit', second:'2-digit'});
const taskNumber = id => id.length > 10 ? `…${id.slice(-8).toUpperCase()}` : id;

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
  } catch (error) {
    service.hidden = false;
    notifyError(error);
  } finally {
    loginButton.disabled = false;
    loginButton.textContent = 'Войти';
  }
};

function disconnect() {
  closeVoiceAssistant();
  resetRollbackForm();
  connected = false;
  session++;
  pendingRefreshes.clear();
  manualRefresh = null;
  syncRefreshButtons();
  pendingStock.clear();
  catalogAmountCache.clear();
  clearTimeout(catalogAmountTimer);
  catalogAmountTimer = null;
  catalogLimit = catalogPageSize;
  hideVoice();
  discardTaskDraft();
  resetFormProductScope();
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
  Object.values(taskSelections).forEach(selection => selection.clear());
  taskSort = '';
  closeTaskFilter();
  renderOrders();
  closeOrder();
  catalog = catalogPending = null;
  catalogRows = [];
  catalogCategory = null;
  catalogBarcodeMatch = null;
  catalogMessage = '';
  byId('catalog-query').value = '';
  renderProductCatalog();
  mapSearch.reset();
  dashboardSearch.reset();
  byId('pass').value = '';
  void callHost('disconnect').catch(notifyError);
  go(1);
}

const rollbackOpen = byId('rollback-open');
const rollbackStatus = byId('rollback-status');
const rollbackForm = byId('rollback-confirm');
const rollbackWord = byId('rollback-word');
const rollbackStopped = byId('rollback-stopped');
const rollbackSubmit = byId('rollback-submit');

function rollbackMessage(message) {
  rollbackStatus.textContent = message;
  rollbackStatus.hidden = !message;
}

function resetRollbackForm() {
  rollbackForm.hidden = true;
  rollbackWord.value = '';
  rollbackStopped.checked = false;
  rollbackMessage('');
  rollbackSubmit.disabled = true;
}

function updateRollbackButton() {
  rollbackSubmit.disabled = rollbackRunning || !rollbackStopped.checked || rollbackWord.value.trim() !== 'ОТКАТ';
}

rollbackOpen.addEventListener('click', async () => {
  rollbackOpen.disabled = true;
  rollbackMessage('');
  const currentSession = session;
  try {
    const available = await callHost('demoRollbackAvailable');
    if (session !== currentSession || S.active !== 12) return;
    if (available) {
      rollbackForm.hidden = false;
      rollbackStopped.focus();
    } else {
      rollbackMessage('Откат запускается на Windows-компьютере с локальной файловой демобазой и настроенной контрольной копией.');
    }
  } catch (error) {
    if (session === currentSession && S.active === 12) rollbackMessage(error.message);
  } finally {
    rollbackOpen.disabled = rollbackRunning;
  }
});
rollbackWord.addEventListener('input', updateRollbackButton);
rollbackStopped.addEventListener('change', updateRollbackButton);
byId('rollback-cancel').addEventListener('click', () => {
  resetRollbackForm();
  rollbackOpen.focus();
});
rollbackForm.addEventListener('submit', async event => {
  event.preventDefault();
  if (rollbackForm.hidden || rollbackSubmit.disabled) return;
  rollbackRunning = true;
  closeVoiceAssistant();
  rollbackOpen.disabled = true;
  rollbackForm.inert = true;
  updateRollbackButton();
  rollbackMessage('Восстанавливаем контрольную копию…');
  try {
    await callHost('demoRollback', {
      confirmation:rollbackWord.value.trim(),
      publicationStopped:rollbackStopped.checked,
    });
    disconnect();
    toast('Демобаза восстановлена. Запустите публикацию 1С и войдите снова.');
  } catch (error) {
    rollbackMessage(error.message);
  } finally {
    rollbackRunning = false;
    rollbackOpen.disabled = false;
    rollbackForm.inert = false;
    updateRollbackButton();
  }
});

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
  renderMap();
  if (S.active === 8 && !submitting) void refreshSourceChoices();
  if (S.active === 3) renderDashboard();
}

function groupCells(cells, field) {
  const groups = new Map();
  for (const cell of cells) {
    const key = cell[field];
    if (!groups.has(key)) groups.set(key, []);
    groups.get(key).push(cell);
  }
  return groups;
}

const heatWindowDays = 7;

function countMapPicks() {
  const operations = dashboard.operations;
  const byCell = new Map();
  let max = 0;
  const product = selectedProduct ? catalog?.find(item => item.id === selectedProduct) : null;
  if (operations === null) return {byCell, max, product};
  const uniqueName = product && catalog.filter(item => item.name === product.name).length === 1;
  const cutoff = Date.now() - heatWindowDays * 86400_000;
  const known = new Set(allCells.map(cell => cell.address));
  for (const op of operations) {
    if (op.type !== 'Отбор' || !known.has(op.from) || op.quantity <= 0 ||
        !(Date.parse(op.completedAt) >= cutoff) ||
        (selectedProduct && !(op.productId ? op.productId === selectedProduct :
          uniqueName && op.product === product.name))) continue;
    const count = (byCell.get(op.from) ?? 0) + 1;
    byCell.set(op.from, count);
    max = Math.max(max, count);
  }
  return {byCell, max, product};
}

function updateHeatLegend({max, product}) {
  const stale = dashboard.errors.has('operations');
  if (dashboard.operations === null) {
    setHeatScale(null, stale ? 'Журнал отборов недоступен' : 'Загружаем журнал отборов');
    return;
  }
  setHeatScale(max, `Отборы за ${heatWindowDays} дней · ${product ? product.name + ' · ' : ''}от 0 до ${formatCount(max)} на ячейку${stale ? ' · данные устарели' : ''}`);
}

mapHeatToggled = function (enabled) {
  renderMap();
  if (enabled) refresh();
};

renderMap = function () {
  const zones = groupCells(allCells, 'zone');
  const heat = mapView.heat || chosenAddress ? countMapPicks() : null;
  if (mapView.heat) updateHeatLegend(heat);
  const warehouse = WHD[0];
  const label = mapError
    ? `${mapError}${lastUpdate ? ' Последнее обновление: ' + updated(lastUpdate) : ''}`
    : connected ? `Секторы · ${zones.size}` : 'Подключитесь к 1С';
  byId('mapTitle').textContent = warehouse.name;
  byId('mapSub').textContent = label;
  renderControls(byId('mapTabs'), '<button class="btn ghost" type="button" data-act="refresh-live">Обновить</button>');
  syncRefreshButtons();
  byId('mapStats').innerHTML = [
    ['Всего ячеек', warehouse.total], ['Занято', warehouse.occupied],
    ['Свободно', warehouse.total - warehouse.occupied], ['Заполненность', warehouse.fill + '%']
  ].map(([label, amount]) => `<div class="stat"><small>${label}</small><b>${lastUpdate ? amount : '—'}</b></div>`).join('');
  renderControls(mapArea(), [...zones].map(([zone, cells], si) => {
    const count = cells.filter(c => c.occupied).length;
    const rows = groupCells(cells, 'row');
    const columns = [...new Set(cells.map(c => c.column))].sort((a,b) => a-b);
    const displayColumns = columns.length;
    const tiles = [...rows].sort(([a],[b]) => Number(a) - Number(b)).map(([,shelves]) => {
      const positions = new Map(shelves.map(cell => [cell.column, cell]));
      return `<div class="cells" style="--column-count:${displayColumns}">${columns.map(column => {
        const c = positions.get(column);
        if (!c) return '<span></span>';
        const quantity = stock?.get(c.address);
        const picks = mapView.heat ? heat.byCell.get(c.address) ?? 0 : 0;
        const temperature = picks ? (35 + 65 * picks / heat.max).toFixed(2) : 0;
        const heatStyle = picks ? ` style="--heat-strength:${temperature}%"` : '';
        const heatDescription = mapView.heat && heat.max ? ` · отборов за 7 дней: ${picks}` : '';
        const description = `${c.address} · ${c.occupied ? 'Занята' : 'Свободна'}${quantity ? ' · ' + quantity + ' шт.' + (stockError ? ' · устарело' : '') : ''}${heatDescription}`;
        return `<button type="button"${heatStyle} class="cell ${picks ? 'hot-cell' : ''} ${c.occupied ? '' : 'e'} ${c.address === chosenAddress ? 'sel' : ''} ${quantity > 0 ? 'stock-match' : ''}"
          data-act="live-cell" data-address="${esc(c.address)}" data-focus-key="cell:${esc(c.address)}" aria-pressed="${c.address === chosenAddress}" aria-label="${esc(description)}" title="${esc(description)}"
          >${quantity > 0 ? formatCount(quantity) + ' шт.' : esc(c.address)}${c.occupied ? '<span class="bar" style="width:100%"></span>' : ''}${quantity > 0 ? '<span class="match-dot" aria-hidden="true"></span>' : ''}</button>`;
      }).join('')}</div>`;
    }).join('');
    return `<div class="sector ${zone === chosenZone ? 'sel' : ''}" data-act="sector" data-s="${si}">
      <div class="sec-title"><button type="button" class="zone-button" data-act="sector" data-s="${si}" data-focus-key="zone:${esc(zone)}" aria-pressed="${zone === chosenZone}">Сектор ${esc(zone)}</button><span>${count} из ${cells.length} занято</span></div>${tiles}</div>`;
  }).join('') || `<div class="empty" style="grid-column:1/-1">${connected && lastUpdate ? 'В схеме склада пока нет ячеек' : 'Ожидание данных склада…'}</div>`);
  renderCell(heat);
  renderStock();
  mapView.rendered();
};

function renderCell(heat = null) {
  const info = byId('cellInfo');
  info.hidden = !chosenAddress;
  if (!chosenAddress) return;
  heat ??= countMapPicks();
  const heatStale = dashboard.errors.has('operations');
  const heatLabel = dashboard.operations === null
    ? (heatStale ? 'Журнал отборов недоступен' : 'Загружаем индекс теплоты')
    : `Число отборов за последние ${heatWindowDays} суток${heat.product ? ' · ' + heat.product.name : ''}${heatStale ? ' · данные устарели' : ''}`;
  const occupied = cellDetails
    ? cellDetails.some(item => item.quantity > 0)
    : allCells.some(cell => cell.address === chosenAddress && cell.occupied);
  const details = cellDetails
    ? cellDetails.map(c => `<div class="cell-item-row"><button class="cell-product" type="button" data-act="cell-product"
        data-product="${esc(c.productId)}" data-focus-key="cell-product:${esc(c.productId)}" title="${esc(c.name)}"
        aria-pressed="${c.productId === selectedProduct}">${esc(c.name)}</button>
        <span class="cell-quantity">${formatCount(c.quantity)} шт.</span></div>`).join('') || 'Ячейка свободна'
    : cellError ? '' : 'Загружаем содержимое…';
  const warning = cellError && (cellUpdated
    ? `Данные ячейки устарели. Последнее обновление: ${updated(cellUpdated)}. ${cellError}`
    : `Содержимое ячейки неизвестно. ${cellError}`);
  renderControls(info, `${cellPanelHeader(chosenAddress, {
    occupied,
    heat:dashboard.operations === null ? null : heat.byCell.get(chosenAddress) ?? 0,
    heatLabel,
  })}
    <div class="cell-summary">${details}${warning ? '<p class="mut">' + esc(warning) + '</p>' : ''}</div>
    <button class="btn" data-act="live-cell-order" data-focus-key="cell-order">${ic('plus')} Создать задание</button>`);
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
    mapView.reveal(tile);
  }
  void refreshCell(address);
  if (!dashboard.updated.has('operations') ||
      Date.now() - dashboard.updated.get('operations') > 30_000) refreshOperations();
}

function clearCellSelection() {
  cellRequest++;
  chosenAddress = null;
  cellDetails = null;
  cellUpdated = null;
  cellError = '';
}

dismissMapSelection = function () {
  if (chosenAddress === null && chosenZone === null) return;
  chosenZone = null;
  clearCellSelection();
  mapArea().querySelectorAll('.sel').forEach(element => element.classList.remove('sel'));
  mapArea().querySelectorAll('[aria-pressed=true]').forEach(element => element.setAttribute('aria-pressed', 'false'));
  renderCell();
  mapView.rendered();
};

pick = function (si) {
  const zone = [...new Set(allCells.map(c => c.zone))][si];
  if (!zone) return;
  chosenZone = chosenZone === zone ? null : zone;
  clearCellSelection();
  renderMap();
};

function renderStock() {
  const known = new Set(allCells.map(cell => cell.address));
  const product = catalog?.find(item => item.id === selectedProduct);
  const withStock = stock?.size;
  statusText(byId('stock-title'), product
    ? `Остатки · ${product.name}${withStock == null || stockError ? '' : ` (${withStock})`}`
    : 'Остатки товара');
  const status = !selectedProduct ? 'Выберите товар, чтобы увидеть его остатки.'
    : stockError ? (stockUpdated
      ? `Остатки устарели. Последнее обновление: ${updated(stockUpdated)}. ${stockError}`
      : `Количество неизвестно. ${stockError}`)
    : !stock ? 'Загружаем остатки…'
    : `${withStock ? 'Обновлено' : 'Нет доступных ячеек с остатком · обновлено'} ${updated(stockUpdated)}`;
  statusText(byId('stock-status'), status);
  renderControls(byId('stock-list'), [...(stock ?? [])]
    .sort(([a],[b]) => a.localeCompare(b, 'ru', {numeric:true}))
    .map(([address, quantity]) => {
      const amount = `${formatCount(quantity)} шт.${stockError ? ' · устарело' : ''}`;
      const label = `<span>${esc(address)}</span> <span class="numeric">${amount}</span>`;
      return `<li>${known.has(address)
        ? `<button type="button" data-act="stock-cell" data-address="${esc(address)}"
             data-focus-key="stock:${esc(address)}" aria-pressed="${chosenAddress === address}">${label}</button>`
        : `<div>${label}</div>`}</li>`;
    }).join(''));
}

function mapProductAmount(productId) {
  if (selectedProduct === productId && stock) {
    const total = [...stock.values()].reduce((sum, quantity) => sum + quantity, 0);
    return formatCount(total) + ' шт.' + (stockError ? ' · устарело' : '');
  }
  return catalogAmount(productId);
}

function resetStock(productId) {
  stockRequest++;
  selectedProduct = productId;
  stock = stockUpdated = null;
  stockError = '';
  mapChoice.refreshLabels();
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
  select.replaceChildren(new Option('', ''), ...items.map(item => {
    const option = new Option(item.name, item.id);
    if (item.search) option.dataset.search = item.search;
    return option;
  }));
  select.value = items.some(item => item.id === value) ? value : '';
  choice.refresh(emptyMessage);
}

function mountProductSearch(root, {prefix, page, id, label, amount, onChange}) {
  root.innerHTML = `<label class="fl" for="${id}">${label}</label>
    <div class="map-search-actions">
      <select id="${id}"></select>
      <div class="map-filter">
        <button class="btn ghost map-filter-toggle" type="button" id="${prefix}-filter-toggle" aria-expanded="false" aria-controls="${prefix}-filter-panel">
          <svg class="ic" aria-hidden="true" viewBox="0 0 24 24"><path d="M4 5h16M7 12h10m-7 7h4"/></svg>
          <span>Фильтры</span>
        </button>
        <div class="map-filter-panel" id="${prefix}-filter-panel" hidden>
          <strong>Категория</strong><div class="product-category-options"></div>
        </div>
      </div>
      <button class="btn ghost" type="button" data-product-clear hidden>Сбросить</button>
    </div>`;
  const select = byId(id);
  const filter = root.querySelector('.map-filter');
  const toggle = byId(prefix + '-filter-toggle');
  const panel = byId(prefix + '-filter-panel');
  const clear = root.querySelector('[data-product-clear]');
  let category = null;
  let visible = [];
  let loadedProducts = null;
  const choice = mountChoice(select, {
    searchable:true, placeholder:'Название товара или артикул', pageSize:8,
    onOpen:() => void load(),
    onVisible:ids => {
      visible = ids;
      if (S.active === page) requestProductAmounts(ids.length ? 250 : 0);
    },
    optionSuffix:amount,
  });

  function renderCategories() {
    const categories = [...new Set((catalog ?? []).map(categoryName))]
      .sort((a,b) => a.localeCompare(b,'ru'));
    const all = `<button type="button" data-product-category="" aria-pressed="${category === null}">Все категории</button>`;
    renderControls(panel.querySelector('.product-category-options'), all + categories.map(name =>
      `<button type="button" data-product-category="${esc(name)}" data-focus-key="category:${esc(name)}"
        aria-pressed="${name === category}">${esc(name)}</button>`).join('') +
      (catalog === null ? '<p class="mut">Загружаем категории…</p>' : ''));
    toggle.classList.toggle('is-filtered', category !== null);
    toggle.title = category ? 'Категория: ' + category : 'Фильтры товаров';
    toggle.setAttribute('aria-label', category ? 'Фильтры · ' + category : 'Фильтры товаров');
    toggle.querySelector('span').textContent = category ?? 'Фильтры';
  }

  function showFilter(open, restoreFocus = false) {
    panel.hidden = !open;
    toggle.setAttribute('aria-expanded', String(open));
    if (restoreFocus) toggle.focus();
  }

  function populate(products, message = '') {
    loadedProducts = products;
    if (category !== null && !products.some(item => categoryName(item) === category)) category = null;
    const filtered = category === null ? products : products.filter(item => categoryName(item) === category);
    const previous = select.value;
    populateChoice(select, choice, filtered, previous, message);
    if (select.value !== previous) select.dispatchEvent(new Event('change'));
    renderCategories();
  }

  async function load(force = false) {
    if (!connected) return;
    const currentSession = session;
    if (!catalog) choice.refresh('Загружаем товары…');
    try {
      const products = await loadCatalog(force);
      if (session === currentSession && products !== loadedProducts) {
        populate(products, 'В каталоге пока нет товаров');
      }
    } catch (error) {
      if (session === currentSession) {
        choice.refresh('Каталог недоступен. Закройте список и откройте его снова.');
        if (force) notifyError(error);
      }
    }
  }

  toggle.addEventListener('click', () => {
    const open = panel.hidden;
    showFilter(open);
    if (open) {
      renderCategories();
      void load().then(renderCategories);
    }
  });
  panel.addEventListener('click', event => {
    const option = event.target.closest('[data-product-category]');
    if (!option) return;
    category = option.dataset.productCategory || null;
    populate(catalog ?? []);
    showFilter(false, true);
  });
  document.addEventListener('pointerdown', event => {
    if (!panel.hidden && !filter.contains(event.target)) showFilter(false);
  });
  filter.addEventListener('keydown', event => {
    if (event.key === 'Escape' && !panel.hidden) {
      event.preventDefault();
      event.stopPropagation();
      showFilter(false, true);
    }
  });
  clear.addEventListener('click', () => {
    select.value = '';
    select.dispatchEvent(new Event('change'));
    choice.trigger.focus();
  });
  select.addEventListener('change', () => {
    clear.hidden = !select.value;
    onChange(select.value);
    if (page === 3 && S.active === 3) requestProductAmounts();
  });

  return {
    select, choice, load,
    get visible() { return visible; },
    closeFilter:() => showFilter(false),
    choose(productId) {
      if (![...select.options].some(option => option.value === productId)) {
        if (!catalog?.some(item => item.id === productId)) return;
        category = null;
        populate(catalog);
      }
      if (select.value !== productId) {
        select.value = productId;
        select.dispatchEvent(new Event('change'));
      }
    },
    reset() {
      category = null;
      visible = [];
      showFilter(false);
      populate([]);
    },
  };
}

function positiveStock(productId) {
  if (pendingStock.has(productId)) return pendingStock.get(productId);
  const request = callHost('stock', {productId}).then(positions =>
    positions.reduce((result, {address, quantity}) => {
      if (quantity > 0) result.set(address, (result.get(address) ?? 0) + quantity);
      return result;
    }, new Map())
  ).finally(() => {
    if (pendingStock.get(productId) === request) pendingStock.delete(productId);
  });
  pendingStock.set(productId, request);
  return request;
}

async function refreshStock(productId) {
  const request = ++stockRequest;
  const currentSession = session;
  try {
    const positions = await positiveStock(productId);
    if (request !== stockRequest || session !== currentSession || selectedProduct !== productId) return;
    stock = positions;
    rememberProductAmount(productId, positions);
    stockUpdated = new Date();
    stockError = '';
  } catch (error) {
    if (request !== stockRequest || session !== currentSession || selectedProduct !== productId) return;
    stockError = error.message;
  }
  mapChoice.refreshLabels();
  renderMap();
}

async function selectCellProduct(productId) {
  const address = chosenAddress;
  const previous = selectedProduct;
  await loadMapProducts();
  if (address !== chosenAddress || previous !== selectedProduct || !connected) return;
  chooseMapProduct(productId);
  byId('stock-details').open = true;
}

const orderStatus = order => order.status === 'active' ? (order.assignmentId || order.employeeId ? 'В работе' : 'Свободно') : ST[order.status][1];
const orderEmployee = order => order.employeeName || (order.status === 'active' ? 'Не назначен' : 'Не указан');
const taskNotice = document.createElement('p');
taskNotice.className = 'dashnotice';
taskNotice.setAttribute('role','status');
byId('ordTabs').before(taskNotice);
const taskColumnNames = {type:'Операция', product:'Товар', from:'Откуда', to:'Куда'};
const taskSelections = {type:new Set(), from:new Set(), to:new Set()};
const taskSortOptions = [['', 'Без сортировки'], ['asc', 'По возрастанию (А–Я)'], ['desc', 'По убыванию (Я–А)']];
const taskCollator = new Intl.Collator('ru', {numeric:true, sensitivity:'base'});
let taskSort = '';
let taskFilterColumn = null;
const taskColumn = key => `<button class="task-column" type="button" data-task-column="${key}"
    aria-expanded="false" aria-controls="task-column-filter">${taskColumnNames[key]}<span aria-hidden="true">⌄</span></button>`;
orderHead.innerHTML = `<span>Номер</span>${taskColumn('type')}${taskColumn('product')}
  <span class="numeric">План, шт.</span>${taskColumn('from')}${taskColumn('to')}
  <span class="numeric">Факт, шт.</span><span>Исполнитель</span><span>Статус</span>`;
const taskTable = document.createElement('div');
taskTable.className = 'task-table scroll';
taskTable.setAttribute('role', 'group');
taskTable.setAttribute('aria-label', 'Список заданий');
orderHead.before(taskTable);
const orderList = byId('ordList');
orderList.classList.remove('scroll');
taskTable.append(orderHead, orderList);
const taskFilterPanel = document.createElement('div');
taskFilterPanel.id = 'task-column-filter';
taskFilterPanel.className = 'task-column-filter scroll';
taskFilterPanel.setAttribute('role', 'group');
taskFilterPanel.hidden = true;
document.body.append(taskFilterPanel);

function syncTaskColumnButtons() {
  for (const button of orderHead.querySelectorAll('[data-task-column]')) {
    const key = button.dataset.taskColumn;
    const count = taskSelections[key]?.size ?? 0;
    const sort = key === 'product' ? taskSort : '';
    button.setAttribute('aria-expanded', String(key === taskFilterColumn));
    button.classList.toggle('is-filtered', Boolean(count || sort));
    button.lastElementChild.textContent = count || {asc:'↑', desc:'↓'}[sort] || '⌄';
    const state = count ? `выбрано ${count}` : sort ? taskSortOptions.find(([value]) => value === sort)[1] : '';
    button.setAttribute('aria-label', [taskColumnNames[key], state].filter(Boolean).join(', '));
  }
}

function renderTaskFilter() {
  const key = taskFilterColumn;
  const selection = taskSelections[key];
  const values = key === 'type' ? ['Размещение', 'Перемещение', 'Отбор']
    : key === 'product' ? [] : ['', ...new Set([
      ...allCells.map(cell => cell.address),
      ...D.orders.map(order => order[key]).filter(Boolean),
      ...[...selection].filter(Boolean),
    ])].sort((a,b) => taskCollator.compare(a,b));
  const options = selection ? values.map(value => [value, value || 'Без ячейки']) : taskSortOptions;
  renderControls(taskFilterPanel, `<div class="task-filter-head">
    <strong>${taskColumnNames[key]}</strong>
    ${selection ? '<button type="button" class="task-filter-reset" data-focus-key="reset">Сбросить</button>' : ''}
    </div>${options.map(([value, label]) => `<label class="task-filter-option">
      <input type="${selection ? 'checkbox' : 'radio'}" name="task-column-option" value="${esc(value)}"
        data-focus-key="option:${esc(value)}" ${(selection ? selection.has(value) : taskSort === value) ? 'checked' : ''}>
      <span>${esc(label)}</span>
    </label>`).join('')}`);
}

function closeTaskFilter(returnFocus = false) {
  if (!taskFilterColumn) return;
  const button = orderHead.querySelector(`[data-task-column="${taskFilterColumn}"]`);
  taskFilterColumn = null;
  taskFilterPanel.hidden = true;
  syncTaskColumnButtons();
  if (returnFocus) button.focus({preventScroll:true});
}

orderHead.addEventListener('click', event => {
  const button = event.target.closest('[data-task-column]');
  if (!button) return;
  const key = button.dataset.taskColumn;
  if (taskFilterColumn === key) {
    closeTaskFilter(true);
    return;
  }
  taskFilterColumn = key;
  taskFilterPanel.hidden = false;
  taskFilterPanel.setAttribute('aria-label', taskColumnNames[key]);
  renderTaskFilter();
  syncTaskColumnButtons();
  const rect = button.getBoundingClientRect();
  const heightBelow = window.innerHeight - rect.bottom;
  const opensAbove = heightBelow < 180 && rect.top > heightBelow;
  const margin = 8;
  taskFilterPanel.style.left = `${Math.max(margin, Math.min(rect.left, window.innerWidth - taskFilterPanel.offsetWidth - margin))}px`;
  taskFilterPanel.style.maxHeight = `${Math.min(290, (opensAbove ? rect.top : heightBelow) - 2 * margin)}px`;
  taskFilterPanel.style.top = opensAbove ? 'auto' : `${rect.bottom + margin}px`;
  taskFilterPanel.style.bottom = opensAbove ? `${window.innerHeight - rect.top + margin}px` : 'auto';
  taskFilterPanel.scrollTop = 0;
  (taskFilterPanel.querySelector('input:checked') || taskFilterPanel.querySelector('input'))?.focus({preventScroll:true});
});

taskFilterPanel.addEventListener('change', ({target:input}) => {
  const selection = taskSelections[taskFilterColumn];
  if (selection) {
    if (input.checked) selection.add(input.value);
    else selection.delete(input.value);
  } else {
    taskSort = input.value;
  }
  renderOrders();
});
taskFilterPanel.addEventListener('click', event => {
  if (!event.target.closest('.task-filter-reset')) return;
  taskSelections[taskFilterColumn].clear();
  renderOrders();
});
document.addEventListener('pointerdown', event => {
  if (!taskFilterPanel.contains(event.target) && !event.target.closest('[data-task-column]')) closeTaskFilter();
});
document.addEventListener('keydown', event => {
  if (taskFilterColumn && event.key === 'Escape') {
    event.preventDefault();
    closeTaskFilter(true);
  }
});
taskTable.addEventListener('scroll', () => closeTaskFilter());
window.addEventListener('resize', () => closeTaskFilter());

renderOrders = function () {
  const filters = [['active','Активные'], ['done','Выполненные']];
  renderControls(byId('ordTabs'), filters.map(([key,label]) =>
    `<button class="tab ${S.ordTab === key ? 'on' : ''}" data-act="ord-tab" data-v="${key}" data-focus-key="tab:${key}" aria-pressed="${S.ordTab === key}">${label} (${D.orders.filter(o => o.status === key).length})</button>`
  ).join(''));
  statusText(taskNotice, submissionNotice);
  byId('ordSub').textContent = taskError || (S.ordTab === 'done' ? 'Выполненные задания 1С' : 'Активные задания 1С');
  syncTaskColumnButtons();
  if (taskFilterColumn) renderTaskFilter();
  const inTab = D.orders.filter(o => o.status === S.ordTab);
  const orders = inTab.filter(order => Object.entries(taskSelections).every(([key, selection]) =>
    !selection.size || selection.has(order[key] ?? '')));
  if (taskSort) {
    orders.sort((a,b) => taskCollator.compare(a.product, b.product) * (taskSort === 'asc' ? 1 : -1));
  } else if (S.ordTab === 'active') {
    orders.sort((a,b) => Number(Boolean(b.urgent)) - Number(Boolean(a.urgent)));
  }
  renderControls(byId('ordList'), orders.length ? orders.map(o =>
    `<button type="button" class="row live-order-row" data-act="ord-open" data-id="${esc(o.id)}" data-focus-key="order:${esc(o.id)}">
      <span class="task-number" title="${esc(o.id)}">${esc(taskNumber(o.id))}</span><span class="b">${esc(o.type)}</span>
      <span>${esc(o.product)}</span><span class="numeric">${formatCount(o.qty)}</span>
      <span class="mut">${esc(o.from || '—')}</span><span class="mut">${esc(o.to || '—')}</span>
      <span class="numeric">${o.actual == null ? '—' : formatCount(o.actual)}</span>
      <span class="order-employee ${o.employeeId ? '' : 'mut'}">${esc(orderEmployee(o))}</span>
      <span class="task-status"><i class="badge ${ST[o.status][0]}">${orderStatus(o)}</i>${o.urgent ? urgentBadge : ''}</span>
    </button>`
  ).join('') : `<div class="empty">${inTab.length ? 'По выбранным фильтрам заданий нет' : 'Заданий в этой категории нет'}</div>`);
};
const urgentBadge = '<i class="badge task-urgent-badge">Срочно</i>';

function formatTaskDuration(startedAt, completedAt) {
  const started = Date.parse(startedAt);
  const completed = Date.parse(completedAt);
  if (!Number.isFinite(started) || !Number.isFinite(completed) || completed < started) return null;
  const seconds = Math.floor((completed - started) / 1000);
  const hours = Math.floor(seconds / 3600);
  const minutes = Math.floor(seconds / 60) % 60;
  return [hours ? hours + ' ч' : '', minutes ? minutes + ' мин' : '',
    seconds % 60 || !hours && !minutes ? seconds % 60 + ' с' : ''].filter(Boolean).join(' ');
}
openOrder = function (id) {
  const o = D.orders.find(order => order.id === id);
  if (!o) { closeOrder(); return; }
  S.selOrder = id;
  const modal = byId('ordModal');
  const opening = !modal.classList.contains('show');
  const operation = o.status === 'done' && dashboard.operations?.find(item => item.taskId === o.id);
  const completed = operation && Number.isFinite(Date.parse(operation.completedAt))
    ? dateTime.format(new Date(operation.completedAt))
    : dashboard.errors.has('operations') ? 'Журнал недоступен'
    : dashboard.operations == null ? 'Загружаем время…' : 'В журнале время не найдено';
  const started = Number.isFinite(Date.parse(o.startedAt)) ? dateTime.format(new Date(o.startedAt)) : null;
  const duration = formatTaskDuration(o.startedAt, operation?.completedAt);
  const durationText = duration ?? (o.startedAt ? 'Время выполнения недоступно' : 'Время начала не зафиксировано');
  renderControls(modal, `<div class="modal" role="dialog" aria-modal="true" aria-label="Складское задание">
    <div class="mhead"><div><h3>Задание ${esc(taskNumber(o.id))}</h3>
      <span class="task-card-status"><span class="badge ${ST[o.status][0]}">${orderStatus(o)}</span>${o.urgent ? urgentBadge : ''}</span></div>
    <button class="xbtn" data-act="om-close" data-focus-key="order-close-icon" aria-label="Закрыть">${ic('x')}</button></div>
    <div class="grid2">
      <div><label class="fl">Операция</label>${esc(o.type)}</div><div><label class="fl">Товар</label>${esc(o.product)}</div>
      <div><label class="fl">План</label>${formatCount(o.qty)} шт.</div><div><label class="fl">Факт</label>${o.actual == null ? '—' : formatCount(o.actual) + ' шт.'}</div>
      <div><label class="fl">Откуда</label>${esc(o.from || '—')}</div><div><label class="fl">Куда</label>${esc(o.to || '—')}</div>
      <div><label class="fl">Исполнитель</label>${esc(orderEmployee(o))}</div>
      <div><label class="fl">ID исполнителя</label><code class="employee-id">${esc(o.employeeId || '—')}</code></div>
      ${started ? `<div><label class="fl">Взято в работу</label>${esc(started)}</div>` : ''}
      ${o.status === 'done' ? `<div><label class="fl">Выполнено</label>${esc(completed)}</div>
        <div><label class="fl">Выполнено за</label>${esc(durationText)}</div>` : ''}
    </div><div class="task-id"><span class="fl">Полный номер</span><div><code>${esc(o.id)}</code>
      <button class="btn ghost" type="button" data-act="copy-task-id" data-focus-key="copy-task-id">Копировать</button></div></div></div>`);
  modal.classList.add('show');
  if (opening) {
    modal.querySelector('button').focus();
    if (o.status === 'done') refresh(false, true);
  }

};

const orderField = (id, label, element) => `<div class="task-field" data-field="${id}"><label for="${id}" class="fl">${label}</label>${element}
  <p class="field-error" id="${id}-error" hidden></p></div>`;
orderFields.classList.add('task-fields');
orderFields.innerHTML = [
  orderField('live-type', 'Операция', '<select id="live-type" class="inp"><option value="PUTAWAY">Размещение</option><option value="MOVE">Перемещение</option><option value="PICK">Отбор</option></select>'),
  orderField('live-order-product', 'Товар', '<select id="live-order-product" class="inp"></select>'),
  orderField('live-from', 'Откуда', '<select id="live-from" class="inp"></select>'),
  orderField('live-to', 'Куда', '<select id="live-to" class="inp"></select>'),
  orderField('live-qty', 'Количество, шт.', '<input id="live-qty" class="inp" type="number" min="1" max="999999999" step="1" placeholder="Введите количество">'),
  `<div class="task-draft-actions">
    <button class="btn ghost" type="button" data-act="placement-task">Подобрать адрес</button>
    <label class="task-urgent-option"><input type="checkbox" id="live-urgent">Срочное задание</label>
  </div>`
].join('');
const urgentField = byId('live-urgent');
const typeChoice = mountChoice(byId('live-type'));
const productChoice = mountChoice(byId('live-order-product'), {
  searchable:true, placeholder:'Название товара или артикул', onOpen:() => void loadFormProducts(),
});
const fromChoice = mountChoice(byId('live-from'), {
  searchable:true, placeholder:'Адрес ячейки', normalize:normalizeAddress,
  onOpen:() => void refreshSourceChoices(undefined, true),
});
const toChoice = mountChoice(byId('live-to'), {searchable:true, placeholder:'Адрес ячейки', normalize:normalizeAddress});
const sourceStatus = document.createElement('p');
sourceStatus.id = 'source-stock-status';
sourceStatus.className = 'source-stock-status';
sourceStatus.setAttribute('role', 'status');
byId('live-from').parentElement.append(sourceStatus);
const taskFormTools = document.createElement('div');
taskFormTools.className = 'tabs task-tools';
taskFormTools.innerHTML = '<button class="btn ghost" type="button" data-act="voice-task">Заполнить голосом</button>';
orderFields.before(taskFormTools);
const placementButton = orderFields.querySelector('[data-act=placement-task]');
const adviceBox = document.createElement('div');
adviceBox.className = 'total placement-advice';
adviceBox.hidden = true;
adviceBox.setAttribute('aria-live', 'polite');
body(8).querySelector('.formactions').before(adviceBox);
const formNotice = document.createElement('p');
formNotice.className = 'dashnotice';
formNotice.setAttribute('role', 'status');
taskFormTools.before(formNotice);
const formBack = body(8).querySelector('.backlink');
const formCancel = body(8).querySelector('.formactions [data-act=ord-back]');
formCancel.dataset.act = 'discard-task';
formCancel.parentElement.prepend(formCancel);
const voiceDialog = document.createElement('div');
voiceDialog.className = 'modal-wrap';
voiceDialog.innerHTML = `<div class="modal" role="dialog" aria-modal="true" aria-labelledby="voice-title">
  <div class="mhead"><h3 id="voice-title">Голосовой ввод</h3><button class="xbtn" data-act="close-voice" aria-label="Закрыть">${ic('x')}</button></div>
  <label class="fl" for="voice-command">Команда</label>
  <textarea class="inp" id="voice-command" aria-describedby="voice-help"></textarea>
  <p class="voice-help" id="voice-help">${isMacOS
    ? 'Включите «Диктовку» в настройках клавиатуры macOS и нажмите её сочетание клавиш в поле. Команду можно ввести вручную.'
    : 'Нажмите Win + H и продиктуйте команду. Можно ввести её вручную.'}<br>
    Пример: «Разместить десять коробок упаковочных в А один один».</p>
  <p class="dashnotice" id="voice-error" role="status"></p>
  <div id="voice-matches" class="voice-matches" hidden>
    <p id="voice-matches-label">Выберите товар</p>
    <ul class="scroll" aria-labelledby="voice-matches-label"></ul>
  </div>
  <div class="mfoot"><button class="btn" data-act="apply-voice">Заполнить форму</button><button class="btn ghost" data-act="close-voice">Отмена</button></div>
</div>`;
body(8).append(voiceDialog);
let suggestion = null;
let adviceRevision = 0;
let readingVoice = false;
let voiceRevision = 0;
let voiceMatches = [];
let draftDirty = false;
let formOrigin = 5;
let preferredTaskProduct = '';
let formCell = '';
let formProductsSource = null;
let formProductsLoaded = false;
let formProductsRequest = null;
let formProductOptionsKey = '';
let sourceItems = new Map();
let sourceHints = null;
let formProductMessage = '';
let sourceOptionsKey = '';
let destinationOptionsKey = '';
const formTriggers = {
  'live-order-product': productChoice.trigger,
  'live-qty': byId('live-qty'),
  'live-from': fromChoice.trigger,
  'live-to': toChoice.trigger
};

function setFieldError(id, message = '') {
  const field = formTriggers[id];
  const error = byId(id + '-error');
  error.textContent = message;
  error.hidden = !message;
  if (message) field.setAttribute('aria-invalid', 'true');
  else field.removeAttribute('aria-invalid');
  const descriptions = [message && error.id, id === 'live-from' && sourceStatus.id].filter(Boolean);
  if (descriptions.length) field.setAttribute('aria-describedby', descriptions.join(' '));
  else field.removeAttribute('aria-describedby');
}

function discardTaskDraft() {
  draftDirty = false;
  urgentField.checked = false;
  for (const id of Object.keys(formTriggers)) setFieldError(id);
}

function validateTask({productId, quantity, from, to}) {
  const available = sourceAvailability(from);
  const errors = {
    'live-order-product': productId ? '' : 'Выберите товар.',
    'live-qty': !Number.isInteger(quantity) || quantity < 1 || quantity > 999999999
      ? 'Укажите целое количество от 1 до 999 999 999.'
      : available > 0 && quantity > available
        ? `В ячейке ${from} доступно ${formatCount(available)} шт. Уменьшите количество.` : '',
    'live-from': from === '' ? 'Выберите ячейку источника.'
      : available === 0 ? 'Выберите ячейку с остатком этого товара.' : '',
    'live-to': to === '' ? 'Выберите ячейку назначения.' : from && from === to ? 'Выберите другую ячейку назначения.' : ''
  };
  for (const [id, message] of Object.entries(errors)) setFieldError(id, message);
  const first = Object.keys(errors).find(id => errors[id]);
  if (first) formTriggers[first].focus();
  return !first;
}

for (const [id, trigger] of Object.entries(formTriggers)) {
  byId(id).addEventListener('change', () => {
    draftDirty = true;
    setFieldError(id);
    if (id === 'live-from') setFieldError('live-to');
  });
  trigger.addEventListener('input', () => {
    if (id === 'live-qty') draftDirty = true;
    setFieldError(id);
  });
}
urgentField.addEventListener('change', () => { draftDirty = true; });

function renderSourceStatus() {
  const address = formSource();
  const available = sourceAvailability(address);
  statusText(sourceStatus, available != null ? `В ячейке доступно ${formatCount(available)} шт.`
    : address ? formProductMessage : 'Выберите исходную ячейку.');
}

function formSource() {
  return byId('live-type').value === 'PUTAWAY' ? '' : byId('live-from').value;
}

function sourceAvailability(address) {
  const productId = byId('live-order-product').value;
  if (address && productId && formProductsLoaded && address === formProductsSource) {
    return sourceItems.get(productId)?.quantity ?? 0;
  }
}

function syncDestinationChoices(value = byId('live-to').value) {
  const to = byId('live-to');
  const source = byId('live-type').value === 'MOVE' ? byId('live-from').value : '';
  const cells = allCells.filter(cell => cell.address !== source)
    .map(cell => ({id:cell.address, name:cell.address}));
  const key = JSON.stringify(cells);
  if (key !== destinationOptionsKey) {
    destinationOptionsKey = key;
    populateChoice(to, toChoice, cells, value, 'Нет доступных ячеек назначения.');
  } else if (value !== to.value) {
    to.value = value;
    if (to.selectedIndex < 0) to.value = '';
    toChoice.sync();
  }
}

function syncSourceChoices(address) {
  const from = byId('live-from');
  const product = byId('live-order-product').value;
  const hints = sourceHints?.productId === product ? sourceHints.positions : null;
  const cells = byId('live-type').value === 'PUTAWAY' ? [] : allCells.map(cell => ({
    id:cell.address, occupied:cell.occupied,
    quantity:cell.address === address ? sourceAvailability(address) ?? hints?.get(address) : hints?.get(cell.address),
  })).sort((a,b) => Number(Boolean(b.quantity)) - Number(Boolean(a.quantity)) || Number(b.occupied) - Number(a.occupied))
    .map(cell => ({id:cell.id, search:cell.id,
      name:cell.quantity ? `${cell.id} · ${formatCount(cell.quantity)} шт.` : cell.id}));
  const key = JSON.stringify(cells);
  if (key !== sourceOptionsKey) {
    sourceOptionsKey = key;
    populateChoice(from, fromChoice, cells, address, 'Нет доступных ячеек.');
  } else if (address !== from.value) {
    from.value = cells.some(cell => cell.id === address) ? address : '';
    fromChoice.sync();
  }
  syncDestinationChoices();
  renderSourceStatus();
}

async function refreshSourceChoices(preferred, reload = false) {
  const currentSession = session;
  const requiresSource = byId('live-type').value !== 'PUTAWAY';
  const address = requiresSource ? (preferred ?? (formSource() || formCell)) : '';
  syncSourceChoices(address);
  await loadFormProducts(reload && Boolean(formSource()));
  const productId = byId('live-order-product').value;
  if (currentSession !== session || S.active !== 8 || !requiresSource || formSource() || !productId ||
      byId('live-type').value === 'PUTAWAY' ||
      (!reload && sourceHints?.productId === productId)) return;
  try {
    const positions = await positiveStock(productId);
    if (currentSession !== session || S.active !== 8 || formSource() ||
        productId !== byId('live-order-product').value || byId('live-type').value === 'PUTAWAY') return;
    sourceHints = {productId, positions};
    syncSourceChoices('');
  } catch (_) {
    // The operator can still choose an address from the warehouse map.
  }
}

function resetAdvice() {
  adviceRevision++;
  suggestion = null;
  adviceBox.hidden = true;
}

const updateAddressFields = () => {
  const type = byId('live-type').value;
  orderFields.dataset.type = type;
  byId('live-from').parentElement.hidden = type === 'PUTAWAY';
  byId('live-to').parentElement.hidden = type === 'PICK';
  placementButton.hidden = type === 'PICK';
  for (const id of ['live-from', 'live-to']) setFieldError(id);
  resetAdvice();
};
byId('live-type').addEventListener('change', () => {
  draftDirty = true;
  updateAddressFields();
  void refreshSourceChoices();
  const destination = byId('live-to').value;
  syncDestinationChoices(destination || (byId('live-type').value === 'PUTAWAY' ? formCell : ''));
});
byId('live-order-product').addEventListener('change', () => {
  preferredTaskProduct = byId('live-order-product').value;
  setFieldError('live-qty');
  resetAdvice();
  void refreshSourceChoices();
});
byId('live-from').addEventListener('change', () => {
  resetAdvice();
  setFieldError('live-qty');
  void refreshSourceChoices();
});
byId('live-to').addEventListener('change', resetAdvice);
byId('live-qty').addEventListener('input', resetAdvice);
updateAddressFields();

function hideVoice() {
  if (voiceDialog.classList.contains('show') && S.active === 8) {
    taskFormTools.querySelector('[data-act=voice-task]').focus();
  }
  voiceRevision++;
  voiceDialog.classList.remove('show');
  byId('voice-error').textContent = '';
  showVoiceMatches([]);
}
function showVoice() {
  byId('voice-command').value = '';
  voiceDialog.classList.add('show');
  byId('voice-command').focus();
}
handleDialogKeys(voiceDialog, hideVoice);
byId('voice-command').addEventListener('input', () => {
  voiceRevision++;
  byId('voice-error').textContent = '';
  showVoiceMatches([]);
});
voiceDialog.addEventListener('keydown', event => {
  if (event.key === 'Enter' && event.ctrlKey) {
    event.preventDefault();
    void applyVoice();
  }
});
voiceDialog.addEventListener('click', event => {
  if (event.target === voiceDialog) hideVoice();
});

function showVoiceMatches(matches) {
  voiceMatches = matches;
  const panel = byId('voice-matches');
  panel.hidden = !matches.length;
  const list = panel.querySelector('ul');
  list.innerHTML = matches.map((item, index) => {
    const sameName = matches.some(other => other !== item && other.name === item.name);
    const detail = sameName ? item.barcode || item.category : item.category;
    return `<li><button type="button" class="btn ghost" data-act="choose-voice-product" data-index="${index}">
      <span>${esc(item.name)}</span>${detail ? `<small>${esc(detail)}</small>` : ''}
    </button></li>`;
  }).join('');
}

async function runVoiceRequest(work) {
  if (readingVoice) return;
  const revision = voiceRevision;
  const isCurrent = () => revision === voiceRevision && S.active === 8;
  readingVoice = true;
  const apply = voiceDialog.querySelector('[data-act=apply-voice]');
  apply.disabled = true;
  byId('voice-error').textContent = '';
  try {
    await work(isCurrent);
  } catch (error) {
    if (isCurrent()) byId('voice-error').textContent = error.message;
  } finally {
    readingVoice = false;
    apply.disabled = false;
  }
}

function applyVoice() {
  const text = byId('voice-command').value.trim();
  if (!text) {
    byId('voice-error').textContent = 'Произнесите или введите команду.';
    return;
  }
  return runVoiceRequest(async isCurrent => {
    const matches = await callHost('voiceTask', {text, source:formSource() || formCell});
    if (!isCurrent()) return;
    if (matches.length === 1) {
      await fillVoiceDraft(matches[0], isCurrent);
    } else {
      showVoiceMatches(matches);
      byId('voice-matches').querySelector('button')?.focus();
    }
  });
}

async function fillVoiceDraft(draft, isCurrent) {
  const address = draft.type === 'PUTAWAY' ? '' : draft.from || formCell;
  const items = await readFormProducts(address);
  if (!isCurrent()) return;
  byId('live-type').value = draft.type;
  byId('live-qty').value = draft.quantity ?? '';
  updateAddressFields();
  for (const id of Object.keys(formTriggers)) setFieldError(id);
  syncSourceChoices(address);
  formProductsRequest = null;
  preferredTaskProduct = draft.productId;
  applyFormProducts(address, items);
  syncDestinationChoices(draft.to ?? '');
  syncTaskChoices();
  if (!byId('live-order-product').value) {
    setFieldError('live-order-product', address
      ? `В ячейке ${address} нет товара «${draft.name}». Проверьте ячейку или выберите товар из списка.`
      : 'Товар больше недоступен в каталоге.');
  }
  draftDirty = true;
  hideVoice();
  if (draft.quantity == null && byId('live-order-product').value) {
    byId('live-qty').focus({preventScroll:true});
  }
  toast(draft.quantity == null ? 'Укажите количество перед созданием задания.'
    : 'Проверьте заполненные поля перед созданием задания.');
}

async function requestPlacement() {
  if (placementButton.hidden || placementButton.disabled) return;
  const from = byId('live-type').value === 'MOVE' ? byId('live-from').value : null;
  const productId = byId('live-order-product').value;
  const quantity = byId('live-qty').valueAsNumber;
  if (!validateTask({productId, quantity, from})) return;
  const revision = ++adviceRevision;
  placementButton.disabled = true;
  suggestion = null;
  adviceBox.hidden = false;
  adviceBox.textContent = 'Подбираем адрес по остаткам и открытым заданиям…';
  try {
    const result = await callHost('placement', {productId, quantity, from});
    if (revision !== adviceRevision) return;
    if (!result) {
      adviceBox.textContent = from
        ? 'Партия целиком не помещается ни в одну другую ячейку.'
        : 'Партия целиком не помещается ни в одну ячейку.';
      return;
    }
    suggestion = result.address;
    adviceBox.innerHTML = `<div><b>${esc(result.address)}</b><br>
      ${esc(result.basis)}<br>${esc(result.reason)}<br>Посещений по модели: ${result.visits} · невыполненных заданий: ${result.missed}</div>
      <button class="btn ghost" type="button" data-act="apply-placement">Выбрать</button>`;
  } catch (error) {
    if (revision === adviceRevision) {
      adviceBox.textContent = error.message;
      if (error.code === 'SOURCE_INSUFFICIENT_STOCK') setFieldError('live-qty', error.message);
    }
  } finally {
    placementButton.disabled = false;
  }
}

function syncTaskChoices() {
  for (const choice of [typeChoice, productChoice, fromChoice, toChoice]) choice.sync();
}

function resetFormProductScope(productId = '') {
  preferredTaskProduct = productId;
  formProductsSource = null;
  formProductsLoaded = false;
  formProductsRequest = null;
  sourceItems = new Map();
  sourceHints = null;
}

async function readFormProducts(address) {
  if (!address) return loadCatalog();
  const rows = await callHost('cell', {address});
  const products = new Map();
  for (const {productId, name, quantity} of rows) {
    if (quantity <= 0) continue;
    const total = (products.get(productId)?.quantity ?? 0) + quantity;
    products.set(productId, {id:productId, name, quantity:total});
  }
  return [...products.values()].sort((a,b) => a.name.localeCompare(b.name, 'ru'));
}

function showFormProducts(items, message) {
  const product = byId('live-order-product');
  const previous = product.value;
  const key = JSON.stringify([items.map(({id, name}) => [id, name]), message]);
  // Keep the search text and keyboard focus when a background read changes nothing.
  if (key !== formProductOptionsKey) {
    formProductOptionsKey = key;
    populateChoice(product, productChoice, items, preferredTaskProduct, message);
  } else if (items.some(item => item.id === preferredTaskProduct) && product.value !== preferredTaskProduct) {
    product.value = preferredTaskProduct;
    productChoice.sync();
  }
  if (previous !== product.value) resetAdvice();
  formProductMessage = message;
  orderSubmit.disabled = submitting || !items.length;
  renderSourceStatus();
}

function applyFormProducts(address, items) {
  const previousQuantity = sourceAvailability(address);
  formProductsSource = address;
  formProductsLoaded = true;
  sourceItems = new Map(address ? items.map(item => [item.id, item]) : []);
  showFormProducts(items, address
    ? items.length ? '' : 'В этой ячейке нет товаров.'
    : 'В каталоге пока нет товаров.');
  preferredTaskProduct = byId('live-order-product').value;
  if (previousQuantity !== sourceAvailability(address)) resetAdvice();
  syncSourceChoices(address);
}

function loadFormProducts(reload = false) {
  if (!connected) return;
  const address = formSource();
  if (formProductsSource !== address) {
    formProductsSource = address;
    formProductsLoaded = false;
    sourceItems = new Map();
    showFormProducts([], address ? 'Загружаем товары из ячейки…' : 'Загружаем каталог…');
  }
  if (formProductsRequest?.address === address) return formProductsRequest.result;
  if (formProductsLoaded && !reload) return;
  const request = {address, result:null};
  const currentSession = session;
  formProductsRequest = request;
  const isCurrent = () => formProductsRequest === request && session === currentSession && formSource() === address;
  request.result = readFormProducts(address).then(items => {
    if (isCurrent()) applyFormProducts(address, items);
  }).catch(error => {
    if (!isCurrent()) return;
    formProductsLoaded = false;
    sourceItems = new Map();
    resetAdvice();
    showFormProducts([], address ? `Не удалось загрузить содержимое ячейки. ${error.message}` : 'Каталог недоступен.');
  }).finally(() => {
    if (formProductsRequest === request) formProductsRequest = null;
  });
  return request.result;
}

function openForm(address) {
  hideVoice();
  if (draftDirty) {
    formNotice.textContent = 'Восстановлен черновик задания.';
    if (address) {
      formCell = address;
      setFormOrigin(S.active);
      if (byId('live-type').value === 'PUTAWAY') syncDestinationChoices(address);
      else void refreshSourceChoices(address);
      resetAdvice();
    }
    go(8);
    return;
  }
  setFormOrigin(S.active);
  formCell = address ?? '';
  resetFormProductScope(address ? selectedProduct : '');
  formNotice.textContent = '';
  discardTaskDraft();
  byId('live-type').value = 'PUTAWAY';
  syncDestinationChoices(formCell);
  byId('live-qty').value = '';
  syncTaskChoices();
  updateAddressFields();
  go(8);
  typeChoice.trigger.focus();
  void refreshSourceChoices();
}

function setFormOrigin(origin) {
  formOrigin = origin;
  formBack.innerHTML = `${ic('back')}${{
    3: 'К дашборду', 5: 'К заданиям', 7: 'К карте'
  }[origin] ?? 'К заданиям'}`;
}

createOrder = async function () {
  if (submitting || orderSubmit.disabled) return;
  const type = byId('live-type').value;
  const productId = byId('live-order-product').value;
  const quantity = byId('live-qty').valueAsNumber;
  const from = type === 'PUTAWAY' ? null : byId('live-from').value;
  const to = type === 'PICK' ? null : byId('live-to').value;
  if (!validateTask({productId, quantity, from, to})) return;
  submitting = orderSubmit.disabled = true;
  orderFields.inert = taskFormTools.inert = true;
  orderSubmit.textContent = 'Создаём задание…';
  const currentSession = session;
  const urgent = urgentField.checked;
  try {
    submissionNotice = '';
    const task = await callHost('createTask', {type, productId, quantity, from, to, urgent});
    if (currentSession !== session) return;
    D.orders = [task, ...D.orders.filter(o => o.id !== task.id)];
    dashboard.tasks = D.orders;
    S.ordTab = 'active';
    discardTaskDraft();
    renderOrders();
    go(5);
    toast(`Задание ${task.id} создано`);
    void refresh(true);
  } catch (error) {
    if (currentSession !== session) return;
    orderFields.inert = false;
    if (['SOURCE_NO_STOCK', 'SOURCE_INSUFFICIENT_STOCK', 'SOURCE_STOCK_UNAVAILABLE'].includes(error.code)) {
      const field = error.code === 'SOURCE_INSUFFICIENT_STOCK' ? 'live-qty' : 'live-from';
      setFieldError(field, error.message);
      formTriggers[field].focus();
      void refreshSourceChoices(undefined, true);
    } else notifyError(error);
    if (error.uncertain) {
      discardTaskDraft();
      submissionNotice = error.message;
      renderOrders();
      go(5);
      void refresh(true);
    }
  } finally {
    submitting = false;
    orderSubmit.disabled = byId('live-order-product').options.length <= 1;
    orderSubmit.textContent = 'Создать задание';
    orderFields.inert = taskFormTools.inert = false;
  }
};

function syncRefreshButtons() {
  const updating = manualRefresh !== null;
  document.querySelectorAll('[data-act=refresh-live]').forEach(button => {
    button.disabled = updating;
    button.setAttribute('aria-busy', String(updating));
    statusText(button, updating ? 'Обновляем…' : 'Обновить');
  });
}

async function refreshManually() {
  if (!connected || manualRefresh) return;
  const token = {};
  manualRefresh = token;
  syncRefreshButtons();
  try {
    const work = [refresh()];
    if (S.active === 7) work.push(loadMapProducts(true));
    await Promise.allSettled(work);
  } finally {
    if (manualRefresh === token) {
      manualRefresh = null;
      syncRefreshButtons();
    }
  }
}

function refreshPart(key, load, afterMutation = false) {
  const pending = pendingRefreshes.get(key);
  if (pending) {
    pending.queued ||= afterMutation;
    return pending.completion;
  }
  const request = {queued:false};
  pendingRefreshes.set(key, request);
  request.completion = (async () => {
    try {
      await load(() => pendingRefreshes.get(key) === request && !request.queued);
    } finally {
      if (pendingRefreshes.get(key) === request) {
        pendingRefreshes.delete(key);
        if (request.queued) await refreshPart(key, load);
      }
    }
  })();
  return request.completion;
}

function refreshOperations() {
  return refreshPart('operations', async isCurrent => {
    try {
      const operations = await callHost('operations');
      if (!isCurrent()) return;
      dashboard.operations = operations;
      dashboard.updated.set('operations', Date.now());
      dashboard.errors.delete('operations');
    } catch (_) {
      if (!isCurrent()) return;
      dashboard.errors.set('operations', 'Журнал операций временно недоступен.');
    }
    if (S.active === 3) renderDashboard();
    if (S.active === 7 && mapView.heat) renderMap();
    else if (S.active === 7 && chosenAddress) renderCell();
    if (S.active === 5 && S.selOrder) openOrder(S.selOrder);
  });
}

async function refresh(afterMutation = false, forceJournal = false) {
  if (!connected || rollbackRunning) return;
  const page = S.active;
  const work = [];
  if (page === 3 || page === 7 || afterMutation) {
    work.push(refreshPart('cells', async isCurrent => {
      try {
        const cells = await callHost('cells');
        if (!isCurrent()) return;
        mapError = '';
        dashboard.errors.delete('cells');
        applyCells(cells);
      } catch (error) {
        if (!isCurrent()) return;
        mapError = `Не удалось обновить карту. ${error.message}`;
        dashboard.errors.set('cells', 'Схема склада временно недоступна.');
        renderMap();
        if (S.active === 3) renderDashboard();
      }
    }, afterMutation));
  }
  if (page === 3 || page === 5 || afterMutation) {
    work.push(refreshPart('tasks', async isCurrent => {
      try {
        const tasks = await callHost('tasks');
        if (!isCurrent()) return;
        taskError = '';
        D.orders = tasks;
        dashboard.tasks = tasks;
        dashboard.updated.set('tasks', Date.now());
        dashboard.errors.delete('tasks');
        if (S.selOrder) openOrder(S.selOrder);
      } catch (error) {
        if (!isCurrent()) return;
        taskError = error.message;
        dashboard.errors.set('tasks', 'Задания временно недоступны.');
      }
      renderOrders();
      if (S.active === 3) renderDashboard();
    }, afterMutation));
  }
  const completedCardOpen = page === 5 && D.orders.some(order =>
    order.id === S.selOrder && order.status === 'done');
  if (page === 3 || (page === 7 && (mapView.heat ||
      (chosenAddress && (dashboard.updated.get('operations') ?? 0) < Date.now() - 30_000))) ||
      (completedCardOpen && (forceJournal || (dashboard.updated.get('operations') ?? 0) < Date.now() - 15_000))) {
    work.push(refreshOperations());
  }
  if (page === 7) {
    work.push(refreshPart('mapDetails', async () => {
      await Promise.all([
        chosenAddress ? refreshCell(chosenAddress) : null,
        selectedProduct ? refreshStock(selectedProduct) : null,
      ]);
    }));
  }
  if (page === 8 && !readingVoice && !submitting) {
    work.push(refreshPart('taskSource', () => refreshSourceChoices(undefined, true)));
  }
  await Promise.allSettled(work);
}

const navigate = go;
go = function (id) {
  const previous = S.active;
  if (previous === 5 && id !== 5) closeTaskFilter();
  if (previous === 12 && id !== 12 && !rollbackRunning) resetRollbackForm();
  if (previous === 8 && id !== 8) {
    hideVoice();
    resetAdvice();
  }
  if (previous === 7 && id !== 7) {
    dismissMapSelection();
    mapSearch.closeFilter();
  }
  if (previous === 3 && id !== 3) dashboardSearch.closeFilter();
  if (id !== previous && [3, 7, 11].includes(previous)) {
    clearTimeout(catalogAmountTimer);
    catalogAmountTimer = null;
  }
  navigate(id);
  if (id !== previous && !submitting) refresh();
};

const catalogAmountCache = new Map();
const catalogAmountsInFlight = new Set();
const catalogStockConcurrency = 3;
let catalogAmountTimer = null;

function catalogAmount(productId) {
  const entry = catalogAmountCache.get(productId);
  if (!entry || entry.total == null) {
    return entry && !catalogAmountsInFlight.has(productId) ? 'Недоступно' : '—';
  }
  return formatCount(entry.total) + ' шт.' + (entry.failed ? ' · устарело' : '');
}

function syncProductCatalog() {
  catalogCanOpenMap = true;
  catalogRows = (catalog ?? []).map(item => ({...item, amount:catalogAmount(item.id)}));
  if (S.active === 11) renderProductCatalog();
}

function rememberProductAmount(productId, positions) {
  const total = [...positions.values()].reduce((sum, quantity) => sum + quantity, 0);
  catalogAmountCache.set(productId, {total, until:Date.now() + 60_000});
}

function loadVisibleProductAmounts() {
  if (!connected || catalogAmountTimer != null) return;
  const onMap = S.active === 7;
  const visible = onMap ? mapSearch.visible
    : S.active === 3 ? new Set([dashboardSearch.select.value, ...dashboardSearch.visible].filter(Boolean))
    : S.active === 11 ? visibleProducts().map(item => item.id) : [];
  const limit = onMap ? catalogStockConcurrency - 1 : catalogStockConcurrency;
  const currentSession = session;
  const now = Date.now();
  for (const id of visible) {
    if (catalogAmountsInFlight.size >= limit) break;
    const cached = catalogAmountCache.get(id);
    if (catalogAmountsInFlight.has(id) || (cached && cached.until > now)) continue;
    catalogAmountsInFlight.add(id);
    void positiveStock(id).then(positions => {
      if (session === currentSession) rememberProductAmount(id, positions);
    }).catch(() => {
      if (session !== currentSession) return;
      catalogAmountCache.set(id, {total:cached?.total, failed:true, until:Date.now() + 15_000});
    }).finally(() => {
      catalogAmountsInFlight.delete(id);
      if (S.active === 11) syncProductCatalog();
      if (S.active === 7) mapChoice.refreshLabels();
      if (S.active === 3) dashboardSearch.choice.refreshLabels();
      loadVisibleProductAmounts();
    });
  }
}

function requestProductAmounts(wait = 0) {
  clearTimeout(catalogAmountTimer);
  catalogAmountTimer = null;
  if (!wait) {
    loadVisibleProductAmounts();
    return;
  }
  catalogAmountTimer = setTimeout(() => {
    catalogAmountTimer = null;
    loadVisibleProductAmounts();
  }, wait);
}
requestCatalogAmounts = requestProductAmounts;

openCatalog = async function () {
  const currentSession = session;
  catalogMessage = catalog ? '' : 'Загружаем каталог…';
  syncProductCatalog();
  try {
    await loadCatalog();
    if (session !== currentSession) return;
    catalogMessage = '';
  } catch {
    if (session !== currentSession) return;
    catalogMessage = 'Каталог временно недоступен. Откройте раздел ещё раз.';
  }
  syncProductCatalog();
  requestCatalogAmounts();
};

async function showCatalogProduct(productId) {
  const currentSession = session;
  await loadMapProducts();
  if (session !== currentSession || S.active !== 11) return;
  go(7);
  chooseMapProduct(productId);
}

let barcodeRequest = 0;
async function lookupCatalogBarcode() {
  const field = byId('catalog-query');
  const code = field.value.trim();
  const request = ++barcodeRequest;
  const currentSession = session;
  const current = () => connected && session === currentSession && request === barcodeRequest &&
    S.active === 11 && field.value.trim() === code;
  catalogBarcodeMatch = null;
  if (!code) {
    catalogMessage = 'Введите штрихкод с этикетки.';
    renderProductCatalog();
    return;
  }
  catalogMessage = 'Ищем товар по штрихкоду…';
  renderProductCatalog();
  try {
    const product = await callHost('productByBarcode', {code});
    if (!current()) return;
    if (product) {
      if (!catalog?.some(item => item.id === product.id)) catalog = [...(catalog ?? []), product];
      catalogCategory = allCategory;
      catalogBarcodeMatch = product.id;
      catalogMessage = 'Товар найден по штрихкоду.';
      syncProductCatalog();
      requestCatalogAmounts();
    } else {
      catalogMessage = 'По этому штрихкоду товар не найден.';
      renderProductCatalog();
    }
  } catch (error) {
    if (!current()) return;
    catalogMessage = error.message || 'Поиск по штрихкоду недоступен.';
    renderProductCatalog();
  }
}
byId('catalog-query').addEventListener('keydown', event => {
  if (event.key === 'Enter' && /^\d+$/.test(event.currentTarget.value.trim())) {
    event.preventDefault();
    void lookupCatalogBarcode();
  }
});
byId('catalog-query').addEventListener('input', () => { barcodeRequest++; });

const guarded = new Set(['pick-wh','ord-add','ord-open','order-create','catalog-product','live-cell','live-cell-order']);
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
  if (rollbackRunning) {
    consume();
    return;
  }
  if (submitting && (nav || ['ord-back', 'discard-task', 'ord-add', 'order-create'].includes(action))) {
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
  } else if (action === 'ord-back' || action === 'discard-task') {
    consume();
    if (action === 'discard-task') discardTaskDraft();
    go(formOrigin);
  } else if (['voice-task', 'close-voice', 'apply-voice', 'choose-voice-product'].includes(action)) {
    consume();
    if (action === 'voice-task') showVoice();
    if (action === 'close-voice') hideVoice();
    if (action === 'apply-voice') void applyVoice();
    if (action === 'choose-voice-product') {
      const draft = voiceMatches[Number(target.dataset.index)];
      if (draft) void runVoiceRequest(isCurrent => fillVoiceDraft(draft, isCurrent));
    }
  } else if (action === 'placement-task' || action === 'apply-placement') {
    consume();
    if (action === 'placement-task') void requestPlacement();
    if (action === 'apply-placement' && suggestion) {
      const to = byId('live-to');
      to.value = suggestion;
      if (!to.value) {
        resetAdvice();
        formNotice.textContent = 'Рекомендованная ячейка больше недоступна на карте. Подберите адрес ещё раз.';
      } else {
        toChoice.sync();
        to.dispatchEvent(new Event('change'));
        formNotice.textContent = 'Адрес назначения заполнен.';
        toChoice.trigger.focus({preventScroll:true});
      }
    }
  } else if (action === 'ord-open') {
    consume();
    openOrder(target.dataset.id);
  } else if (action === 'copy-task-id') {
    consume();
    void callHost('copyTaskId', {taskId: S.selOrder})
      .then(() => toast('Номер задания скопирован.')).catch(notifyError);
  } else if (action === 'live-cell') {
    consume();
    if (chosenAddress === target.dataset.address) {
      dismissMapSelection();
    } else selectCell(target.dataset.address);
  } else if (action === 'cell-product') {
    consume();
    void selectCellProduct(target.dataset.product);
  } else if (action === 'stock-cell') {
    consume();
    selectCell(target.dataset.address, true);
  } else if (action === 'refresh-live') {
    consume();
    void refreshManually();
  } else if (action === 'catalog-product') {
    consume();
    void showCatalogProduct(target.dataset.product);
  }
}, true);

applyCells([]);
setInterval(() => void refresh(), 5000);
