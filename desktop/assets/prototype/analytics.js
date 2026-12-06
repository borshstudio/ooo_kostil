const analytics = id => document.getElementById('analytics-' + id);
const chartColors = ['var(--primary-strong)', 'var(--analytics-move)', 'var(--ok)'];
const dayMs = 86_400_000;
const hourMs = 3_600_000;

function reserveAddresses(cells) {
  // The documented organizer fixture has 20 positions in the first row of each zone.
  if (!cells || cells.length !== 40 || new Set(cells.map(c => c.address)).size !== 40 ||
      !cells.every(c => ['A','B'].includes(c.zone) && c.row === 1 && c.column >= 1 &&
        c.column <= 20 && c.address === `${c.zone}-1-${c.column}`)) return null;
  return new Set(cells.filter(c => c.column > 10).map(c => c.address));
}

function statLink(label, amount, section) {
  return `<button class="stat analytics-stat" type="button" data-act="analytics-section" data-section="${section}">
    <small>${esc(label)}</small><b>${amount == null ? '—' : formatCount(amount)}</b></button>`;
}

function showAnalytics(section) {
  analytics('period').value = section === 'today' ? 'today' : '7';
  analytics('zone').value = '';
  analytics('query').value = '';
  go(12);
  document.getElementById('analytics-' + (section === 'today' ? 'activity' : section))
    ?.scrollIntoView({block:'nearest'});
}

function mockAnalytics() {
  const cells = WHD.flatMap(warehouse => warehouse.sectors.flatMap(sector =>
    sector.cells.map(cell => ({zone:warehouse.name, address:warehouse.name + ' · ' + cell.code, occupied:cell.qty > 0, cell}))));
  const occupied = cells.filter(cell => cell.occupied);
  const operations = occupied.slice(0, 60).map(({address, cell}, index) => {
    const type = operationNames[index % 3];
    return {type, from:type === 'Размещение' ? null : address,
      to:type === 'Отбор' ? null : occupied[(index + 1) % occupied.length].address,
      product:cell.item, quantity:Math.min(cell.qty, index % 20 + 1),
      completedAt:new Date(Date.now() - index * 3 * hourMs).toISOString()};
  });
  const tasks = D.orders.map((task, index) => ({...task, type:operationNames[index % 3]}));
  return {cells, operations, tasks};
}

function aggregatePicks(operations, reserve) {
  const products = new Map(), cells = new Map(), reserveProducts = new Map();
  function add(map, key, quantity, name = key, productId) {
    const row = map.get(key) ?? {name, productId, picks:0, units:0};
    row.picks++;
    row.units += quantity;
    map.set(key,row);
  }
  for (const op of operations) {
    if (op.type !== 'Отбор' || !op.from || op.quantity <= 0) continue;
    add(products,op.productId || op.product,op.quantity,op.product,op.productId);
    add(cells,op.from,op.quantity);
    if (reserve?.has(op.from)) add(reserveProducts,op.productId || op.product,op.quantity,op.product,op.productId);
  }
  return {products, cells, reserveProducts};
}

function rankedRows(rows, field, empty, action) {
  const sorted = Array.from(rows).sort((a,b) => b[field] - a[field] || a.name.localeCompare(b.name, 'ru')).slice(0, 10);
  if (!sorted.length) return dashEmpty(empty);
  return `<ul class="analytics-list">${sorted.map(row => {
    const suffix = field === 'units' ? ' шт.' : '';
    const inner = `<span>${esc(row.name)}</span><b>${formatCount(row[field])}${suffix}</b>`;
    return action && !useMock
      ? `<li><button type="button" data-act="${action}" data-name="${esc(row.name)}"${row.productId ? ` data-product="${esc(row.productId)}"` : ''}>${inner}</button></li>`
      : `<li><div>${inner}</div></li>`;
  }).join('')}</ul>`;
}

