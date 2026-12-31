// Hammerspoon 2's eye-break timing: a video that hides the edge tab, and a due break
// snoozed or cancelled.
const { test, finish } = require('./node_runner.js');
const {
  load,
  core,
  view,
  at,
  eq,
  start,
  reloaded,
  tick,
  work,
  expect,
  edgeTabLine,
} = require('./hs2_eye_breaks_harness.js');
const saved = load('eye_breaks_saved.js');

let asked = 0;
const chrome = () => {
  asked += 1;
  return 'Google Chrome';
};

test('watching is not rest', () => {
  const s = start();
  work(s, at(0), at(10));
  asked = 0;
  expect(
    work(s, at(10), at(30), { idleSince: at(10), watching: chrome }),
    'edge_tab_hidden@900 edge_tab_glimpse@900 watching@900 edge_tab_glimpse@1800',
  );
  eq(asked, 181, 'asked once a tick from 5 min idle on (181 ticks), not before: times asked');
  let v = view.at(s, at(30));
  eq(v.idle, null, '20 min without input under a video is not idle time: idle');
  eq(v.since, 1800, 'the clock ran through the video: since');
  eq(v.due, 'short', 'so a break is due');
  eq(v.watched.app, 'Google Chrome', 'the view says who held the clock');
  eq(v.watched.from, at(10), 'from when');
  eq(v.watched.to, at(30), 'to when');
  expect(work(s, at(30), at(34, 55), { idleSince: at(10) }), 'edge_tab_unhidden@1805 watching_ended@1805');
  v = view.at(s, at(34, 55));
  eq(v.since, 2095, '4 min 55 s after the video the clock still runs: since');
  eq(v.idle, '4m', "and the idle time counts from the video's end, not the 24 min since a key");
  expect(work(s, at(34, 55), at(35), { idleSince: at(10) }), '');
  eq(view.at(s, at(35)).since, 0, '5 min after the video it is rest: since');
  const events = work(s, at(35), at(35, 5));
  expect(events, 'returned@2105');
  eq(events[0].away, 305, "away counts from the video's end: away");
  eq(view.at(s, at(35, 5)).watched, null, 'after a rest the old stretch explains nothing: watched');
});

test('watching, then input', () => {
  const s = start();
  work(s, at(0), at(10));
  work(s, at(10), at(16), { idleSince: at(10), watching: chrome });
  expect(work(s, at(16), at(16, 5), { watching: chrome }), 'watching_ended@965');
  const v = view.at(s, at(16, 5));
  eq(v.since, 965, 'no rest came of it: since');
  eq(v.watched?.to, at(16), 'the stretch is still shown once it is over: its end');
});

test('a video hides the edge tab', () => {
  const s = start();
  work(s, at(0), at(20));
  eq(edgeTabLine(view.at(s, at(20))), '+5m short', 'the edge tab, 5 min overdue, before the video');
  asked = 0;
  expect(work(s, at(20), at(22), { watching: chrome }), 'edge_tab_hidden@1205');
  eq(asked, 24, 'asked once a tick while the edge tab is wanted: times asked');
  let v = view.at(s, at(22));
  eq(edgeTabLine(v), 'hidden', 'the edge tab over the video');
  eq(v.hiddenBy, 'Google Chrome', 'the app the menu names');
  eq(v.due, 'short', 'the break is as due');
  eq(v.title, '+7m', 'and the title counts on');
  expect(work(s, at(22), at(22, 5)), 'edge_tab_unhidden@1325');
  v = view.at(s, at(22, 5));
  eq(edgeTabLine(v), '+7m short', 'the edge tab is back when the video ends');
  eq(v.hiddenBy, null, 'and nothing hides it');
  core.setEdgeTab(s, false);
  asked = 0;
  expect(work(s, at(22, 5), at(23), { watching: chrome }), '');
  eq(asked, 0, 'not asked with the edge tab switched off: times asked');
  core.setEdgeTab(s, true);
  work(s, at(23), at(23, 5), { watching: chrome });
  core.dueBreakNow(s, at(23, 5));
  expect(work(s, at(23, 5), at(23, 10), { watching: chrome }), 'edge_tab_unhidden@1390');
  core.closeBreak(s, at(23, 10));
  expect(work(s, at(23, 10), at(23, 15), { watching: chrome }), 'edge_tab_hidden@1395');
});

