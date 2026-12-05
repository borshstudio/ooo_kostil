mountChoice(document.getElementById('dashboard-period'));

/* Dashboard values come from separate server reads and retain their timestamps. */
const dashboard = {
  cells: null, tasks: null, operations: null,
  errors: new Map(), updated: new Map()
};
const operationNames = ['Размещение', 'Перемещение', 'Отбор'];
const dash = id => document.getElementById('dashboard-' + id);
const pct = (value, total) => total ? Math.round(100 * value / total) : 0;
const dateTime = new Intl.DateTimeFormat('ru-RU', {dateStyle:'short', timeStyle:'short'});
const formatCount = new Intl.NumberFormat('ru-RU').format;

function dashBar(label, amount, total, value = amount) {
  return `<div class="dashline"><span>${esc(label)}</span><div class="pbar" aria-hidden="true">
    <i style="width:${pct(amount,total)}%"></i></div><b>${esc(value)}</b></div>`;
}
function dashEmpty(message) {
  return `<p class="dashsmall">${esc(message)}</p>`;
}

function renderDashboard() {
  const mockCells = useMock ? WHD.flatMap(warehouse => warehouse.sectors.flatMap(sector =>
    sector.cells.map(cell => ({zone: warehouse.name, occupied: cell.qty > 0})))) : null;
  const cells = mockCells ?? dashboard.cells;
  const tasks = useMock ? D.orders : dashboard.tasks;
  const operations = useMock ? [] : dashboard.operations;
  const open = tasks?.filter(task => task.status === 'active');
  const occupied = cells?.filter(cell => cell.occupied).length;
  const period = Number(dash('period').value);
  const cutoff = period ? Date.now() - period * 86400000 : 0;
  const inPeriod = operations?.filter(op => Date.parse(op.completedAt) >= cutoff);
  const updatedAt = [...dashboard.updated.values()];
  dash('status').textContent = useMock
    ? 'Склад, заказы и операции'
    : updatedAt.length
      ? 'Данные 1С · обновлено ' + dateTime.format(Math.min(...updatedAt))
      : 'Ожидание данных 1С…';
  dash('error').textContent = [...dashboard.errors.values()].join(' ');
  const midnight = new Date().setHours(0,0,0,0);
  const today = operations?.filter(op => Date.parse(op.completedAt) >= midnight);
  const reserve = reserveAddresses(cells);
  const reservePicks = operations && reserve ? operations.filter(op =>
    op.type === 'Отбор' && op.quantity > 0 && reserve.has(op.from) &&
    Date.parse(op.completedAt) >= Date.now() - 7 * dayMs).length : null;
  dash('stats').innerHTML = [
    statLink('Открытые задания',open?.length,'tasks'),
    statLink('Операции сегодня',today?.length,'today'),
    statLink('Свободные ячейки',cells ? cells.length - occupied : null,'zones'),
    statLink('Отборы из резерва · 7 дней',reservePicks,'reserve'),
  ].join('');

  const zones = new Map();
  for (const cell of cells ?? []) {
    const zone = zones.get(cell.zone) || {total:0, occupied:0};
    zone.total++;
    if (cell.occupied) zone.occupied++;
    zones.set(cell.zone, zone);
  }
  dash('zones').innerHTML = zones.size
    ? [...zones.entries()].map(([key, {total, occupied}]) =>
        dashBar(useMock ? key : 'Сектор ' + key, occupied, total, `${occupied} из ${total} · ${pct(occupied,total)}%`)
      ).join('')
    : dashEmpty(cells ? 'Ячеек пока нет.' : 'Ожидание схемы склада…');

  dash('queue').innerHTML = open
    ? useMock
      ? [['Активные',open.length],['Выполненные',tasks.filter(t=>t.status==='done').length],
         ['Отменённые',tasks.filter(t=>t.status==='cancel').length]].map(([label,count]) =>
         dashBar(label,count,tasks.length)).join('')
      : operationNames.map(label => dashBar(label,open.filter(t=>t.type===label).length,open.length)).join('')
    : dashEmpty('Ожидание заданий…');
  dash('activity').innerHTML = inPeriod
    ? `<p class="dashsmall">Проведено операций: <b>${inPeriod.length}</b> · количество по операциям: <b>${inPeriod.reduce((sum,o)=>sum+o.quantity,0)} шт.</b></p>`
    : '';
  dash('operations').innerHTML = inPeriod?.length
    ? `<table class="journal-table"><thead><tr>
        <th scope="col">Дата и время</th><th scope="col">Операция</th><th scope="col">Товар</th>
        <th scope="col">Маршрут</th><th scope="col">Исполнитель</th><th class="numeric" scope="col">Количество</th>
      </tr></thead><tbody>${inPeriod.map(op => `<tr>
        <td class="mut">${dateTime.format(new Date(op.completedAt))}</td><td><b>${esc(op.type)}</b></td>
        <td>${esc(op.product)}</td><td class="mut">${esc([op.from,op.to].filter(Boolean).join(' → '))}</td>
        <td>${esc(op.employeeName || '—')}</td><td class="numeric">${formatCount(op.quantity)} шт.</td></tr>`).join('')}</tbody></table>`
    : dashEmpty(inPeriod ? 'За выбранный период операций нет.' : 'Ожидание журнала 1С…');
}

dash('period').addEventListener('change', renderDashboard);
