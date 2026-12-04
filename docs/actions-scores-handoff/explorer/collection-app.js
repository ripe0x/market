(function () {
  'use strict';
  const C = window.ActionsPhrases, Reference = window.ActionsScore, $ = id => document.getElementById(id);
  const originals = (window.ACTIONS_SAMPLES || []).slice(0, 12).map(sample => sample.address);
  const state = { address: null, treatment: 'canonical', view: 'collection', dataset: 'unselected', batch: 0, imported: null };
  let renderRun = 0, audioContext = null, audioNodes = [], audioTimer = 0, audioRun = 0, gifController = null;

  function status(message = '', error = false) {
    $('status').textContent = message;
    $('status').classList.toggle('error', error);
  }
  function referenceTreatment(treatment = state.treatment) {
    return treatment === 'canonical' ? 'neutral' : treatment;
  }
  function artwork(address, treatment = state.treatment, saved = state.view === 'saved') {
    return saved ? Reference.render(address, referenceTreatment(treatment)) : C.render(address, treatment);
  }
  function renderSelected() {
    const saved = state.view === 'saved';
    const shortAddress = state.address.slice(0, 10) + '…' + state.address.slice(-4);
    $('selectedSummary').textContent = shortAddress + (saved ? ' · Saved reference' : '') + (state.imported ? ' · Imported SVG' : '');
    $('returnToCollection').hidden = !state.imported;
    $('focusArt').innerHTML = artwork(state.address);
    $('focusArt').setAttribute('aria-label', (saved ? 'Saved reference' : 'Score') + ' for ' + state.address);
    $('focusTitle').textContent = saved ? 'Saved reference' : 'A shared score';
    $('focusDescription').textContent = saved ? 'The earlier composition, kept for comparison.' : 'Repeated phrases, pauses and sustained bars.';
    $('focusAddress').textContent = state.address;
    $('baselineArt').innerHTML = artwork(state.address, state.treatment, true);
    $('baselineArt').setAttribute('aria-label', 'Saved reference for ' + state.address);
    $('collectionArt').innerHTML = artwork(state.address, state.treatment, false);
    $('collectionArt').setAttribute('aria-label', 'Current score for ' + state.address);
    $('comparisonTitle').textContent = 'Current score';
    $('comparisonResult').textContent = 'Repeated phrases with measured rests';
    $('compareAddress').textContent = state.address;
  }
  function stopAudio() {
    const wasPlaying = !!audioContext;
    audioRun++;
    clearTimeout(audioTimer);
    audioTimer = 0;
    for (const oscillator of audioNodes) { try { oscillator.stop(); } catch (_) {} }
    audioNodes = [];
    if (audioContext) { audioContext.close().catch(() => {}); audioContext = null; }
    $('listen').textContent = 'Listen';
    $('listen').setAttribute('aria-pressed', 'false');
    if (wasPlaying) status();
  }
  function select(address, imported = null) {
    const normalized = C.normalizeAddress(address);
    stopAudio();
    state.address = normalized;
    state.imported = imported;
    $('addressInput').value = normalized;
    $('addressInput').removeAttribute('aria-invalid');
    renderSelected();
    document.querySelectorAll('.piece').forEach(button => button.setAttribute('aria-pressed', String(button.dataset.address === normalized)));
    status();
  }
  function setView(view, preserveImport = false) {
    stopAudio();
    state.view = view;
    if (!preserveImport) state.imported = null;
    $('collectionView').hidden = view === 'compare';
    $('compareView').hidden = view !== 'compare';
    document.querySelectorAll('[data-view]').forEach(button => button.setAttribute('aria-pressed', String(button.dataset.view === view)));
    renderSelected();
    if (view !== 'compare') renderCollection().catch(error => status(error.message, true));
  }
  function scrollTo(element) {
    element.scrollIntoView({ behavior: window.matchMedia('(prefers-reduced-motion: reduce)').matches ? 'auto' : 'smooth', block: 'start' });
  }
  async function renderCollection() {
    const run = ++renderRun, grid = $('collectionGrid');
    const source = state.dataset, batch = state.batch, treatment = state.treatment;
    const addresses = source === 'original' ? originals.slice() : C.corpus(100, batch);
    const saved = state.view === 'saved';
    grid.classList.toggle('large-set', source === 'unselected');
    grid.setAttribute('aria-busy', 'true');
    $('collectionTitle').textContent = source === 'original' ? 'Original addresses' : 'Unselected addresses';
    $('collectionStats').textContent = 'Rendering this set…';
    const fragment = document.createDocumentFragment();
    for (let index = 0; index < addresses.length; index++) {
      if (run !== renderRun) return;
      const address = addresses[index];
      const button = document.createElement('button');
      button.type = 'button';
      button.className = 'piece';
      button.dataset.address = address;
      button.setAttribute('aria-label', 'Inspect ' + (saved ? 'saved reference for ' : 'score for ') + address);
      button.setAttribute('aria-pressed', String(address === state.address));
      const art = document.createElement('div');
      art.className = 'art';
      art.innerHTML = artwork(address, treatment, saved);
      art.setAttribute('aria-hidden', 'true');
      const caption = document.createElement('span');
      caption.className = 'piece-label';
      caption.textContent = address.slice(0, 10);
      caption.title = address;
      button.append(art, caption);
      button.addEventListener('click', () => {
        try { select(address); scrollTo($('focusArt')); }
        catch (error) { status(error.message, true); }
      });
      fragment.append(button);
      if (index % 12 === 11) await new Promise(requestAnimationFrame);
    }
    if (run !== renderRun) return;
    grid.replaceChildren(fragment);
    grid.setAttribute('aria-busy', 'false');
    grid.querySelectorAll('.piece').forEach(button => button.setAttribute('aria-pressed', String(button.dataset.address === state.address)));
    const prefix = source === 'original' ? 'The same 12 reference addresses' : 'Set ' + (batch + 1) + ' · 100 unselected addresses';
    $('collectionStats').textContent = prefix + (saved ? ' · Saved references' : '');
  }
  function download(blob, name) {
    const url = URL.createObjectURL(blob), anchor = document.createElement('a');
    anchor.href = url;
    anchor.download = name;
    document.body.append(anchor);
    anchor.click();
    anchor.remove();
    setTimeout(() => URL.revokeObjectURL(url), 1000);
  }
  function filename(extension) {
    return 'actions-score-' + state.address.slice(2, 10) + '-' + state.treatment + (state.view === 'saved' ? '-original' : '') + '.' + extension;
  }
  async function savePNG() {
    const button = $('downloadPNG'), name = filename('png');
    button.disabled = true;
    status('Preparing a 1600 × 2240 image…');
    let url = null;
    try {
      const svg = artwork(state.address);
      url = URL.createObjectURL(new Blob([svg], { type: 'image/svg+xml' }));
      const image = new Image();
      image.src = url;
      await image.decode();
      const canvas = document.createElement('canvas');
      canvas.width = 1600;
      canvas.height = 2240;
      const context = canvas.getContext('2d');
      if (!context) throw Error('The image could not be exported.');
      context.drawImage(image, 0, 0, 1600, 2240);
      const blob = await new Promise(resolve => canvas.toBlob(resolve, 'image/png'));
      if (!blob) throw Error('The image could not be exported.');
      download(blob, name);
      status('Saved at 1600 × 2240.');
    } catch (error) { status(error.message || 'The image could not be exported.', true); }
    finally { if (url) URL.revokeObjectURL(url); button.disabled = false; }
  }
  async function listen() {
    if (audioContext) { stopAudio(); return; }
    try {
      const Audio = window.AudioContext || window.webkitAudioContext;
      if (!Audio) throw Error('Audio is not supported in this browser.');
      const run = ++audioRun, context = new Audio(), score = C.events(state.address);
      audioContext = context;
      await context.resume();
      if (run !== audioRun) return;
      const master = context.createGain();
      master.gain.value = .22;
      master.connect(context.destination);
      const start = context.currentTime + .08;
      for (const note of score.notes) {
        const oscillator = context.createOscillator(), gain = context.createGain();
        const onset = start + Math.max(0, note.time), duration = Math.max(.07, note.duration);
        const velocity = Math.max(.01, Math.min(.75, note.velocity || .3));
        oscillator.type = 'sine';
        oscillator.frequency.value = 440 * Math.pow(2, (note.midi - 69) / 12);
        gain.gain.setValueAtTime(.0001, onset);
        gain.gain.exponentialRampToValueAtTime(velocity, onset + .012);
        gain.gain.exponentialRampToValueAtTime(.0001, onset + duration + .12);
        oscillator.connect(gain);
        gain.connect(master);
        oscillator.start(onset);
        oscillator.stop(onset + duration + .15);
        audioNodes.push(oscillator);
      }
      $('listen').textContent = 'Stop';
      $('listen').setAttribute('aria-pressed', 'true');
      audioTimer = setTimeout(() => { if (run === audioRun) stopAudio(); }, (score.duration + .5) * 1000);
      status(state.view === 'saved' ? 'Playing the current interpretation of this address.' : 'Playing the selected score.');
    } catch (error) { stopAudio(); status(error.message || 'Audio could not start.', true); }
  }
  async function readSVG() {
    const file = $('importFile').files[0];
    if (!file) return;
    try {
      if (file.size > 1000000) throw Error('Choose an exported score SVG smaller than 1 MB.');
      const raw = (await file.text()).trim();
      let recovered, saved = false;
      try {
        recovered = C.recoverSVG(raw);
      } catch (currentError) {
        try {
          const address = Reference.recoverSVG(raw);
          const treatment = ['neutral', 'bw', 'wb'].find(value => Reference.render(address, value) === raw);
          if (!treatment) throw Error('The saved reference does not reproduce this SVG.');
          recovered = { address, treatment };
          saved = true;
        } catch (_) {
          throw currentError;
        }
      }
      state.treatment = recovered.treatment;
      $('treatment').value = recovered.treatment;
      state.view = saved ? 'saved' : 'collection';
      select(recovered.address, saved ? 'saved' : 'current');
      setView(state.view, true);
      scrollTo($('focusArt'));
      status('Recovered the address from this SVG.');
    } catch (error) { status(error.message || 'This SVG could not be read.', true); }
    finally { $('importFile').value = ''; }
  }
  async function saveGIF() {
    if (gifController) return;
    const controller = new AbortController();
    gifController = controller;
    const treatment = state.treatment, batch = state.batch, addresses = C.corpus(100, batch);
    $('downloadGIF').disabled = true;
    $('cancelGIF').hidden = false;
    $('cancelGIF').disabled = false;
    $('gifProgressArea').hidden = false;
    $('gifProgress').value = 0;
    $('gifStatus').textContent = 'Preparing 100 outputs…';
    try {
      const blob = await window.ScoreGIF.encodeSequence(addresses.length,
        index => C.raster(addresses[index], treatment, {}, 1600), {
          width: 1600, delay: 200, signal: controller.signal,
          onProgress(done, total) {
            $('gifProgress').value = done / total * 100;
            $('gifStatus').textContent = done + ' of ' + total + ' outputs';
          }
        });
      download(blob, 'actions-score-loop-' + (batch + 1) + '-' + treatment + '-1600.gif');
      $('gifStatus').textContent = 'Saved 100 outputs at 1600 × 2240. The sequence repeats every 20 seconds.';
    } catch (error) {
      $('gifStatus').textContent = error.name === 'AbortError' ? 'Export cancelled.' : error.message || 'The GIF could not be exported.';
    } finally {
      gifController = null;
      $('downloadGIF').disabled = false;
      $('cancelGIF').hidden = true;
    }
  }

  $('addressForm').addEventListener('submit', event => {
    event.preventDefault();
    try { select($('addressInput').value.trim()); }
    catch (error) { status(error.message, true); $('addressInput').setAttribute('aria-invalid', 'true'); $('addressInput').focus(); }
  });
  document.querySelectorAll('[data-view]').forEach(button => button.addEventListener('click', () => {
    try { setView(button.dataset.view); } catch (error) { status(error.message, true); }
  }));
  $('compareSelected').addEventListener('click', () => { setView('compare'); scrollTo($('compareView')); });
  $('returnToCollection').addEventListener('click', () => {
    try { select(state.address); setView('collection'); } catch (error) { status(error.message, true); }
  });
  $('treatment').addEventListener('change', () => {
    stopAudio();
    state.treatment = $('treatment').value;
    try { renderSelected(); renderCollection().catch(error => status(error.message, true)); status(); }
    catch (error) { status(error.message, true); }
  });
  $('dataset').addEventListener('change', () => {
    state.dataset = $('dataset').value;
    try { select(state.address); renderCollection().catch(error => status(error.message, true)); }
    catch (error) { status(error.message, true); }
  });
  $('nextSet').addEventListener('click', () => {
    state.batch++;
    state.dataset = 'unselected';
    $('dataset').value = 'unselected';
    try { select(C.corpus(1, state.batch)[0]); renderCollection().catch(error => status(error.message, true)); }
    catch (error) { status(error.message, true); }
  });
  $('downloadSVG').addEventListener('click', () => {
    try {
      download(new Blob([artwork(state.address)], { type: 'image/svg+xml' }), filename('svg'));
      status('Saved the selected SVG.');
    } catch (error) { status(error.message, true); }
  });
  $('downloadPNG').addEventListener('click', savePNG);
  $('listen').addEventListener('click', listen);
  $('importSVG').addEventListener('click', () => $('importFile').click());
  $('importFile').addEventListener('change', readSVG);
  $('downloadGIF').addEventListener('click', saveGIF);
  $('cancelGIF').addEventListener('click', () => {
    if (!gifController) return;
    $('cancelGIF').disabled = true;
    $('gifStatus').textContent = 'Cancelling…';
    gifController.abort();
  });
  window.addEventListener('pagehide', () => { stopAudio(); if (gifController) gifController.abort(); });
  try {
    if (!C || !Reference || !originals.length) throw Error('The score renderer is unavailable.');
    let initial = originals[2] || originals[0];
    const requested = new URLSearchParams(location.search).get('address');
    if (requested) { try { initial = C.normalizeAddress(requested); } catch (_) {} }
    select(initial);
    renderCollection().catch(error => status(error.message, true));
  } catch (error) { status('The collection could not load. ' + error.message, true); }
})();
