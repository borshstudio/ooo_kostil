import assert from 'node:assert/strict';
import {spawn} from 'node:child_process';
import {once} from 'node:events';
import {mkdtemp, rm} from 'node:fs/promises';
import {createServer} from 'node:http';
import {tmpdir} from 'node:os';
import {dirname, resolve} from 'node:path';
import {setTimeout as delay} from 'node:timers/promises';

const executable = resolve(process.argv[2] ?? 'build/windows/x64/runner/Release/smart_warehouse_desktop.exe');
const manual = process.argv.includes('--manual');
const products = [
  {id: 'box', name: 'Коробка упаковочная'},
  {id: 'tape', name: 'Лента упаковочная'},
  ...Array.from({length:98}, (_, i) => ({id:'extra-' + i, name:'Тестовый товар ' + (i + 1)})),
];
const [box, tape] = products;
const addresses = ['A', 'B'].flatMap(zone =>
  Array.from({length: 20}, (_, index) => ({zone, row: 1, column: index + 1, address: zone + '-1-' + (index + 1)})));
const quantities = new Map();
const tasks = [];
const operations = [];
let failStock = false;
let failCell = false;
let losePost = false;
let stockDelay = 0;
let cellDelay = 0;
let stockReads = 0;
let cellReads = 0;
let postCount = 0;
let journalGate;
let journalReads = 0;
let failJournal = false;

const server = createServer(async (req, res) => {
  const url = new URL(req.url, 'http://127.0.0.1');
  const route = decodeURIComponent(url.pathname.replace(/^\/test\/hs\/wms/, ''));
  const send = (status, data) => res.writeHead(status, {'Content-Type': 'application/json'}).end(JSON.stringify(data));
  if (req.headers.authorization !== 'Basic ' + Buffer.from('operator:fixture').toString('base64')) {
    return send(401, {code: 'UNAUTHORIZED'});
  }
  if (route === '/cells') {
    return send(200, addresses.map(cell => ({...cell, occupied: quantities.has(cell.address)})));
  }
  if (route.startsWith('/cells/')) {
    const address = route.slice(7);
    const quantity = quantities.get(address);
    const wait = cellDelay;
    cellDelay = 0;
    cellReads++;
    if (wait) await delay(wait);
    if (failCell) return send(503, {code: 'UNAVAILABLE'});
    return send(200, {address, items: quantity ? [{productId: box.id, productName: box.name, quantity}] : []});
  }
  if (route === '/products') {
    const query = url.searchParams.get('query') ?? '';
    return send(200, products.filter(item => item.name.toLowerCase().includes(query.toLowerCase())));
  }
  if (route === '/stock') {
    const productId = url.searchParams.get('productId');
    const data = productId === box.id ? [...quantities].map(([address, quantity]) => ({address, quantity})) :
      [{address: 'B-1-3', quantity: 2}];
    const wait = stockDelay;
    stockDelay = 0;
    stockReads++;
    if (wait) await delay(wait);
    if (failStock) return send(503, {code: 'UNAVAILABLE'});
    return send(200, data);
  }
  if (route === '/tasks' && req.method === 'POST') {
    postCount++;
    const chunks = [];
    for await (const chunk of req) chunks.push(chunk);
    const draft = JSON.parse(Buffer.concat(chunks).toString('utf8'));
    const product = products.find(item => item.id === draft.productId);
    if (!product) return send(400, {code: 'PRODUCT_NOT_FOUND'});
    const task = {...draft, id: 'TEST-' + postCount, productName: product.name, status: 'OPEN', actualQty: null};
    tasks.unshift(task);
    if (losePost) return req.socket.destroy();
    return send(201, task);
  }
  if (route === '/tasks') {
    const status = url.searchParams.get('status');
    return send(200, status ? tasks.filter(task => task.status === status) : tasks);
  }
  if (route === '/operations') {
    journalReads++;
    await journalGate;
    return failJournal ? send(503, {code: 'UNAVAILABLE'}) : send(200, operations);
  }
  send(404, {code: 'NOT_FOUND'});
});

