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
  if (route === '/tasks') return send(200, tasks);
  if (route === '/operations') return send(200, operations);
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
    const stockAt = address => '[data-act=stock-cell][data-address="' + address + '"]';
    const tileAt = address => '[data-act=live-cell][data-address="' + address + '"]';
    const refreshMap = () => click(action(7, 'refresh-live'));
    const search = text => set('#live-search', text, 'input');
    const pair = async (first, second) => {
      await waitText(stockAt('A-1-1'), first + ' шт.');
      await waitText(stockAt('A-1-2'), second + ' шт.');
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
    await focus('#frame3 [data-nav="4"]');
    await key('Enter', 13);
    await waitFrame(4);
    await click('#frame4 .whcard button');
    await waitFrame(7);
    assert.equal(await inspect('document.querySelectorAll("[data-act=live-cell]").length'), 40);
    await search('нет такого товара');
    await waitText('#stock-status', 'Товары не найдены');
    failStock = true;
    stockDelay = 900;
    await search('коробка');
    await waitText('#stock-status', 'Загружаем остатки');
    await waitText('#stock-status', 'Количество неизвестно');
    assert.match(await read(stockAt('A-1-1')), /Неизвестно/);
    failStock = false;
    await refreshMap();
    await pair(0, 0);
    await focus(stockAt('A-1-2'));
    await key('Enter', 13);
    await waitText('#cellInfo', 'A-1-2');
    await waitText('#cellInfo', 'Ячейка свободна');
    assert.equal(await active('dataset.focusKey'), 'stock:A-1-2');

    quantities.set('A-1-1', 7);
    quantities.set('A-1-2', 2);
    await refreshMap();
    await pair(7, 2);
    assert.equal(await active('dataset.focusKey'), 'stock:A-1-2');
    assert.match(await inspect(q(tileAt('A-1-1')) + '.style.boxShadow'), /inset/);
    assert.match(await inspect(q(tileAt('A-1-2')) + '.style.boxShadow'), /inset/);
    await waitText('#cellInfo', box.name);
    const lastStockTime = (await read('#stock-status')).match(/\d{2}:\d{2}:\d{2}/)[0];
    failStock = failCell = true;
    await refreshMap();
    await waitText('#stock-status', 'Последнее обновление: ' + lastStockTime);
    await waitText(stockAt('A-1-2'), '2 шт. · устарело');
    await waitText('#cellInfo', 'Данные ячейки устарели');
    assert.equal(await active('dataset.focusKey'), 'stock:A-1-2');
    failStock = failCell = false;
    quantities.clear();
    await pair(0, 0);
    await waitText('#cellInfo', 'Ячейка свободна');

    const beforeCellRace = cellReads;
    quantities.set('A-1-1', 17);
    cellDelay = 1200;
    await click(stockAt('A-1-1'));
    await until('Delayed cell request', () => cellReads > beforeCellRace);
    await click(stockAt('A-1-2'));
    await waitText('#cellInfo', 'A-1-2');
    await delay(1250);
    assert.match(await read('#cellInfo'), /A-1-2.*Ячейка свободна/s);
    quantities.clear();

    await search('упаковочная');
    await until('Two products in search', () => inspect(q('#live-product') + '.options.length === 3'));
    const beforeStockRace = stockReads;
    stockDelay = 1200;
    await set('#live-product', box.id);
    await until('Delayed stock request', () => stockReads > beforeStockRace);
    await set('#live-product', tape.id);
    await waitText(stockAt('B-1-3'), '2 шт.');
    await delay(1250);
    assert.match(await read(stockAt('B-1-3')), /2 шт/);
    await set('#live-product', box.id);
    await pair(0, 0);
    console.log('PASS login, dashboard, 40 cells, search, stock, focus, partial outages and response ordering');

    const draftFromVoice = async command => {
      await click(action(8, 'voice-task'));
      await set('#voice-command', command, 'input');
      await click(action(8, 'apply-voice'));
      await until('Voice dialog did not close: ' + command, async () => {
        const error = await read('#voice-error');
        if (error) throw new Error(error);
        return inspect('!document.querySelector("#voice-title").closest(".modal-wrap").classList.contains("show")');
      });
    };
    const value = selector => inspect(q(selector) + '.value');
    const openForm = async () => {
      await click(action(5, 'ord-add'));
      await waitFrame(8);
      await until('Form products not loaded', () => inspect(q('#live-order-product') + '.options.length === 3'));
    };
    const submit = async count => {
      await click(action(8, 'order-create'));
      await waitFrame(5);
      await waitText('#ordList', 'TEST-' + count);
      assert.equal(postCount, count);
    };
    const showMap = async () => {
      await click('.frame.active [data-nav="4"]');
      await click('#frame4 .whcard button');
      await waitFrame(7);
    };
    await click(action(7, 'live-cell-order'));
    await waitFrame(8);
    await until('Form products not loaded', () => inspect(q('#live-order-product') + '.options.length === 3'));
    await draftFromVoice('Разместить десять коробок упаковочных в А один один');
    assert.equal(await value('#live-order-product'), box.id);
    assert.equal(await value('#live-qty'), '10');
    assert.equal(await value('#live-to'), 'A-1-1');
    assert.equal(postCount, 0);
    const beforeAdvice = cellReads;
    await click(action(8, 'placement-task'));
    await until('Placement suggestion', () => inspect('Boolean(' + q(action(8, 'apply-placement')) + ')'));
    assert.ok(cellReads >= beforeAdvice + 40);
    assert.equal(await value('#live-to'), 'A-1-1');
    await click(action(8, 'apply-placement'));
    assert.match(await value('#live-to'), /^[AB]-1-\d+$/);
    assert.equal(postCount, 0);
    await set('#live-to', 'A-1-1');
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
    await submit(3);
    completeTask('PICK', 3);
    await showMap();
    await pair(6, 1);
    await click('#frame7 [data-nav="3"]');
    await waitText('#dashboard-operations', 'Перемещение');
    const records = await inspect('[...document.querySelectorAll(".dashrecord")].map(row => row.textContent.trim())');
    assert.equal(records.length, 3);
    assert.match(records[0], /\d{2}:\d{2}[\s\S]*Отбор[\s\S]*A-1-2[\s\S]*3 шт/);
    assert.match(records[1], /Перемещение[\s\S]*A-1-1 → A-1-2[\s\S]*4 шт/);
    assert.match(records[2], /Размещение[\s\S]*A-1-1[\s\S]*10 шт/);

    await click(action(3, 'ord-add'));
    await waitFrame(8);
    await until('Form products not loaded', () => inspect(q('#live-order-product') + '.options.length === 3'));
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
