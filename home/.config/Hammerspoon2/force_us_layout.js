// Switch to the U.S. English keyboard whenever the Spotlight panel (Cmd-Space) opens.
// Apps need no such help: macOS remembers the layout of each (System Settings > Keyboard
// > Input Sources), but the panel takes the front app's.
const US = 'com.apple.keylayout.US';
// Siri AI, which owns the Spotlight panel too.
const CAMPO = 'com.apple.campo';

const log = require('./event_log.js').create('force_us_layout');
const { fail, guarded } = require('./failure.js').create('force_us_layout', log);

let campoPid = null;

function useUSLayout() {
  const current = hs.keycodes.currentSourceID();
  if (current === US) return;
  if (!hs.keycodes.setSourceID(US)) {
    fail(`macOS refused the layout ${US}; is it enabled in System Settings > Keyboard?`);
  }
  log(`U.S. layout, was ${current}`);
}

const onFocusedWindow = () => guarded(useUSLayout);

// The panel opens without activating campo; campo focusing a window is the one sign of
// it. No launch event comes for an agent app, so a restarted one is looked for at each
// app switch.
function followCampo() {
  const campo = hs.application.matchingBundleID(CAMPO);
  if (!campo) {
    log(`${CAMPO} is not running; looking again at the next app switch`);
    return;
  }
  if (campo.pid === campoPid) return;
  hs.ax.on(campo.axElement(), 'AXFocusedWindowChanged', onFocusedWindow);
  campoPid = campo.pid;
  log(`watching ${CAMPO} (pid ${campoPid})`);
}

hs.application.on('didActivate', () => guarded(followCampo));
guarded(followCampo);