async function until(description, check, timeout = 15000) {
  const deadline = Date.now() + timeout;
  while (Date.now() < deadline) {
    const result = await check();
    if (result) return result;
    await delay(80);
  }
  throw new Error(description);
}

async function startCdp(port) {
  const url = await until('WebView2 did not publish its page', async () => {
    try {
      const tabs = await (await fetch('http://127.0.0.1:' + port + '/json/list')).json();
      return tabs.find(tab => tab.type === 'page')?.webSocketDebuggerUrl;
    } catch (error) {
      if (!(error instanceof TypeError)) throw error;
      return null;
    }
  });
  const socket = new WebSocket(url);
  await once(socket, 'open');
  const pending = new Map();
  let nextId = 0;
  socket.onmessage = ({data}) => {
    const message = JSON.parse(data);
    pending.get(message.id)?.(message);
  };
  return {
    close: () => socket.close(),
    async call(method, params) {
      const id = ++nextId;
      try {
        return await new Promise((resolve, reject) => {
          const timer = setTimeout(() => reject(new Error('CDP timeout: ' + method)), 10000);
          pending.set(id, message => {
            clearTimeout(timer);
            if (message.error) reject(new Error(JSON.stringify(message.error)));
            else resolve(message.result);
          });
          socket.send(JSON.stringify({id, method, params}));
        });
      } finally {
        pending.delete(id);
      }
    },
  };
}

function completeTask(type, quantity) {
  const task = tasks.find(item => item.type === type && item.status === 'OPEN');
  assert.equal(task.plannedQty, quantity);
  for (const [address, change] of [[task.from, -quantity], [task.to, quantity]]) {
    if (!address) continue;
    const updated = (quantities.get(address) ?? 0) + change;
    assert.ok(updated >= 0);
    if (updated) quantities.set(address, updated);
    else quantities.delete(address);
  }
  Object.assign(task, {status: 'DONE', actualQty: quantity});
  operations.unshift({...task, taskId: task.id, completedAt: new Date().toISOString()});
}