test('a glimpse of the edge tab under a video', () => {
  const s = start();
  work(s, at(0), at(20));
  expect(work(s, at(20), at(34, 55), { watching: chrome }), 'edge_tab_hidden@1205');
  eq(edgeTabLine(view.at(s, at(34, 55))), 'hidden', 'down for 14 min 55 s: the edge tab');
  expect(tick(s, at(35), { watching: chrome }), 'edge_tab_glimpse@2100');
  let v = view.at(s, at(35));
  eq(edgeTabLine(v), '+20m short', 'the edge tab at the glimpse');
  eq(v.glimpse, true, 'which asks for ticks by the second: glimpse');
  eq(v.hiddenBy, 'Google Chrome', 'the menu still names the app');
  for (let second = 1; second <= 4; second += 1) {
    expect(tick(s, at(35, second), { watching: chrome }), '');
  }
  eq(edgeTabLine(view.at(s, at(35, 4))), '+20m short', 'still up 4 s in');
  expect(tick(s, at(35, 5), { watching: chrome }), '');
  v = view.at(s, at(35, 5));
  eq(edgeTabLine(v), 'hidden', 'down again after 5 s');
  eq(v.glimpse, false, 'and the slow ticks are back: glimpse');
  expect(work(s, at(35, 5), at(49, 55), { watching: chrome }), '');
  expect(tick(s, at(50), { watching: chrome }), 'edge_tab_glimpse@3000');
  expect(tick(s, at(50, 2)), 'edge_tab_unhidden@3002');
  v = view.at(s, at(50, 2));
  eq(edgeTabLine(v), '+35m short', 'the edge tab after the film');
  eq(v.glimpse, false, 'is no glimpse');
  eq(edgeTabLine(view.at(s, at(50, 30))), '+35m short', 'and is still up half a minute on');
  expect(work(s, at(50, 2), at(64, 57), { watching: chrome }), 'edge_tab_hidden@3007');
  expect(tick(s, at(65, 2), { watching: chrome }), 'edge_tab_glimpse@3902');
  core.dueBreakNow(s, at(65, 3));
  expect(tick(s, at(65, 4), { watching: chrome }), 'edge_tab_unhidden@3904');
  eq(view.at(s, at(65, 4)).glimpse, false, 'no glimpse under a break screen');
  core.closeBreak(s, at(65, 5));
  expect(work(s, at(65, 5), at(80), { watching: chrome }), 'edge_tab_hidden@3910');
  eq(edgeTabLine(view.at(s, at(80))), 'hidden', '14 min 58 s after the last glimpse began: the edge tab');
  expect(work(s, at(80), at(80, 10), { watching: chrome }), 'edge_tab_glimpse@4805');
  eq(edgeTabLine(view.at(s, at(80, 5))), '+5m long', 'the edge tab at a glimpse with the long break due');
  core.setEdgeTab(s, false);
  expect(work(s, at(80, 10), at(100), { watching: chrome }), 'edge_tab_unhidden@4815');
  eq(edgeTabLine(view.at(s, at(100))), 'hidden', 'switched off, no glimpse in 20 min: the edge tab');
});

test('due under a video', () => {
  const s = start();
  work(s, at(0), at(74));
  eq(edgeTabLine(view.at(s, at(74))), '+59m short', 'the edge tab was up a minute before the film');
  core.breakNow(s, at(74));
  expect(work(s, at(74), at(74, 30)), 'break_done@4470');
  expect(work(s, at(74, 30), at(76), { watching: chrome }), 'edge_tab_hidden@4500 edge_tab_glimpse@4500');
  eq(edgeTabLine(view.at(s, at(75))), '+0m long', 'the edge tab as the long break comes due');
  eq(edgeTabLine(view.at(s, at(75, 5))), 'hidden', 'and 5 s later');
});

test('watching is asked only when idle', () => {
  const s = start();
  asked = 0;
  work(s, at(0), at(10), { watching: chrome });
  work(s, at(10), at(11), { idle: 600, locked: true, watching: chrome });
  work(s, at(20) - 5, at(20), { idle: 600, watching: chrome });
  eq(asked, 0, 'not asked while typing, locked, or just woken: times asked');
  eq(view.at(s, at(20)).since, 0, 'a lock and a sleep are rest whatever plays: since');
});

