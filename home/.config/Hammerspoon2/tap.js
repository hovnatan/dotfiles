// Event taps, and what their handlers read off an event:
//
//   const keys = tap.create([TYPES.keyDown], onKey, failure);   not running yet
//   keys.start(); keys.stop();
//
// The handler returns whether to swallow the event, and holds it up until it does: what
// takes longer goes through failure.js's defer(). One that throws is alerted, and the
// event goes on.
const ORDER = ['fn', 'ctrl', 'alt', 'shift', 'cmd'];

function create(types, handler, { fail, guarded }) {
  const tap = hs.eventtap.addWatcher(types, (event) => {
    let swallow = false;
    guarded(() => {
      swallow = handler(event);
    });
    return swallow ? hs.eventtap.consume : hs.eventtap.emit;
  });
  if (!tap) fail('macOS refused the event tap; is Hammerspoon 2 allowed under Accessibility?');
  return tap;
}

// The modifiers an event has held, as one string in a fixed order: '', 'ctrl', 'shift+cmd'.
// The event's own list also names the side ('leftCtrl') and Caps Lock.
const modsOf = (event) => ORDER.filter((mod) => event.flags.includes(mod)).join('+');

function keycode(name) {
  const code = hs.keycodes.map[name];
  if (code === undefined) throw new Error(`no key code for ${name}`);
  return code;
}

module.exports = { create, modsOf, keycode };