server.listen(0, '127.0.0.1');
await once(server, 'listening');
const base = 'http://127.0.0.1:' + server.address().port + '/test/hs/wms';
const profile = await mkdtemp(resolve(tmpdir(), 'wms-webview2-'));
let app;
let cdp;
try {
  let debugging = '';
  let port;
  if (!manual) {
    const reservation = createServer();
    reservation.listen(0, '127.0.0.1');
    await once(reservation, 'listening');
    port = reservation.address().port;
    await new Promise(resolve => reservation.close(resolve));
    debugging = '--remote-debugging-address=127.0.0.1 --remote-debugging-port=' + port;
  }
  app = spawn(executable, [], {
    cwd: dirname(executable),
    env: {...process.env, WAREHOUSE_API_URL: base, WAREHOUSE_DEMO: 'false',
      WEBVIEW2_USER_DATA_FOLDER: profile, WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS: debugging},
    stdio: 'ignore',
  });
  const appExit = once(app, 'exit');
  if (manual) {
    console.log(base + ' | operator / fixture');
    await appExit;
  } else {
    cdp = await startCdp(port);
    await cdp.call('Emulation.setFocusEmulationEnabled', {enabled: true});
    const inspect = async expression => {
      const result = await cdp.call('Runtime.evaluate', {expression, returnByValue: true});
      if (result.exceptionDetails) throw new Error(result.exceptionDetails.exception?.description ?? expression);
      return result.result.value;
    };
    const q = selector => 'document.querySelector(' + JSON.stringify(selector) + ')';
    const click = selector => inspect(q(selector) + '.click()');
    const pointerClick = async selector => {
      const {x, y} = await inspect('{const rect=' + q(selector) +
        '.getBoundingClientRect(); ({x:rect.x + rect.width / 2, y:rect.y + rect.height / 2});}');
      for (const type of ['mousePressed', 'mouseReleased']) {
        await cdp.call('Input.dispatchMouseEvent', {type, x, y, button:'left', clickCount:1});
      }
    };
    const set = (selector, value, event = 'change') => inspect(
      '{const field=' + q(selector) + '; field.value=' + JSON.stringify(value) +
      '; field.dispatchEvent(new Event(' + JSON.stringify(event) + ',{bubbles:true}));}');
    const read = selector => inspect(q(selector) + '?.textContent?.trim()');
    const has = (selector, value) => inspect(q(selector) + '?.textContent.includes(' + JSON.stringify(value) + ')');
    const waitText = (selector, value) => until(selector + ' must contain ' + value, () => has(selector, value));
    const visible = frame => inspect(q('#frame' + frame) + '.classList.contains("active")');
    const waitFrame = frame => until('Missing frame ' + frame, () => visible(frame));
    const action = (frame, name) => '#frame' + frame + ' [data-act=' + name + ']';
    const focus = selector => inspect(q(selector) + '.focus()');
    const active = attr => inspect('document.activeElement.' + attr);
    const key = async (name, virtualKey) => {
      const params = {key: name, code: name, windowsVirtualKeyCode: virtualKey};
      await cdp.call('Input.dispatchKeyEvent', {...params, type: 'rawKeyDown'});
      if (name === 'Enter') await cdp.call('Input.dispatchKeyEvent', {...params, type: 'char', text: '\r'});
      await cdp.call('Input.dispatchKeyEvent', {...params, type: 'keyUp'});
    };
    const windowBlur = selector => inspect(q(selector) +
      '.dispatchEvent(new FocusEvent("blur", {relatedTarget:null}))');
    const stockAt = address => '[data-act=stock-cell][data-address="' + address + '"]';
    const tileAt = address => '[data-act=live-cell][data-address="' + address + '"]';
    const refreshMap = () => inspect('refresh()');
    const typeChoice = async (id, text) => {
      await focus('#' + id + '-choice');
      await set('#' + id + '-choice', text, 'input');
    };
    const optionAt = (id, index) => '#' + id + '-options [data-index="' + index + '"]';
    const choose = async (id, query, label, withKeyboard = false) => {
      await typeChoice(id, query);
      await waitText(optionAt(id, 0), label);
      if (withKeyboard) {
        await key('ArrowDown', 40);
        await key('Enter', 13);
      } else {
        await pointerClick(optionAt(id, 0));
      }
    };
    const search = text => typeChoice('live-product', text);
    const chooseBox = () => choose('live-product', 'упак кор', box.name, true);
    const pair = async (first, second) => {
      await until(`Stock must show ${first}/${second}`, async () => {
        const status = await read('#stock-status');
        const a = await read(stockAt('A-1-1'));
        const b = await read(stockAt('A-1-2'));
        return status.includes('обновлено') || status.includes('Обновлено')
          ? (first ? a?.includes(first + ' шт.') : a === undefined) &&
            (second ? b?.includes(second + ' шт.') : b === undefined)
          : false;
      });
    };

    await until('Login bridge is not ready', () => inspect('typeof selectCell === "function"'));
    await set('#login', 'operator', 'input');
    await set('#pass', 'wrong', 'input');
    await click(action(1, 'login'));
    await waitText('#toast', 'отклонила');
    assert.ok(await visible(1));
    await set('#pass', 'fixture', 'input');
    await click(action(1, 'login'));
    await waitFrame(3);
    await waitText('#dashboard-stats', '40');
    await click('#dashboard-stats [data-section="active"]');
    await waitFrame(5);
    assert.equal(await inspect(q('#ordTabs [aria-pressed=true]') + '.dataset.v'), 'active');
    await click('#frame5 [data-nav="3"]');
    await waitFrame(3);
    await click('#dashboard-stats [data-section="done"]');
    await waitFrame(5);
    assert.equal(await inspect(q('#ordTabs [aria-pressed=true]') + '.dataset.v'), 'done');
    await click('#frame5 [data-nav="3"]');
    await waitFrame(3);
    assert.equal(await inspect(q('#dashboard-journal') + '.open'), true);
    assert.deepEqual(await inspect('[...document.querySelectorAll(".analytics-grid article")].map(article => article.id)'), ['analytics-zones', 'analytics-tasks']);
    await waitText('#analytics-zone-rows', 'из 20');
    await pointerClick('#dashboard-period-choice');
    await waitText(optionAt('dashboard-period', 2), 'За 7 дней');
    await windowBlur('#dashboard-period-choice');
    await pointerClick(optionAt('dashboard-period', 2));
    await waitText('#dashboard-period-choice', 'За 7 дней');
    await pointerClick('#dashboard-period-choice');
    await pointerClick('#frame3 h2');
    assert.equal(await inspect(q('#dashboard-period-choice') + '.getAttribute("aria-expanded")'), 'false');
    await waitText('#dashboard-period-choice', 'За 7 дней');
    const beforeJournal = journalReads;
    const slowJournal = Promise.withResolvers();
    journalGate = slowJournal.promise;
    await click(action(3, 'refresh-live'));
    await until('Dashboard must request the journal', () => journalReads > beforeJournal);
    assert.equal(await inspect(q(action(3, 'refresh-live')) + '.disabled'), true);
    assert.equal(await read(action(3, 'refresh-live')), 'Обновляем…');
    assert.equal(await inspect('Boolean(document.querySelector("#frame6, #frame9, #frame10"))'), false);
    await click('#frame3 [data-nav="11"]');
    await waitFrame(11);
    await waitText('#catalog-categories', 'Все товары');
    assert.equal(await inspect(q('#catalog-products') + '.hidden'), true);
    await click('#catalog-categories [data-category=""]');
    await waitText('#catalog-list', box.name);
    await set('#catalog-query', box.name, 'input');
    assert.equal(await inspect('document.querySelectorAll("#catalog-list [data-product]").length'), 1);
    await click('#catalog-list [data-act=catalog-product]');
    await waitFrame(7);
    assert.equal(await inspect(q('#live-product') + '.value'), box.id);
    await until('Initial map read finished', () => inspect('!pendingRefreshes.has("cells")'));
    quantities.set('A-1-1', 1);
    await refreshMap();
    await until('Map updates while the journal is pending', async () =>
      (await read('#mapStats')).includes('Занято1'), 3000);
    slowJournal.resolve();
    journalGate = undefined;
    await until('Refresh unlocks once the journal returns', () =>
      inspect('!' + q(action(3, 'refresh-live')) + '.disabled'));
    quantities.clear();
    await click('#frame7 [data-nav="3"]');
    await focus('#frame3 [data-nav="7"]');
    await key('Enter', 13);
    await waitFrame(7);
    assert.equal(await inspect('document.querySelectorAll("[data-act=live-cell]").length'), 40);
    const mapTilesFit = () => inspect(`[...document.querySelectorAll('[data-act=live-cell]')].every(tile => {
      const range = document.createRange();
      range.selectNode(tile.firstChild);
      const text = range.getBoundingClientRect();
      const bounds = tile.getBoundingClientRect();
      return range.getClientRects().length === 1 && text.left >= bounds.left && text.right <= bounds.right;
    })`);
    for (const width of [1256, 940]) {
      await cdp.call('Emulation.setDeviceMetricsOverride', {width, height:710, deviceScaleFactor:1, mobile:false});
      assert.ok(await mapTilesFit(), 'Map labels must stay on one line at width ' + width);
    }
    await cdp.call('Emulation.clearDeviceMetricsOverride', {});
    assert.equal(await inspect(`document.querySelector('#mapArea .sector .cells').children.length`), 20);
    assert.ok(await inspect(`Array.from(document.querySelector('#mapArea .sector .cells').children)
      .every(tile => tile.offsetTop === document.querySelector('#mapArea .sector .cells').firstElementChild.offsetTop)`));
    const camera = () => inspect(q('#mapArea') + '.style.transform');
    const beforeZoom = await camera();
    await click('[data-map-control=in]');
    assert.notEqual(await camera(), beforeZoom);
    const beforePan = await camera();
    const point = await inspect(`{const rect = document.querySelector('#mapViewport').getBoundingClientRect();
      ({x:rect.left + 60,y:rect.top + 60});}`);
    await cdp.call('Input.dispatchMouseEvent', {type:'mousePressed', ...point, button:'left', buttons:1, clickCount:1});
    await cdp.call('Input.dispatchMouseEvent', {type:'mouseMoved', x:point.x+70, y:point.y+40, buttons:1});
    await cdp.call('Input.dispatchMouseEvent', {type:'mouseReleased', x:point.x+70, y:point.y+40, button:'left', clickCount:1});
    assert.notEqual(await camera(), beforePan);
    assert.equal(await inspect(q('#cellInfo') + '.hidden'), true);
    await click('[data-map-control=fit]');
    await click(tileAt('A-1-1'));
    await waitText('#cellInfo', 'A-1-1');
    assert.equal(await inspect(q('#cellInfo') + '.hidden'), false);
    await click(action(7, 'close-map-cell'));
    assert.equal(await inspect(q('#cellInfo') + '.hidden'), true);
    await click(tileAt('A-1-1'));
    await click('#mapTitle');
    assert.equal(await inspect(q('#cellInfo') + '.hidden'), true);
    assert.equal(await inspect(q(tileAt('A-1-1')) + '.getAttribute("aria-pressed")'), 'false');

    await search('нет такого товара');
    await waitText('#live-product-options + [role=status]', 'Ничего не найдено');
    await key('Escape', 27);
    assert.equal(await inspect(q('#live-product-choice') + '.getAttribute("aria-expanded")'), 'false');
    failStock = true;
    stockDelay = 900;
    await focus('#live-product-choice');
    await pointerClick('#live-product-choice');
    await waitText(optionAt('live-product', 0), box.name);
    await until('Search starts with eight results', () =>
      inspect(q('#live-product-options') + '.children.length === 8'));
    await click('.choice-popup.is-open .choice-more');
    assert.equal(await inspect(q('#live-product-options') + '.children.length'), 16);
    const productScroll = 'document.querySelector("#live-product-options").parentElement';
    const scrollTarget = await inspect(`{
      const {x, y} = ${q(optionAt('live-product', 0))}.getBoundingClientRect();
      [x + 8, y + 8];
    }`);
    const hostScroll = delta => inspect('scrollPrototype(' + [...scrollTarget, delta].join(',') + ')');
    for (let i = 0; i < 10; i++) await hostScroll(0.25);
    assert.ok(await inspect(productScroll + '.scrollTop >= 2'));
    await hostScroll(120);
    assert.ok(await inspect(productScroll + '.scrollTop >= 120'));
    const beforeDuplicate = await inspect(productScroll + '.scrollTop');
    assert.equal(await inspect(`document.elementFromPoint(0, 0).dispatchEvent(
      new WheelEvent('wheel', {bubbles:true, cancelable:true, deltaY:400}))`), false);
    assert.equal(await inspect(productScroll + '.scrollTop'), beforeDuplicate);
    await hostScroll(-500);
    assert.equal(await inspect(productScroll + '.scrollTop'), 0);
    await windowBlur('#live-product-choice');
    await pointerClick(optionAt('live-product', 0));
    assert.ok((await inspect(q('#live-product-choice') + '.value')).startsWith(box.name + ' · '));
    await waitText('#stock-status', 'Загружаем остатки');
    await waitText('#stock-status', 'Количество неизвестно');
    assert.equal(await read(stockAt('A-1-1')), undefined);
    failStock = false;
    await refreshMap();
    await pair(0, 0);
    await focus(tileAt('A-1-2'));
    await key('Enter', 13);
    await waitText('#cellInfo', 'A-1-2');
    await waitText('#cellInfo', 'Ячейка свободна');

    quantities.set('A-1-1', 7);
    quantities.set('A-1-2', 2);
    await refreshMap();
    await pair(7, 2);
    assert.equal(await inspect(q('#live-product-choice') + '.value'), box.name + ' · 9 шт.');
    assert.equal(await read(tileAt('A-1-1')), '7 шт.');
    assert.equal(await read(tileAt('A-1-2')), '2 шт.');
    assert.equal(await read(tileAt('B-1-1')), 'B-1-1');

    assert.equal(await inspect(q('.stock-panel') + '.hidden'), true);
    assert.ok(await inspect(q(tileAt('A-1-1')) + '.classList.contains("stock-match")'));
    assert.ok(await inspect(q(tileAt('A-1-2')) + '.classList.contains("stock-match")'));
    await waitText('#cellInfo', box.name);
    const lastStockTime = (await read('#stock-status')).match(/\d{2}:\d{2}:\d{2}/)[0];
    failStock = failCell = true;
    await refreshMap();
    await waitText('#stock-status', 'Последнее обновление: ' + lastStockTime);
    await waitText(stockAt('A-1-2'), '2 шт. · устарело');
    await waitText('#cellInfo', 'Данные ячейки устарели');
    assert.equal(await inspect(q('.stock-panel') + '.hidden'), true);
    failStock = failCell = false;
    quantities.clear();
    await pair(0, 0);
    await waitText('#cellInfo', 'Ячейка свободна');

    const beforeCellRace = cellReads;
    quantities.set('A-1-1', 17);
    cellDelay = 1200;
    await click(tileAt('A-1-1'));
    await until('Delayed cell request', () => cellReads > beforeCellRace);
    await click(tileAt('A-1-2'));
    await waitText('#cellInfo', 'A-1-2');
    await delay(1250);
    assert.match(await read('#cellInfo'), /A-1-2.*Ячейка свободна/s);
    quantities.clear();

    await search('упаковочная');
    await until('Catalog is still loaded', () => inspect(q('#live-product') + '.options.length === ' + (products.length + 1)));
    await waitText(optionAt('live-product', 1), tape.name);
    const beforeStockRace = stockReads;
    stockDelay = 1200;
    await chooseBox();
    await until('Delayed stock request', () => stockReads > beforeStockRace);
    await choose('live-product', 'лен упак', tape.name);
    await waitText(stockAt('B-1-3'), '2 шт.');
    await delay(1250);
    assert.match(await read(stockAt('B-1-3')), /2 шт/);
    await chooseBox();
    await pair(0, 0);
    console.log('PASS login, dashboard, product catalog, map geometry, keyboard and pointer choices, stock and connection recovery');

    const draftFromVoice = async command => {
      assert.equal(await inspect(q(action(8, 'voice-task')) + ' === null'), true);
      // Exercise the assistant's text input without recording from a microphone.
      await inspect(q('.voice-assistant') + '.hidden = false');
      await set('#assistant-command', command, 'input');
      await click('.assistant-input button[type=submit]');
      await until('Assistant did not fill the form: ' + command,
        () => inspect(q('.voice-assistant') + '.hidden'));
    };
    const value = selector => inspect(q(selector) + '.value');
    const openForm = async () => {
      await click(action(5, 'ord-add'));
      await waitFrame(8);
      await until('Form products not loaded', () => inspect(q('#live-order-product') + '.options.length === ' + (products.length + 1)));
    };
    const submit = async count => {
      await click(action(8, 'order-create'));
      await waitFrame(5);
      await waitText('#ordList', 'TEST-' + count);
      assert.equal(postCount, count);
    };
    const showMap = async () => {
      await click('.frame.active [data-nav="7"]');
      await waitFrame(7);
    };
    await click(tileAt('A-1-1'));
    await click(action(7, 'live-cell-order'));
    await waitFrame(8);
    await until('Form products not loaded', () => inspect(q('#live-order-product') + '.options.length === ' + (products.length + 1)));
    await draftFromVoice('Разместить десять коробок упаковочных в А один один');
    assert.equal(await value('#live-order-product'), box.id);
    assert.equal(await value('#live-qty'), '10');
    assert.equal(await value('#live-to'), 'A-1-1');
    assert.equal(postCount, 0);
    quantities.set('A-1-1', 1);
    const beforeAdvice = cellReads;
    failJournal = true;
    await click(action(8, 'placement-task'));
    await until('Placement suggestion', () => inspect('Boolean(' + q(action(8, 'apply-placement')) + ')'));
    assert.equal(cellReads - beforeAdvice, 1);
    await waitText('.placement-advice', 'Журнал недоступен');
    failJournal = false;
    quantities.clear();
    assert.equal(await value('#live-to'), 'A-1-1');
    await click(action(8, 'apply-placement'));
    assert.match(await value('#live-to'), /^[AB]-1-\d+$/);
    assert.equal(postCount, 0);
    quantities.set('A-1-2', 2);
    await click('#live-type-choice');
    await click(optionAt('live-type', 1));
    await waitText('#live-type-choice', 'Перемещение');
    await choose('live-from', 'а 1 2', 'A-1-2');
    assert.equal(await value('#live-from'), 'A-1-2');
    await until('Movement only lists products from its source cell', () =>
      inspect(`[...document.querySelector('#live-order-product').options].filter(o => o.value).map(o => o.value).join('|') === ${JSON.stringify(box.id)}`));
    await click('#live-type-choice');
    await click(optionAt('live-type', 0));
    quantities.clear();
    await choose('live-order-product', 'упак кор', box.name);
    await choose('live-to', 'а-1-1', 'A-1-1', true);
    assert.equal(await value('#live-to-choice'), 'A-1-1');
    await focus('#live-qty');
    await delay(5200);
    assert.equal(await active('id'), 'live-qty');
    assert.equal(await value('#live-qty'), '10');
    await submit(1);
    await focus('#ordList [data-id="TEST-1"]');
    await key('Enter', 13);
    await waitText('#ordModal', box.name);
    assert.equal(await active('dataset.act'), 'om-close');
    await key('Escape', 27);
    assert.equal(await active('dataset.id'), 'TEST-1');
    await showMap();
    await pair(0, 0);
    completeTask('PUTAWAY', 10);
    await pair(10, 0);

    await click('#frame7 [data-nav="5"]');
    await openForm();
    await draftFromVoice('Переместить четыре коробки упаковочные из А один один в А один два');
    assert.equal(await value('#live-from'), 'A-1-1');
    assert.equal(await value('#live-to'), 'A-1-2');
    await submit(2);
    completeTask('MOVE', 4);
    await showMap();
    await pair(6, 4);

    await click('#frame7 [data-nav="5"]');
    await openForm();
    await draftFromVoice('Отобрать три коробки упаковочные из А один два');
    assert.equal(await value('#live-type'), 'PICK');
    assert.equal(await value('#live-from'), 'A-1-2');
    assert.deepEqual(await inspect(`[...document.querySelector('#live-order-product').options].filter(o => o.value).map(o => o.value)`), [box.id]);
    await submit(3);
    completeTask('PICK', 3);
    await showMap();
    await pair(6, 1);
    await click('#frame7 [data-nav="3"]');
    await waitText('#dashboard-operations', 'Перемещение');
    const records = await inspect('[...document.querySelectorAll(".journal-table tbody tr")].map(row => row.textContent.trim())');
    assert.equal(records.length, 3);
    assert.match(records[0], /\d{2}:\d{2}[\s\S]*Отбор[\s\S]*A-1-2[\s\S]*3 шт/);
    assert.match(records[1], /Перемещение[\s\S]*A-1-1 → A-1-2[\s\S]*4 шт/);
    assert.match(records[2], /Размещение[\s\S]*A-1-1[\s\S]*10 шт/);

    assert.equal(await inspect(`Boolean(${q(action(3, 'ord-add'))})`), false);
    await click('#frame3 [data-nav="5"]');
    await waitFrame(5);
    await openForm();
    await draftFromVoice('Отобрать одну коробку упаковочную из А один два');
    losePost = true;
    await submit(4);
    await waitText('#frame5 .dashnotice', 'Сервер не подтвердил создание задания');
    await delay(5200);
    assert.equal(postCount, 4);
    assert.equal(operations.length, 3);
    await showMap();
    await pair(6, 1);
    console.log('PASS voice drafts, placement, three task types, journal, 10/0 → 6/4 → 6/1, lost POST without retry');

  }
} finally {
  cdp?.close();
  if (app && app.exitCode === null && app.pid) {
    const exited = once(app, 'exit');
    app.kill();
    await exited;
  }
  server.closeAllConnections();
  await new Promise(resolve => server.close(resolve));
  await rm(profile, {recursive: true, force: true, maxRetries: 10, retryDelay: 200});
}
