/* Hold Space to record a warehouse command in the Windows or macOS app. */
const assistantPanel = document.createElement('section');
assistantPanel.className = 'voice-assistant';
assistantPanel.setAttribute('aria-labelledby', 'assistant-title');
assistantPanel.hidden = true;
assistantPanel.innerHTML = `
  <div class="assistant-head">
    <span class="assistant-mic" aria-hidden="true">${ic('mic')}</span>
    <div><h2 id="assistant-title">Голосовой помощник</h2><p id="assistant-status" role="status"></p></div>
    <button class="xbtn" id="assistant-close" type="button" aria-label="Закрыть">${ic('x')}</button>
  </div>
  <form class="assistant-input">
    <input class="inp" id="assistant-command" placeholder="Например, что в ячейке А-1-3?" aria-label="Команда">
    <button class="btn ghost" type="submit">Выполнить</button>
  </form>
  <div id="assistant-answer" class="assistant-answer scroll" hidden></div>`;
document.body.append(assistantPanel);

const assistantCommand = byId('assistant-command');
const assistantStatus = byId('assistant-status');
const assistantAnswer = byId('assistant-answer');
let assistantRevision = 0;
let assistantPress = null;
let assistantCapture = null;
let assistantFinishing = false;
let assistantChoice = null;
const assistantHelp = isMacOS
  ? 'Удерживайте пробел или введите команду.'
  : 'Удерживайте пробел, введите команду или используйте Win + H в поле.';

function setAssistantAnswer(markup = '') {
  assistantAnswer.hidden = !markup;
  assistantAnswer.innerHTML = markup;
}

function closeVoiceAssistant() {
  assistantRevision++;
  clearTimeout(assistantPress?.timer);
  assistantPress = null;
  if (assistantCapture) void finishAssistantCapture(true);
  assistantChoice = null;
  assistantPanel.hidden = true;
}

function startAssistantCapture() {
  if (assistantCapture || assistantFinishing) return;
  const capture = {id:++assistantRevision};
  assistantCapture = capture;
  assistantChoice = null;
  assistantPanel.hidden = false;
  assistantPanel.classList.add('is-recording');
  assistantCommand.value = '';
  assistantCommand.readOnly = true;
  assistantStatus.textContent = 'Включаем микрофон…';
  setAssistantAnswer();
  capture.start = callHost('speechStart', {captureId:capture.id});
  capture.start.then(() => {
    if (assistantCapture === capture) assistantStatus.textContent = 'Слушаю. Отпустите пробел, когда закончите.';
  }).catch(error => {
    if (assistantCapture === capture) assistantStatus.textContent = error.message;
  });
}

async function finishAssistantCapture(cancel = false) {
  const capture = assistantCapture;
  if (!capture) return;
  assistantCapture = null;
  assistantFinishing = true;
  assistantPanel.classList.remove('is-recording');
  const current = () => capture.id === assistantRevision && !assistantPanel.hidden;
  if (current()) assistantStatus.textContent = cancel ? assistantHelp : 'Распознаём команду…';
  try {
    const [, text] = await Promise.all([
      capture.start,
      callHost('speechStop', {captureId:capture.id, cancel}),
    ]);
    if (!current() || cancel) return;
    if (!text) {
      assistantStatus.textContent = `Речь не распознана. ${assistantHelp}`;
      return;
    }
    assistantCommand.value = text;
    void runAssistantCommand(text);
  } catch (error) {
    if (current() && !cancel) assistantStatus.textContent = `${error.message} ${assistantHelp}`;
  } finally {
    assistantFinishing = false;
    assistantCommand.readOnly = false;
  }
}

function assistantRows(title, rows, empty, {address, addresses = false} = {}) {
  assistantStatus.textContent = '';
  setAssistantAnswer(`<div class="assistant-answer-head"><h3>${esc(title)}</h3>
    ${address ? `<button class="btn ghost" type="button" data-assistant-cell="${esc(address)}">Открыть на карте</button>` : ''}
    </div>${rows.length ? `<ul>
    ${rows.map(([label, quantity]) => {
      const contents = `<span>${esc(label)}</span><strong>${formatCount(quantity)} шт.</strong>`;
      return addresses
        ? `<li class="assistant-map-result"><button class="btn ghost assistant-map-row" type="button"
          data-assistant-cell="${esc(label)}" aria-label="Открыть на карте ячейку ${esc(label)} · ${formatCount(quantity)} шт.">${contents}</button></li>`
        : `<li>${contents}</li>`;
    }).join('')}
  </ul>` : `<p>${esc(empty)}</p>`}`);
}

async function openAssistantCell(address) {
  if (!connected || submitting || rollbackRunning) return;
  const revision = assistantRevision;
  if (S.active !== 7) go(7);
  if (!allCells.some(cell => cell.address === address)) await refresh();
  if (!connected || S.active !== 7 || revision !== assistantRevision) return;
  if (!allCells.some(cell => cell.address === address)) {
    assistantStatus.textContent = `Ячейка ${address} отсутствует на карте склада.`;
    return;
  }
  selectCell(address, true);
  closeVoiceAssistant();
  byId('mapViewport').focus({preventScroll:true});
}

