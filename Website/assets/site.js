const gallery = document.querySelector('[data-gallery]');
if (gallery) {
  const controls = gallery.querySelector('.capture-tabs');
  const buttons = [...controls.querySelectorAll('button[data-capture]')];
  const figures = gallery.querySelectorAll('[data-platform]');

  function select(platform) {
    gallery.dataset.active = platform;
    for (const figure of figures) figure.hidden = figure.dataset.platform !== platform;
    for (const button of buttons) {
      button.setAttribute('aria-pressed', String(button.dataset.capture === platform));
    }
  }

  for (const button of buttons) {
    button.addEventListener('click', () => select(button.dataset.capture));
  }
  select(buttons[0].dataset.capture);
  controls.hidden = false;
}

// Each licence block becomes a modal gate, opened by its matching button.
// Without JavaScript the block stays inline, so the licence still precedes the link.
if (typeof HTMLDialogElement !== 'undefined' && HTMLDialogElement.prototype.showModal) {
  for (const licence of document.querySelectorAll('[data-licence]')) {
    const openButton = document.querySelector(`[data-licence-open="${licence.id}"]`);
    if (!openButton) continue;
    const dialog = document.createElement('dialog');
    dialog.className = 'asset-dialog';
    dialog.setAttribute('aria-labelledby', licence.querySelector('h3').id);
    dialog.setAttribute('aria-describedby', licence.querySelector('p').id);
    licence.before(dialog);
    dialog.append(licence);

    const cancelButton = licence.querySelector('[data-licence-cancel]');
    openButton.hidden = false;
    cancelButton.hidden = false;
    cancelButton.autofocus = true;
    openButton.addEventListener('click', () => dialog.showModal());
    cancelButton.addEventListener('click', () => dialog.close());
    licence.querySelector('a').addEventListener('click', () => dialog.close());
  }
}

window.addEventListener('pageswap', event => {
  if (!event.viewTransition) return;

  const destination = event.activation?.entry?.url;
  const next = destination && new URL(destination).pathname;
  const trails = ['/', '/lemmings'];
  if (!trails.includes(location.pathname) || !trails.includes(next) || next === location.pathname) {
    event.viewTransition.skipTransition();
  }
});

// Both views share one encoded frame, so playback and dragging cannot drift.
for (const comparison of document.querySelectorAll('[data-graphics-compare]')) {
  const stage = comparison.querySelector('[data-compare-stage]');
  const controls = comparison.querySelector('[data-compare-controls]');
  const fallback = comparison.querySelector('[data-compare-fallback]');
  const canvas = stage.querySelector('canvas');
  const image = stage.querySelector('img');
  const video = stage.querySelector('video');
  const slider = stage.querySelector('input');
  const button = controls.querySelector('[data-compare-play]');
  const status = controls.querySelector('[data-compare-status]');
  const context = canvas.getContext('2d', {alpha: false});
  if (!context) continue;

  const {width, height} = canvas;
  let frameID = null;
  let pointerID = null;
  let pointerOrigin = null;
  function draw() {
    const playingImage = video.readyState >= 2 && video.videoWidth === width * 2;
    const frame = playingImage ? video : image;
    if (!playingImage && !image.naturalWidth) return;
    const split = Math.round(width * Number(slider.value) / 100);
    context.imageSmoothingEnabled = false;
    if (split) context.drawImage(frame, 0, 0, split, height, 0, 0, split, height);
    if (split < width) context.drawImage(frame, width + split, 0, width - split, height, split, 0, width - split, height);
    stage.style.setProperty('--compare-split', slider.value + '%');
    slider.setAttribute('aria-valuetext', (100 - Number(slider.value)) + '% Macintosh + HR');
  }
  function animate() {
    draw();
    frameID = video.paused ? null : requestAnimationFrame(animate);
  }
  function updatePointer(event) {
    const rect = stage.getBoundingClientRect();
    slider.value = String(Math.round(Math.max(0, Math.min(100, (event.clientX - rect.left) / rect.width * 100))));
    draw();
  }
  slider.addEventListener('input', draw);
  slider.addEventListener('pointerdown', event => {
    if (!event.isPrimary || event.button !== 0) return;
    // Keep native range keyboard handling, but map pointer position to the full image.
    event.preventDefault();
    slider.focus({preventScroll: true});
    pointerID = event.pointerId;
    pointerOrigin = [event.clientX, event.clientY];
    slider.setPointerCapture(pointerID);
    if (event.pointerType === 'mouse') updatePointer(event);
  });
  slider.addEventListener('pointermove', event => {
    if (pointerID !== event.pointerId || !pointerOrigin) return;
    if (event.pointerType !== 'mouse' && Math.abs(event.clientX - pointerOrigin[0]) < Math.abs(event.clientY - pointerOrigin[1])) return;
    updatePointer(event);
  });
  slider.addEventListener('pointerup', event => {
    if (pointerID !== event.pointerId) return;
    if (event.pointerType === 'mouse' || Math.abs(event.clientX - pointerOrigin[0]) >= Math.abs(event.clientY - pointerOrigin[1])) updatePointer(event);
    pointerID = null;
    pointerOrigin = null;
  });
  slider.addEventListener('lostpointercapture', () => { pointerID = null; pointerOrigin = null; });
  video.addEventListener('loadeddata', draw);
  video.addEventListener('play', () => {
    button.textContent = 'Pause comparison';
    status.textContent = '';
    if (frameID === null) frameID = requestAnimationFrame(animate);
  });
  video.addEventListener('pause', () => {
    if (frameID !== null) cancelAnimationFrame(frameID);
    frameID = null;
    draw();
    button.textContent = 'Play comparison';
  });
  button.addEventListener('click', () => {
    if (video.paused) {
      video.play().catch(() => {
        status.textContent = 'The comparison could not play. The still frame is available.';
        fallback.hidden = false;
      });
    } else {
      video.pause();
    }
  });
  const show = () => {
    draw();
    stage.hidden = controls.hidden = false;
    fallback.hidden = true;
  };
  if (image.complete && image.naturalWidth) show();
  else image.addEventListener('load', show, {once: true});
}

