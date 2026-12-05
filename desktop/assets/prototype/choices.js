/* In-page choices keep their popup inside WebView2's rendered surface. */
const normalizeChoice = text => text.toLocaleLowerCase('ru').replaceAll('ё', 'е')
  .replace(/[^\p{L}\p{N}]+/gu, ' ').trim();

const normalizeAddress = text => normalizeChoice(text).replace(/^[аa]/, 'a')
  .replace(/^[бвb]/, 'b').replaceAll(' ', '');

// webview_windows also forwards its own vertical wheel at (0,0).
// The Flutter listener supplies the real location and the unscaled delta.
let prototypePointer = null;
const scrollRemainders = new WeakMap();
document.addEventListener('pointermove', ({clientX:x, clientY:y}) => {
  prototypePointer = {x, y};
}, {passive:true});
document.addEventListener('pointerleave', () => { prototypePointer = null; });
document.addEventListener('wheel', event => {
  if (!event.clientX && !event.clientY && event.deltaY && !event.ctrlKey) event.preventDefault();
}, {capture:true, passive:false});

function scrollPrototype(x, y, deltaY) {
  if (!deltaY) return;
  if (!x && !y && prototypePointer) ({x, y} = prototypePointer);
  let target = document.elementFromPoint(x, y);
  const popup = target?.closest('.choice-popup.is-open');
  if (popup) {
    target = popup;
  } else {
    while (target && (target.scrollHeight <= target.clientHeight ||
      !['auto', 'scroll'].includes(getComputedStyle(target).overflowY))) {
      target = target.parentElement;
    }
  }
  if (!target) return;
  const max = target.scrollHeight - target.clientHeight;
  const position = target.scrollTop + deltaY + (scrollRemainders.get(target) ?? 0);
  const next = Math.min(max, Math.max(0, position));
  target.scrollTop = next;
  scrollRemainders.set(target, next - target.scrollTop);
}