test('a due break snoozed', () => {
  const s = start();
  work(s, at(0), at(5));
  eq(core.snooze(s, at(5)), false, 'with no break due there is nothing to snooze: snooze');
  eq(view.at(s, at(5)).title, '10m', 'and nothing changed: title');
  work(s, at(5), at(20));
  eq(edgeTabLine(view.at(s, at(20))), '+5m short', 'the edge tab before it');
  eq(core.snooze(s, at(20)), true, 'a due break is snoozed: snooze');
  let v = view.at(s, at(20));
  eq(v.due, null, 'no break is due after it');
  eq(edgeTabLine(v), 'hidden', 'so the edge tab is down');
  eq(v.title, '10m', 'and the title counts down to its end');
  eq(v.shortWhen, 'due in 10m', "as the menu's line does");
  eq(v.snoozed, '10m', "and the menu's greyed-out item: snoozed");
  eq(v.since, 1200, 'but it was no rest: since');
  expect(work(s, at(20), at(30)), '');
  eq(view.at(s, at(29, 59)).title, '1m', 'a second before its end: title');
  v = view.at(s, at(30));
  eq(edgeTabLine(v), '+15m short', 'then the break is as overdue as it really is');
  eq(v.snoozed, null, 'and nothing is snoozed');
  core.snooze(s, at(30));
  work(s, at(30), at(35));
  core.breakNow(s, at(35));
  expect(work(s, at(35), at(35, 30)), 'break_done@2130');
  eq(view.at(s, at(38)).title, '13m', "inside the snooze the rest's 15 min count: title");
});

test('a due break snoozed for 30 min', () => {
  const s = start();
  work(s, at(0), at(20));
  eq(core.snooze(s, at(20), true), true, 'a due break is snoozed: snooze');
  const v = view.at(s, at(20));
  eq(edgeTabLine(v), 'hidden', 'the edge tab is down');
  eq(v.title, '30m', "and the title counts down the long snooze's 30 min");
  eq(v.snoozed, '30m', "as the menu's item does: snoozed");
  eq(v.since, 1200, 'and it was no rest either: since');
  expect(work(s, at(20), at(50)), '');
  eq(view.at(s, at(49, 59)).title, '1m', 'a second before its end: title');
  eq(edgeTabLine(view.at(s, at(50))), '+35m short', 'then the break is as overdue as it really is');
  core.snooze(s, at(50));
  eq(view.at(s, at(50)).snoozed, '10m', 'a snooze after a long one runs 10 min: snoozed');
});

test('the long break snoozed', () => {
  const s = start();
  work(s, at(0), at(77));
  eq(edgeTabLine(view.at(s, at(77))), '+2m long', 'the edge tab before it');
  eq(view.at(s, at(77)).overdueMinutes, 2, "by the long break's time, not the short one's 62 min: overdueMinutes");
  core.snooze(s, at(77), true);
  const v = view.at(s, at(77));
  eq(v.title, '30m', 'the title after it');
  eq(v.longWhen, 'due in 30m', "the menu's line for the long break");
  eq(v.shortWhen, 'due in 30m', 'and for the short one, which was due too');
  eq(edgeTabLine(view.at(s, at(107))), '+32m long', '30 min on the long one is back');
});

test('a snooze that ends before a glimpse would come shows the edge tab over a video', () => {
  const s = start({ snoozeFor: core.defaults.glimpseEvery / 3 });
  work(s, at(0), at(20));
  core.snooze(s, at(20));
  expect(work(s, at(20), at(26), { watching: chrome }), 'edge_tab_hidden@1500 edge_tab_glimpse@1500');
});

test('a due break cancelled', () => {
  const s = start();
  work(s, at(0), at(5));
  eq(core.cancel(s, at(5)).due, null, 'with no break due there is nothing to cancel: cancel');
  eq(view.at(s, at(5)).title, '10m', 'and nothing changed: title');
  work(s, at(5), at(20));
  eq(edgeTabLine(view.at(s, at(20))), '+5m short', 'the edge tab before it');
  eq(core.cancel(s, at(20)).due, 'short', 'cancel says which break it was');
  const v = view.at(s, at(20));
  eq(edgeTabLine(v), 'hidden', 'the edge tab is down');
  eq(v.title, '15m', 'and the next break is a whole 15 min on: title');
  eq(v.snoozed, null, 'it is no snooze');
  eq(v.since, 1200, 'and no rest: since');
  expect(work(s, at(20), at(35)), '');
  eq(
    edgeTabLine(view.at(s, at(35))),
    '+0m short',
    "the next break is overdue by its own due time, not the cancelled one's",
  );
  core.breakNow(s, at(35));
  expect(work(s, at(35), at(35, 30)), 'break_done@2130');
  eq(view.at(s, at(40)).title, '11m', 'after a rest the 15 min count from the rest: title');
});