function activityChart(operations, period, start, now) {
  const count = period === 1 ? 12 : period;
  const step = Math.max(1, (now - start + 1) / count);
  const bins = Array.from({length:count}, () => operationNames.map(() => 0));
  for (const op of operations) {
    const type = operationNames.indexOf(op.type);
    const index = Math.floor((Date.parse(op.completedAt) - start) / step);
    if (type >= 0 && index >= 0 && index < count) bins[index][type]++;
  }
  const max = Math.max(1, ...bins.map(bin => bin.reduce((a,b) => a+b,0)));
  const format = new Intl.DateTimeFormat('ru-RU', period === 1
    ? {hour:'2-digit', minute:'2-digit'} : {month:'short', day:'numeric'});
  return `<div class="analytics-chart-legend">${operationNames.map((name,index) =>
    `<span><i style="background:${chartColors[index]}"></i>${name}</span>`).join('')}</div>
    <div class="analytics-chart" style="--bins:${count}" role="list" aria-label="Количество операций по времени">
    ${bins.map((bin,index) => {
      const label = format.format(start + index * step);
      const detail = `${label} · ${operationNames.map((name,i) => name + ': ' + bin[i]).join(' · ')}`;
      return `<div class="analytics-bar" role="listitem" aria-label="${esc(detail)}" title="${esc(detail)}">
        <div class="analytics-track">${bin.map((value,i) =>
          `<i style="height:${100 * value / max}%;background:${chartColors[i]}"></i>`).join('')}</div>
        <small>${count < 13 || index % 5 === 0 || index === count-1 ? esc(label) : ''}</small>
      </div>`;
    }).join('')}</div>`;
}

