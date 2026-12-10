for (const gallery of document.querySelectorAll('[data-gallery]')) {
  const controls = gallery.querySelector('.capture-tabs');
  const buttons = controls.querySelectorAll('button');

  controls.hidden = false;
  controls.addEventListener('click', event => {
    const selected = event.target.closest('button');
    if (!selected) return;

    for (const button of buttons) {
      const active = button === selected;
      button.setAttribute('aria-pressed', String(active));
      document.getElementById(button.getAttribute('aria-controls')).hidden = !active;
    }
  });
}

window.addEventListener('pageswap', event => {
  const transition = event.viewTransition;
  if (!transition) return;

  const destination = event.activation?.entry?.url;
  const productRoutes = ['/', '/lemmings'];
  const routeFor = pathname => pathname.replace(/\/$/, '') || '/';
  const current = routeFor(location.pathname);
  const next = destination && routeFor(new URL(destination).pathname);
  if (!productRoutes.includes(current) || !productRoutes.includes(next) || next === current) {
    transition.skipTransition();
  }
});

const licence = document.getElementById('game-assets-licence');
if (licence && typeof HTMLDialogElement !== 'undefined' && HTMLDialogElement.prototype.showModal) {
  const dialog = document.createElement('dialog');
  dialog.className = 'asset-dialog';
  dialog.setAttribute('aria-labelledby', 'game-assets-title');
  dialog.setAttribute('aria-describedby', 'game-assets-terms');
  licence.before(dialog);
  dialog.append(licence);

  const openButton = document.getElementById('get-game-assets');
  const cancelButton = document.getElementById('cancel-game-assets');
  openButton.hidden = false;
  cancelButton.hidden = false;
  cancelButton.autofocus = true;
  openButton.addEventListener('click', () => dialog.showModal());
  cancelButton.addEventListener('click', () => dialog.close());
  licence.querySelector('a').addEventListener('click', () => dialog.close());
}
