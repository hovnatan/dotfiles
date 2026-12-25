// A list to pick from, in a panel of its own (panel.js): rows in, the picked row's id out.
// Page and styles: picker.html.
//
//   const ask = picker.create({ onPick: (id) => ..., onCancel: () => ... });
//   ask.show([{ id: 'vm', title: '~/.dotfiles', detail: '3 tabs' }]);
//
// Either way the app before has the keyboard again.
const panel = require('./panel.js');
const theme = require('./ui_theme.js');

const log = require('./event_log.js').create('picker');
const failure = require('./failure.js').create('picker', log);
const { fail, guarded } = failure;

const { sizes } = theme.picker;
const WIDTH_SHARE = 0.32; // of the screen: a long title still fits

function create({ onPick, onCancel }) {
  const view = panel.create({
    name: 'picker',
    page: 'picker.html',
    radius: sizes['shell-radius'],
    log,
    failure,
    handlers: {
      pick({ id }) {
        view.close(`picked ${id}`);
        guarded(onPick, id);
      },
      cancel() {
        view.close('cancelled');
        onCancel();
      },
    },
    onDismiss: onCancel,
  });

  return {
    // In the middle of the screen with the focused window, on the first row.
    show(rows) {
      const bounds = panel.focusedScreen().frame;
      const height = 2 * sizes.pad + rows.length * sizes.row;
      const frame = panel.centered(bounds, Math.floor(bounds.w * WIDTH_SHARE), height);
      view.show({ rows, colors: theme.palette(theme.appearance()), sizes }, frame, (drawn) => {
        if (drawn !== rows.length) fail(`the page rendered ${drawn} rows of ${rows.length}`);
        return `${rows.length} rows`;
      });
    },
  };
}

module.exports = { create };