function renderAnalytics() {
  const {cells, tasks, operations} = useMock ? mockAnalytics() : dashboard;
  const zones = new Map();
  const addressZones = new Map();
  for (const cell of cells ?? []) {
    const zone = zones.get(cell.zone) ?? {total:0, occupied:0};
    zone.total++;
    if (cell.occupied) zone.occupied++;
    zones.set(cell.zone, zone);
    addressZones.set(cell.address,cell.zone);
  }
  const zoneField = analytics('zone');
  const currentZone = zoneField.value;
  const zoneNames = Array.from(zones.keys()).sort((a,b) => a.localeCompare(b,'ru'));
  const markup = '<option value="">Все секторы</option>' +
    zoneNames.map(zone => `<option value="${esc(zone)}">${esc(zone)}</option>`).join('');
  if (zoneField.markup !== markup) {
    zoneField.markup = markup;
    zoneField.innerHTML = markup;
    if (zones.has(currentZone)) zoneField.value = currentZone;
  }
  const zone = zoneField.value;
  const query = normalizeChoice(analytics('query').value);
  const matches = data => (!query || normalizeChoice(data.product ?? '').includes(query)) &&
    (!zone || addressZones.get(data.from) === zone || addressZones.get(data.to) === zone);
  const now = Date.now();
  const today = analytics('period').value === 'today';
  const period = today ? 1 : Number(analytics('period').value);
  const start = today ? new Date(now).setHours(0,0,0,0) : now - period * dayMs;
  const history = operations?.filter(op => {
    const completed = Date.parse(op.completedAt);
    return completed >= start && completed <= now && matches(op);
  });
  const relevantTasks = tasks?.filter(matches);
  const open = relevantTasks?.filter(t => t.status === 'active');
  const short = relevantTasks?.filter(t => t.status === 'done' && Number.isFinite(t.actual) && t.actual < t.qty);
  const relevantCells = cells?.filter(cell => !zone || cell.zone === zone);
  const reserve = reserveAddresses(cells);
  const picks = history?.filter(op => op.type === 'Отбор' && op.quantity > 0);
  const reserveCount = reserve && picks ? picks.filter(op => reserve.has(op.from)).length : null;
  const stale = [...dashboard.errors.values()].join(' ');
  analytics('status').textContent = useMock ? 'Тестовые данные'
    : stale ? 'Показаны последние доступные данные. ' + stale
    : 'Схема, задания и журнал 1С';
  analytics('stats').innerHTML = [
    ['Подтверждённые операции',history?.length],
    ['Открытые задания',open?.length],
    ['Свободные ячейки',relevantCells?.filter(cell => !cell.occupied).length],
    ['Отборы из резерва',reserveCount],
  ].map(([label, amount]) => `<div class="stat"><small>${label}</small><b>${amount == null ? '—' : formatCount(amount)}</b></div>`).join('');
  analytics('chart').innerHTML = history?.length ? activityChart(history,period,start,now)
    : dashEmpty(history ? 'За период операций нет.' : 'Ожидание журнала 1С…');
  analytics('zone-rows').innerHTML = zoneNames.length ? zoneNames.filter(name => !zone || name === zone).map(name => {
    const {occupied,total} = zones.get(name);
    return dashBar(name,occupied,total,`${occupied} из ${total} · ${pct(occupied,total)}%`);
  }).join('') + `<p class="dashsmall">Текущий снимок склада${reserve ? ' · свободно в зоне отбора: ' +
    relevantCells.filter(cell => !cell.occupied && !reserve.has(cell.address)).length : ''}</p>` : dashEmpty('Схема склада ещё не загружена.');
  analytics('task-rows').innerHTML = open ? operationNames.map(type =>
    dashBar(type,open.filter(t => t.type === type).length,open.length)).join('') + `
    <p class="dashsmall">Выполнено с фактом ниже плана: <b>${short.length}</b>. Данные по текущему списку заданий.</p>
    ${short.length ? `<ul class="analytics-list">${short.slice(0,5).map(t =>
      `<li><div><span>${esc(t.product)} · ${esc(t.from ?? t.to ?? '—')}</span><b>${t.actual} из ${t.qty}</b></div></li>`).join('')}</ul>` : ''}`
    : dashEmpty('Ожидание заданий…');
  const employees = new Map();
  function countEmployee(item, field) {
    const key = item.employeeId ?? '';
    const record = employees.get(key) ?? {name:item.employeeName || 'Без исполнителя', open:0, done:0};
    record[field]++;
    employees.set(key,record);
  }
  for (const task of open ?? []) countEmployee(task,'open');
  for (const operation of history ?? []) countEmployee(operation,'done');
  const workerRows = Array.from(employees.values()).sort((a,b) => b.done-a.done || b.open-a.open);
  analytics('employee-rows').innerHTML = workerRows.length
    ? `<ul class="analytics-list">${workerRows.map(entry => `<li><div><span>${esc(entry.name)}</span><b>${entry.open} открыто · ${entry.done} операций</b></div></li>`).join('')}</ul>
        <p class="dashsmall">Открытые задания на сейчас · операции за выбранный период</p>`
    : dashEmpty('Подходящих заданий и операций пока нет.');
  const totals = aggregatePicks(history ?? [],reserve);
  const noPicks = history ? 'За период отборов нет.' : 'Ожидание журнала 1С…';
  analytics('product-rows').innerHTML = rankedRows(totals.products.values(),analytics('ranking').value,noPicks,'analytics-product');
  analytics('cell-rows').innerHTML = rankedRows(totals.cells.values(),'picks',noPicks,'analytics-cell');
  analytics('reserve-rows').innerHTML = reserve
    ? (picks?.length ? `<p class="dashsmall">${reserveCount} из ${picks.length} отборов · ${pct(reserveCount,picks.length)}%</p>` : '') +
      rankedRows(totals.reserveProducts.values(),'picks',history ? 'Отборов из резерва за период нет.' : noPicks,'analytics-product')
    : dashEmpty(cells ? 'Статистика резерва доступна для схемы организаторов.' : 'Ожидание схемы склада…');
}

for (const control of ['period','zone','ranking']) analytics(control).addEventListener('change',renderAnalytics);
analytics('query').addEventListener('input', () => {
  const stock = analytics('product-stock');
  if (stock) stock.textContent = '';
  renderAnalytics();
});