function mountChoice(select, {searchable = false, placeholder, normalize = normalizeChoice, onOpen} = {}) {
  const wrapper = document.createElement('div');
  wrapper.className = 'choice';
  const trigger = document.createElement(searchable ? 'input' : 'button');
  trigger.id = select.id + '-choice';
  trigger.className = 'inp choice-trigger';
  const label = select.labels[0];
  const name = select.getAttribute('aria-label') || label?.textContent || placeholder;
  if (label) label.htmlFor = trigger.id;
  trigger.setAttribute('aria-label', name);
  trigger.setAttribute('role', 'combobox');
  trigger.setAttribute('aria-expanded', 'false');
  if (searchable) {
    trigger.type = 'text';
    trigger.placeholder = placeholder;
    trigger.autocomplete = 'off';
    trigger.setAttribute('aria-autocomplete', 'list');
  } else {
    trigger.type = 'button';
  }
  const popup = document.createElement('div');
  popup.className = 'choice-popup';
  const nativePopover = typeof popup.showPopover === 'function';
  if (nativePopover) popup.setAttribute('popover', 'manual');
  else popup.hidden = true;
  const list = document.createElement('div');
  list.id = select.id + '-options';
  list.className = 'choice-list';
  list.setAttribute('role', 'listbox');
  list.setAttribute('aria-label', name);
  trigger.setAttribute('aria-controls', list.id);
  const status = document.createElement('div');
  status.className = 'choice-status';
  status.setAttribute('role', 'status');
  popup.append(list, status);
  const icon = document.createElement('button');
  icon.className = 'choice-icon';
  icon.type = 'button';
  icon.tabIndex = -1;
  icon.setAttribute('aria-label', 'Открыть список: ' + name);
  icon.innerHTML = '<svg aria-hidden="true" viewBox="0 0 16 16"><path d="m4 6 4 4 4-4"/></svg>';
  select.hidden = true;
  select.after(wrapper);
  wrapper.append(trigger);
  if (searchable) wrapper.append(icon);
  // Older WebKit needs the fixed menu outside the clipped application frame.
  (nativePopover ? wrapper : document.body).append(popup);

  let options = [];
  let matches = [];
  let active = -1;
  let filtering = false;
  let message = '';
  const shown = () => popup.classList.contains('is-open');

  function position() {
    const rect = trigger.getBoundingClientRect();
    const below = window.innerHeight - rect.bottom;
    const above = rect.top;
    const useTop = below < 180 && above > below;
    popup.style.width = rect.width + 'px';
    popup.style.left = rect.left + 'px';
    popup.style.maxHeight = Math.max(50, Math.min(290, (useTop ? above : below) - 12)) + 'px';
    popup.style.top = useTop ? 'auto' : rect.bottom + 5 + 'px';
    popup.style.bottom = useTop ? window.innerHeight - rect.top + 5 + 'px' : 'auto';
  }

  function highlight(index) {
    list.children[active]?.classList.remove('active');
    active = index;
    const option = list.children[active];
    if (option) {
      option.classList.add('active');
      trigger.setAttribute('aria-activedescendant', option.id);
      option.scrollIntoView({block:'nearest'});
    } else {
      trigger.removeAttribute('aria-activedescendant');
    }
  }

  function render() {
    const query = filtering ? normalize(trigger.value) : '';
    const words = query.split(' ').filter(Boolean);
    matches = query ? options.map(option => {
      const key = option.key;
      const score = key === query ? 0 : key.startsWith(query) ? 1 :
        words.every(word => option.tokens.some(token => token.startsWith(word))) ? 2 :
        words.every(word => key.includes(word)) ? 3 : Infinity;
      return {option, score};
    }).filter(result => Number.isFinite(result.score))
      .sort((a,b) => a.score - b.score).map(result => result.option) : options;
    const rows = matches.map(({value, label}, index) => {
      const row = document.createElement('div');
      row.id = list.id + '-' + index;
      row.dataset.index = index;
      row.setAttribute('role', 'option');
      row.setAttribute('aria-selected', String(value === select.value));
      row.textContent = label;
      return row;
    });
    list.replaceChildren(...rows);
    popup.scrollTop = 0;
    status.textContent = !options.length && message ? message : 'Ничего не найдено';
    status.hidden = Boolean(matches.length);
    highlight(-1);
  }

  function open() {
    if (shown()) return;
    position();
    if (nativePopover) popup.showPopover();
    else popup.hidden = false;
    popup.classList.add('is-open');
    trigger.setAttribute('aria-expanded', 'true');
    onOpen?.();
    render();
  }

  function sync() {
    const label = select.value ? select.selectedOptions[0]?.textContent : '';
    if (searchable) trigger.value = label || '';
    else trigger.textContent = label || placeholder;
    trigger.title = label || '';
    trigger.disabled = select.disabled;
  }

  function close() {
    if (shown()) {
      if (nativePopover) popup.hidePopover();
      else popup.hidden = true;
      popup.classList.remove('is-open');
    }
    trigger.setAttribute('aria-expanded', 'false');
    highlight(-1);
    filtering = false;
    sync();
  }

  function refresh(nextMessage = '') {
    message = nextMessage;
    options = [...select.options].filter(option => option.value && !option.disabled)
      .map(({value, textContent: label, dataset}) => {
        const key = normalize(dataset.search ?? label);
        return {value, label, key, tokens:key.split(' ')};
      });
    if (shown()) render();
    if (!filtering) sync();
  }

  function commit(index) {
    const option = matches[index];
    if (!option) return;
    select.value = option.value;
    close();
    select.dispatchEvent(new Event('change', {bubbles:true}));
  }

  trigger.addEventListener('click', () => {
    if (shown() && !searchable) close();
    else open();
  });
  trigger.addEventListener('focus', () => {
    if (searchable && trigger.value) trigger.select();
  });
  icon.addEventListener('pointerdown', event => event.preventDefault());
  icon.addEventListener('click', () => {
    trigger.focus();
    if (shown()) close();
    else open();
  });
  trigger.addEventListener('input', () => {
    filtering = true;
    if (select.value) {
      select.value = '';
      select.dispatchEvent(new Event('change', {bubbles:true}));
    }
    if (shown()) render();
    else open();
  });
  trigger.addEventListener('keydown', event => {
    if (event.isComposing) return;
    const {key} = event;
    if (key === 'Tab' && shown()) {
      close();
    } else if (key === 'Escape' && shown()) {
      event.preventDefault();
      event.stopPropagation();
      close();
    } else if (key === 'ArrowDown' || key === 'ArrowUp') {
      event.preventDefault();
      open();
      if (matches.length) {
        const next = active < 0 && key === 'ArrowUp' ? matches.length - 1 :
          Math.max(0, Math.min(matches.length - 1, active + (key === 'ArrowDown' ? 1 : -1)));
        highlight(next);
      }
    } else if (key === 'Enter' || (key === ' ' && !searchable)) {
      event.preventDefault();
      if (!shown()) open();
      else if (active >= 0 || (filtering && matches.length === 1)) commit(Math.max(0, active));
    }
  });
  // The Windows WebView can briefly lose window focus before delivering a mouse click.
  // A blur without a focus destination must leave the popup available for that click.
  trigger.addEventListener('blur', event => {
    if (event.relatedTarget && !wrapper.contains(event.relatedTarget) && !popup.contains(event.relatedTarget)) close();
  });
  document.addEventListener('pointerdown', event => {
    if (shown() && !wrapper.contains(event.target) && !popup.contains(event.target)) close();
  }, true);
  list.addEventListener('pointerdown', event => event.preventDefault());
  list.addEventListener('click', event => {
    const row = event.target.closest('[data-index]');
    if (row) commit(Number(row.dataset.index));
  });
  window.addEventListener('resize', () => { if (shown()) position(); });
  document.addEventListener('scroll', event => {
    if (shown() && !popup.contains(event.target)) position();
  }, true);
  select.addEventListener('change', () => { if (!filtering) sync(); });
  refresh();
  return {trigger, refresh, sync};
}