test('the long break cancelled', () => {
  const s = start();
  work(s, at(0), at(77));
  eq(edgeTabLine(view.at(s, at(77))), '+2m long', 'the edge tab before it');
  eq(core.cancel(s, at(77)).due, 'long', 'cancel says which break it was');
  const v = view.at(s, at(77));
  eq(v.title, '15m', 'the short break, due too, went with it: title');
  eq(v.longWhen, 'due in 1h15m', 'and the long one is a whole 75 min on');
  eq(v.sinceLong, 77 * 60, 'with no long rest: since a long rest');
  work(s, at(77), at(92));
  eq(edgeTabLine(view.at(s, at(92))), '+0m short', '15 min on a short break is due');
  eq(core.dueBreakNow(s, at(92)), false, 'and that is the break a click on the edge tab brings');
});

test('a short break cancelled, the long one near', () => {
  const s = start();
  work(s, at(0), at(70));
  eq(core.cancel(s, at(70)).due, 'short', 'the short break is the due one');
  eq(view.at(s, at(70)).title, '5m', 'the long break is due when it was: title');
  expect(work(s, at(70), at(75), { watching: chrome }), 'edge_tab_hidden@4500 edge_tab_glimpse@4500');
  eq(edgeTabLine(view.at(s, at(75))), '+0m long', 'and shows the moment it comes due');
});

test('a break cancelled under its screen', () => {
  const s = start();
  work(s, at(0), at(20));
  core.dueBreakNow(s, at(20));
  let { due: which, rested } = core.cancel(s, at(20, 5));
  eq(which, 'short', 'the break on screen is the one cancelled');
  eq(rested, false, '5 s up is rest');
  let v = view.at(s, at(20, 5));
  eq(v.breakScreen, null, 'the screen is down');
  eq(v.due, null, 'and no break is due');
  work(s, at(21), at(100));
  core.dueBreakNow(s, at(100));
  ({ due: which, rested } = core.cancel(s, at(100, 40)));
  eq(which, 'long', 'the long break is cancelled');
  eq(rested, true, '40 s up is a short rest');
  v = view.at(s, at(100, 40));
  eq(v.since, 0, 'the rest clock restarts: since');
  eq(v.longWhen, 'due in 1h15m', 'the long one is due a whole interval on');
  core.breakNow(s, at(105));
  ({ due: which, rested } = core.cancel(s, at(105, 5)));
  eq(which, null, 'none was due: nothing is cancelled');
  eq(rested, false, '5 s up is rest');
  eq(view.at(s, at(105, 5)).breakScreen, null, 'and the screen is down');
});

test('a snoozed break is not cancelled', () => {
  const s = start();
  work(s, at(0), at(20));
  core.snooze(s, at(20));
  eq(core.cancel(s, at(21)).due, null, 'a snoozed break is not due, so there is none to cancel');
});

test('a snooze outlasts a reload', () => {
  const s = start();
  work(s, at(0), at(20));
  const unsnoozed = saved.of(s);
  core.snooze(s, at(20), true);
  eq(saved.sameButTick(unsnoozed, saved.of(s)), false, 'a snooze is a change to write: same');
  work(s, at(20), at(25));
  const v = reloaded(s, at(25, 2));
  eq(v.snoozed, '25m', 'after a reload the snooze runs on: snoozed');
  eq(edgeTabLine(v), 'hidden', 'and the edge tab is down');
});

test('a cancel outlasts a reload', () => {
  const s = start();
  work(s, at(0), at(77));
  const uncancelled = saved.of(s);
  core.cancel(s, at(77));
  eq(saved.sameButTick(uncancelled, saved.of(s)), false, 'a cancel is a change to write: same');
  let v = reloaded(s, at(77, 2));
  eq(v.title, '15m', 'after a reload the short break is due when the cancel put it: title');
  eq(v.longWhen, 'due in 1h15m', 'and the long one');
  v = reloaded(s, at(82));
  eq(v.title, '15m', 'a rest after the cancel is what the short break counts from: title');
  eq(v.longWhen, 'due in 1h10m', 'the long one from its cancel still');
});

finish();
