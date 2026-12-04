(() => {
  'use strict';
  const engine = window.ActionsScore;
  const $ = id => document.getElementById(id);
  const treatmentNames = { neutral: 'Neutral', bw: 'Black on white', wb: 'White on black' };
  const viewNames = ['collection', 'study', 'prints'];
  const cache = new Map();
  let toastTimer;

  function fatal(message) {
    $('load-error').hidden = false;
    $('load-error').textContent = message;
    document.querySelectorAll('button, input').forEach(el => { el.disabled = true; });
  }
  if (!engine) { fatal('The score could not load. Refresh to try again.'); return; }

  const references = (window.ACTIONS_SAMPLES || []).map(sample => {
    try { return { address: engine.normalizeAddress(sample.address), id: sample.id }; }
    catch { return null; }
  }).filter(Boolean).slice(0, 12);
  if (!references.length) { fatal('The reference scores could not load. Refresh to try again.'); return; }

  const state = {
    items: references.map(item => ({ ...item })),
    address: references[0].address,
    treatment: 'neutral',
    view: 'collection',
    setLabel: 'Reference set',
    phrases: false
  };

  function readHash() {
    const hash = new URLSearchParams(location.hash.slice(1));
    const raw = hash.get('address');
    if (raw) {
      try {
        state.address = engine.normalizeAddress(raw);
        addAddress(state.address);
      } catch { /* Ignore invalid links and keep a valid reference. */ }
    }
    if (treatmentNames[hash.get('print')]) state.treatment = hash.get('print');
    if (viewNames.includes(hash.get('view'))) state.view = hash.get('view');
  }
  function writeHash() {
    const hash = new URLSearchParams({ address: state.address, print: state.treatment, view: state.view });
    try { history.replaceState(null, '', `${location.pathname}${location.search}#${hash}`); }
    catch { /* Viewing the downloaded source can restrict history changes. */ }
  }
  function addAddress(address) {
    if (!state.items.some(item => item.address === address)) {
      state.items = [{ address, id: null }, ...state.items].slice(0, 12);
      state.setLabel = 'Custom set';
    }
  }
  function svg(address, treatment = state.treatment) {
    const key = `${address}:${treatment}`;
    if (!cache.has(key)) {
      if (cache.size >= 400) cache.delete(cache.keys().next().value);
      cache.set(key, engine.render(address, treatment));
    }
    return cache.get(key);
  }
  function mountArt(el, address, treatment = state.treatment) {
    el.innerHTML = svg(address, treatment);
    const image = el.querySelector('svg');
    image.setAttribute('role', 'img');
    image.setAttribute('aria-label', `Actions score for ${address}, ${treatmentNames[treatment].toLowerCase()}`);
    image.setAttribute('focusable', 'false');
  }
  function shortAddress(address) { return `${address.slice(0, 8)}…${address.slice(-6)}`; }
  function clearError() {
    $('address-error').textContent = '';
    $('address-input').removeAttribute('aria-invalid');
  }
  function announce(message) { $('announcements').textContent = message; }
  function toast(message) {
    clearTimeout(toastTimer);
    $('toast').textContent = message;
    $('toast').hidden = false;
    toastTimer = setTimeout(() => { $('toast').hidden = true; }, 2600);
  }
  function resetRecovery() { $('recovery-result').replaceChildren(); }

  function renderCollection() {
    const fragment = document.createDocumentFragment();
    state.items.forEach(item => {
      const article = document.createElement('article');
      article.className = 'score-card';
      const button = document.createElement('button');
      button.type = 'button';
      button.className = 'art-button';
      button.setAttribute('aria-label', `Study score ${item.address}`);
      button.dataset.address = item.address;
      mountArt(button, item.address);
      button.addEventListener('click', () => {
        state.address = item.address;
        state.view = 'study';
        clearError(); resetRecovery(); render();
        window.scrollTo({ top: 0, behavior: 'instant' });
        announce('Study view opened.');
      });
      const caption = document.createElement('div');
      caption.className = 'card-caption';
      const address = document.createElement('code');
      address.textContent = shortAddress(item.address);
      caption.append(address);
      if (item.address === state.address) {
        const selected = document.createElement('span');
        selected.className = 'selected-label'; selected.textContent = 'Selected';
        caption.append(selected);
      }
      article.append(button, caption); fragment.append(article);
    });
    $('collection-grid').replaceChildren(fragment);
    $('collection-count').textContent = String(state.items.length);
    $('set-label').textContent = state.setLabel;
  }

  function renderStudy() {
    mountArt($('study-art'), state.address);
    $('selected-address').textContent = state.address;
    const trace = engine.trace(state.address);
    const rail = document.createDocumentFragment();
    trace.meter.forEach((height, index) => {
      const part = document.createElement('span');
      part.style.flex = String(height);
      part.textContent = trace.sequence[index];
      rail.append(part);
    });
    $('phrase-rail').replaceChildren(rail);
    $('phrase-rail').style.top = `${engine.layout.y / engine.height * 100}%`;
    $('phrase-rail').style.height = `${engine.layout.height / engine.height * 100}%`;
    $('show-phrases').checked = state.phrases;
    $('phrase-rail').hidden = !state.phrases;
    $('phrase-key').hidden = !state.phrases;
  }

  function renderPrints() {
    const fragment = document.createDocumentFragment();
    Object.entries(treatmentNames).forEach(([treatment, label]) => {
      const figure = document.createElement('figure');
      figure.className = 'print';
      const art = document.createElement('div'); art.className = 'print-art';
      mountArt(art, state.address, treatment);
      const caption = document.createElement('figcaption');
      const name = document.createElement('span'); name.textContent = label;
      const button = document.createElement('button');
      button.type = 'button'; button.className = 'button button-text'; button.textContent = 'Export SVG';
      button.setAttribute('aria-label', `Export ${label.toLowerCase()} SVG`);
      button.addEventListener('click', () => exportSVG(treatment));
      caption.append(name, button); figure.append(art, caption); fragment.append(figure);
    });
    $('print-grid').replaceChildren(fragment);
    $('prints-address').textContent = state.address;
  }

  function render() {
    $('address-input').value = state.address;
    document.querySelector('.treatments').hidden = state.view === 'prints';
    $('export-svg').hidden = state.view === 'prints';
    document.querySelectorAll('[data-view]').forEach(button => {
      button.setAttribute('aria-pressed', String(button.dataset.view === state.view));
    });
    document.querySelectorAll('[data-treatment]').forEach(button => {
      button.setAttribute('aria-pressed', String(button.dataset.treatment === state.treatment));
    });
    viewNames.forEach(view => { $(`view-${view}`).hidden = state.view !== view; });
    const index = state.items.findIndex(item => item.address === state.address);
    document.querySelectorAll('.sequence-position').forEach(el => { el.textContent = `${index + 1} / ${state.items.length}`; });
    if (state.view === 'collection') renderCollection();
    if (state.view === 'study') renderStudy();
    if (state.view === 'prints') renderPrints();
    writeHash();
  }

  function exportSVG(treatment = state.treatment) {
    const data = svg(state.address, treatment);
    const blob = new Blob([data], { type: 'image/svg+xml;charset=utf-8' });
    const url = URL.createObjectURL(blob);
    const anchor = document.createElement('a');
    anchor.href = url;
    anchor.download = `actions-${state.address.slice(2, 10)}-${treatment}.svg`;
    document.body.append(anchor); anchor.click(); anchor.remove();
    setTimeout(() => URL.revokeObjectURL(url), 5000);
    toast('SVG download started.');
  }
  function step(direction) {
    const current = state.items.findIndex(item => item.address === state.address);
    const next = (current + direction + state.items.length) % state.items.length;
    state.address = state.items[next].address;
    clearError(); resetRecovery(); render();
    announce(`Score ${next + 1} of ${state.items.length}.`);
  }

  $('address-form').addEventListener('submit', event => {
    event.preventDefault();
    try {
      const address = engine.normalizeAddress($('address-input').value.trim());
      state.address = address; addAddress(address); state.view = 'study';
      clearError(); resetRecovery(); render(); announce('Address loaded.');
    } catch {
      $('address-error').textContent = 'Enter a 20 byte address: 0x followed by 40 hexadecimal characters.';
      $('address-input').setAttribute('aria-invalid', 'true');
      $('address-input').focus();
    }
  });
  $('address-input').addEventListener('input', clearError);
  document.querySelectorAll('[data-view]').forEach(button => button.addEventListener('click', () => {
    state.view = button.dataset.view; clearError(); render();
  }));
  document.querySelectorAll('[data-treatment]').forEach(button => button.addEventListener('click', () => {
    state.treatment = button.dataset.treatment; clearError(); resetRecovery(); render();
    announce(`${treatmentNames[state.treatment]} selected.`);
  }));
  document.querySelectorAll('[data-step]').forEach(button => button.addEventListener('click', () => step(Number(button.dataset.step))));
  $('export-svg').addEventListener('click', () => exportSVG());
  $('reference-set').addEventListener('click', () => {
    state.items = references.map(item => ({ ...item })); state.address = state.items[0].address;
    state.setLabel = 'Reference set'; state.view = 'collection';
    clearError(); resetRecovery(); render(); announce('Reference set restored.');
  });
  $('new-set').addEventListener('click', () => {
    try {
      const generated = new Set();
      while (generated.size < 12) {
        const bytes = crypto.getRandomValues(new Uint8Array(20));
        generated.add('0x' + Array.from(bytes, byte => byte.toString(16).padStart(2, '0')).join(''));
      }
      state.items = Array.from(generated, address => ({ address, id: null }));
      state.address = state.items[0].address; state.view = 'collection'; state.setLabel = 'Generated set';
      clearError(); resetRecovery(); render(); announce('Twelve new scores generated.');
    } catch { toast('This browser could not generate new addresses.'); }
  });
  $('show-phrases').addEventListener('change', event => {
    state.phrases = event.target.checked;
    $('phrase-rail').hidden = !state.phrases; $('phrase-key').hidden = !state.phrases;
  });
  $('recover-address').addEventListener('click', async () => {
    const button = $('recover-address'); button.disabled = true;
    const address = state.address, treatment = state.treatment;
    try {
      const recovered = await Promise.resolve(engine.recoverSVG(svg(address, treatment)));
      if (state.address !== address || state.treatment !== treatment) return;
      const result = typeof recovered === 'string' ? recovered : recovered.address;
      if (engine.normalizeAddress(result) !== address) throw new Error('Recovery mismatch');
      $('recovery-result').replaceChildren();
      const text = document.createElement('span'); text.textContent = 'Address recovered from the visible marks.';
      const code = document.createElement('code'); code.textContent = result;
      $('recovery-result').append(text, code);
    } catch { $('recovery-result').textContent = 'The address could not be recovered from this score.'; }
    finally { button.disabled = false; }
  });
  document.addEventListener('keydown', event => {
    if (state.view === 'collection' || event.altKey || event.ctrlKey || event.metaKey) return;
    const target = event.target;
    if (target instanceof HTMLElement && (target.matches('input, textarea, select') || target.isContentEditable)) return;
    if (event.key === 'ArrowLeft' || event.key === 'ArrowRight') {
      event.preventDefault(); step(event.key === 'ArrowLeft' ? -1 : 1);
    }
  });
  window.addEventListener('hashchange', () => { readHash(); clearError(); resetRecovery(); render(); });

  readHash();
  try { render(); }
  catch (error) { console.error(error); fatal('The score could not be rendered. Refresh to try again.'); }
})();
