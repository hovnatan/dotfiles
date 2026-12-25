// Liquid Glass behind a panel, drawn by a process of our own (scripts/macos/
// glass_backdrop.swift), as Hammerspoon 2 has none to draw. One at a time:
//
//   glass.place({ x, y, w, h }, radius)   behind the panel at that frame, not yet seen
//   glass.show()                          seen, at once
//   glass.hide()
const PROGRAM = `${hs.fs.homeDirectory()}/.local/share/hammerspoon2/glass_backdrop`;
const BUILD = '~/.dotfiles/scripts/macos/build_glass_backdrop.sh';

const log = require('./event_log.js').create('glass');
const { fail, guarded } = require('./failure.js').create('glass', log);

let helper = null;

function start() {
  if (!hs.fs.exists(PROGRAM)) fail(`the glass helper is not built; run ${BUILD}`);
  let errors = '';
  helper = hs.task.create(
    PROGRAM,
    [],
    (code) => {
      helper = null;
      // Started again by the next place().
      guarded(() => fail(`the glass helper ended (${code}): ${errors.trim()}`));
    },
    null,
    (stream, text) => {
      if (stream === 'stderr') errors += text;
    },
  );
  helper.start();
  log(`helper started (pid ${helper.pid})`);
}

function tell(command) {
  if (!helper) start();
  helper.sendInput(`${JSON.stringify(command)}\n`);
}

start();

module.exports = {
  place: ({ x, y, w, h }, radius) => tell({ cmd: 'place', x, y, w, h, radius }),
  show: () => tell({ cmd: 'show' }),
  hide: () => tell({ cmd: 'hide' }),
};