function offerAssistantChoices(result) {
  assistantChoice = result;
  assistantStatus.textContent = 'Выберите товар.';
  setAssistantAnswer(`<ul class="assistant-choices">${result.matches.map((item, index) =>
    `<li><button type="button" class="btn ghost" data-assistant-index="${index}">${esc(item.name)}${item.barcode ? ` <small>${esc(item.barcode)}</small>` : ''}</button></li>`).join('')}</ul>`);
}

async function resolveAssistantMatch(result, match, isCurrent) {
  if (result.kind === 'draft') {
    if (S.active !== 8) openForm(null);
    await fillVoiceDraft(match, () => isCurrent() && S.active === 8);
    if (isCurrent()) closeVoiceAssistant();
    return;
  }
  if (result.address) {
    const items = await callHost('cell', {address:result.address});
    if (!isCurrent()) return;
    const total = items.filter(item => item.productId === match.id && item.quantity > 0)
      .reduce((sum, item) => sum + item.quantity, 0);
    assistantRows(`${match.name} · ${result.address}`, [['Остаток', total]], '', {address:result.address});
  } else {
    const stock = await positiveStock(match.id);
    if (!isCurrent()) return;
    const total = [...stock.values()].reduce((sum, quantity) => sum + quantity, 0);
    assistantRows(`${match.name} · всего ${formatCount(total)} шт.`, [...stock],
      'Товара сейчас нет в доступных ячейках.', {addresses:true});
  }
}

async function runAssistantCommand(text) {
  const revision = ++assistantRevision;
  const isCurrent = () => revision === assistantRevision && connected && !assistantPanel.hidden;
  assistantChoice = null;
  assistantStatus.textContent = 'Обрабатываем команду…';
  setAssistantAnswer();
  try {
    const source = S.active === 8 ? formSource() || formCell : S.active === 7 ? chosenAddress : null;
    const result = await callHost('voiceAssistant', {text, source});
    if (!isCurrent()) return;
    if (result.kind === 'form') {
      if (S.active !== 8) openForm(null);
      closeVoiceAssistant();
    } else if (result.kind === 'cell') {
      const items = await callHost('cell', {address:result.address});
      if (!isCurrent()) return;
      assistantRows(`Ячейка ${result.address}`, items.filter(item => item.quantity > 0)
        .map(item => [item.name, item.quantity]), 'Ячейка пуста.', {address:result.address});
    } else if (result.matches.length === 1) {
      await resolveAssistantMatch(result, result.matches[0], isCurrent);
    } else {
      offerAssistantChoices(result);
    }
  } catch (error) {
    if (isCurrent()) assistantStatus.textContent = error.message;
  }
}

assistantPanel.querySelector('form').addEventListener('submit', event => {
  event.preventDefault();
  const text = assistantCommand.value.trim();
  if (text && !assistantCapture && !assistantFinishing) void runAssistantCommand(text);
});
assistantAnswer.addEventListener('click', async event => {
  const cellLink = event.target.closest('[data-assistant-cell]');
  if (cellLink) {
    await openAssistantCell(cellLink.dataset.assistantCell);
    return;
  }
  const button = event.target.closest('[data-assistant-index]');
  const match = assistantChoice?.matches[Number(button?.dataset.assistantIndex)];
  if (!match) return;
  const result = assistantChoice;
  assistantChoice = null;
  const revision = ++assistantRevision;
  const isCurrent = () => revision === assistantRevision && connected && !assistantPanel.hidden;
  setAssistantAnswer();
  assistantStatus.textContent = 'Загружаем…';
  try {
    await resolveAssistantMatch(result, match, isCurrent);
  } catch (error) {
    if (isCurrent()) assistantStatus.textContent = error.message;
  }
});
byId('assistant-close').addEventListener('click', closeVoiceAssistant);
assistantCommand.addEventListener('input', () => {
  assistantRevision++;
  assistantChoice = null;
  assistantStatus.textContent = '';
  setAssistantAnswer();
});

document.addEventListener('keydown', event => {
  if (event.key === 'Escape' && !assistantPanel.hidden) {
    closeVoiceAssistant();
    return;
  }
  if (event.code !== 'Space' || !connected || S.active === 1 || submitting || rollbackRunning ||
      event.metaKey || event.ctrlKey || event.altKey || event.shiftKey) return;
  const target = event.target;
  if (event.isComposing ||
      target.closest?.('textarea, select, [role=combobox][aria-expanded=true], [contenteditable]:not([contenteditable=false]), input:not([type=checkbox]):not([type=radio])') ||
      document.querySelector('.frame.active .modal-wrap.show')) return;
  event.preventDefault();
  event.stopPropagation();
  if (event.repeat || assistantPress) return;
  const press = {button:target.closest?.('button:not(:disabled), input[type=checkbox], input[type=radio]')};
  press.timer = setTimeout(() => {
    press.held = true;
    startAssistantCapture();
  }, 170);
  assistantPress = press;
}, true);

document.addEventListener('keyup', event => {
  if (event.code !== 'Space' || !assistantPress) return;
  event.preventDefault();
  const press = assistantPress;
  assistantPress = null;
  clearTimeout(press.timer);
  if (press.held) void finishAssistantCapture();
  else press.button?.click();
}, true);

window.addEventListener('blur', () => {
  clearTimeout(assistantPress?.timer);
  assistantPress = null;
  if (assistantCapture) void finishAssistantCapture(true);
});