// Only the first-party public aggregate route is requested. No cookies,
// identifiers, analytics, geolocation, third-party scripts or invented ranks.
const rescueBoard = document.querySelector('[data-country-board]');
if (rescueBoard) {
  const total = rescueBoard.querySelector('[data-rescue-total]');
  const unassigned = rescueBoard.querySelector('[data-rescue-unattributed]');
  const small = rescueBoard.querySelector('[data-rescue-small]');
  const status = rescueBoard.querySelector('[data-rescue-status]');
  const table = rescueBoard.querySelector('[data-rescue-table]');
  const rows = rescueBoard.querySelector('[data-rescue-rows]');
  const refresh = rescueBoard.querySelector('[data-rescue-refresh]');
  const format = new Intl.NumberFormat();
  let names;
  try { names = new Intl.DisplayNames([document.documentElement.lang || 'en-AU'], {type: 'region'}); } catch {}
  const isCount = n => Number.isSafeInteger(n) && n >= 0;
  function validBoard(board) {
    if (!board || ![board.saved, board.unattributed, board.smallCountryRescues, board.minimumCountryRescues].every(isCount) ||
        board.minimumCountryRescues < 100 || !Array.isArray(board.countries) || board.countries.length > 249) return false;
    if (new Set(board.countries.map(row => row?.country)).size !== board.countries.length) return false;
    return board.countries.every(row => row && /^[A-Z]{2}$/.test(row.country) && isCount(row.saved) && row.saved >= board.minimumCountryRescues)
      && board.unattributed + board.smallCountryRescues + board.countries.reduce((sum,row) => sum + row.saved,0) === board.saved;
  }
  function countryName(code) {
    try { return names?.of(code) ?? code; } catch { return code; }
  }
  let loading = false;
  async function loadRescues() {
    if (loading) return;
    loading = true; refresh.disabled = true; status.textContent = 'Fetching the real rescue counter…';
    try {
      const response = await fetch('/api/rescue-countries', {method:'GET', credentials:'omit', cache:'no-store', redirect:'error'});
      if (!response.ok) throw new Error('Counter unavailable');
      const body = await response.json();
      if (!validBoard(body)) throw new Error('Invalid rescue totals');
      total.textContent = format.format(body.saved);
      unassigned.textContent = format.format(body.unattributed);
      small.textContent = format.format(body.smallCountryRescues);
      rows.replaceChildren();
      let rank = 0, previous = -1;
      body.countries.slice().sort((a,b) => b.saved-a.saved || a.country.localeCompare(b.country)).forEach((entry,index) => {
        if (entry.saved !== previous) rank = index + 1;
        previous = entry.saved;
        const tr = document.createElement('tr'), rankCell = document.createElement('td'),
              countryCell = document.createElement('th'), amount = document.createElement('td');
        rankCell.textContent = String(rank);
        countryCell.scope = 'row';
        const flag = document.createElement('span');
        flag.className = 'rescue-flag'; flag.setAttribute('aria-hidden','true');
        flag.textContent = String.fromCodePoint(...[...entry.country].map(c => 0x1F1E6 + c.charCodeAt(0) - 65));
        countryCell.append(flag, document.createTextNode(' ' + countryName(entry.country)));
        amount.className = 'rescue-count'; amount.textContent = format.format(entry.saved);
        tr.append(rankCell,countryCell,amount); rows.append(tr);
      });
      table.hidden = body.countries.length === 0;
      status.textContent = body.countries.length ?
        'Live aggregate totals. Equal counts share a rank.' :
        'No country has reached 100 shared rescues yet. These are the real worldwide totals; earlier counts had no country attached.';
    } catch {
      status.textContent = 'The live counter could not be refreshed. No unverified totals are shown.';
      total.textContent = unassigned.textContent = small.textContent = '—';
      rows.replaceChildren(); table.hidden = true;
    } finally { loading = false; refresh.disabled = false; }
  }
  refresh.hidden = false; refresh.addEventListener('click',loadRescues);
  loadRescues();
}
