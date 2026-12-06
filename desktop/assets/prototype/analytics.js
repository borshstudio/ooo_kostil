const analytics = id => document.getElementById('analytics-' + id);
const dayMs = 86_400_000;

function reserveAddresses(cells) {
  // The documented organizer fixture has 20 positions in the first row of each zone.
  if (!cells || cells.length !== 40 || new Set(cells.map(c => c.address)).size !== 40 ||
      !cells.every(c => ['A','B'].includes(c.zone) && c.row === 1 && c.column >= 1 &&
        c.column <= 20 && c.address === `${c.zone}-1-${c.column}`)) return null;
  return new Set(cells.filter(c => c.column > 10).map(c => c.address));
}

function statLink(label, amount, section) {
  const contents = `<small>${esc(label)}</small><b>${amount == null ? '—' : formatCount(amount)}</b>`;
  return section ? `<button class="stat analytics-stat" type="button" data-act="analytics-section" data-section="${section}">
    ${contents}</button>` : `<div class="stat">${contents}</div>`;
}

function showAnalytics(section) {
  if (section === 'today') {
    const journal = dash('journal');
    journal.open = true;
    const period = dash('period');
    period.value = 'today';
    period.dispatchEvent(new Event('change'));
    journal.scrollIntoView({block:'start'});
    journal.querySelector('summary').focus({preventScroll:true});
    return;
  }
  analytics('zone').value = '';
  const product = analytics('query');
  product.value = '';
  product.dispatchEvent(new Event('change'));
  renderAnalytics();
  analytics(section)?.scrollIntoView({block:'nearest'});
}

function mockAnalytics() {
  const cells = WHD.flatMap(warehouse => warehouse.sectors.flatMap(sector =>
    sector.cells.map(cell => ({zone:warehouse.name, address:warehouse.name + ' · ' + cell.code, occupied:cell.qty > 0}))));
  const tasks = D.orders.map((task, index) => ({...task, type:operationNames[index % 3]}));
  return {cells, tasks};
}

function renderAnalytics() {
  const {cells, tasks} = useMock ? mockAnalytics() : dashboard;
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
  const productField = analytics('query');
  const productId = productField.value;
  const query = normalizeChoice(useMock ? productId : productField.selectedOptions[0]?.textContent ?? '');
  const matchesProduct = task => {
    if (!productId) return true;
    if (!useMock && task.productId) return task.productId === productId;
    const name = normalizeChoice(task.product ?? '');
    return name && (useMock ? name.includes(query) : name === query);
  };
  const matches = data => matchesProduct(data) &&
    (!zone || addressZones.get(data.from) === zone || addressZones.get(data.to) === zone);
  const relevantTasks = tasks?.filter(matches);
  const open = relevantTasks?.filter(t => t.status === 'active');
  analytics('zone-rows').innerHTML = zoneNames.length ? zoneNames.filter(name => !zone || name === zone).map(name => {
    const {occupied,total} = zones.get(name);
    return dashBar(name,occupied,total,`${occupied} из ${total} · ${pct(occupied,total)}%`);
  }).join('') : dashEmpty('Схема склада ещё не загружена.');
  analytics('task-rows').innerHTML = open ? operationNames.map(type =>
    dashBar(type,open.filter(t => t.type === type).length,open.length)).join('')
    : dashEmpty('Ожидание заданий…');
}

analytics('zone').addEventListener('change', renderAnalytics);
if (useMock) analytics('query').addEventListener('input', renderAnalytics);
