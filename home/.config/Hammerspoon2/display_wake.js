// Which apps ask macOS to keep the display awake. A video player does for as long as its
// video plays, a call or a slide show likewise, so eyes are on the screen even with no
// input for minutes.
//
// Chrome's "Video Wake Lock" counts; its "Playing audio" is about system sleep and does
// not: listening is not looking. Nor does a process that is no app, such as caffeinate
// holding the display for an unattended job, or powerd for its own display-off delay.
const DISPLAY = new Set(['PreventUserIdleDisplaySleep', 'NoDisplaySleepAssertion']);

// Apps whose hold says nothing of anyone watching. One that holds for no reason shows in
// the eye breaks' menu as never resting while idle, and belongs here.
const IGNORED = new Set([
  'net.whatsapp.WhatsApp', // for as long as it runs, video or not (18 h on 2026-11-17)
]);

// { app, kind, name }, or null. Of several the first by app and name, for the same holders
// to give the same answer. A call to powerd of about 1 ms.
function watching() {
  const holders = hs.power
    .currentAssertions()
    .filter(({ type }) => DISPLAY.has(type))
    .map(({ pid, name, type }) => ({ app: hs.application.fromPID(pid), kind: type, name: name ?? '' }))
    .filter(({ app }) => app && !IGNORED.has(app.bundleID))
    .map(({ app, kind, name }) => ({ app: app.name, kind, name }));
  const key = ({ app, name }) => `${app}\n${name}`;
  return holders.sort((a, b) => (key(a) < key(b) ? -1 : 1))[0] ?? null;
}

module.exports = { watching };
