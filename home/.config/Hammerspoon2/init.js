// Hammerspoon 2's config. Tests: scripts/tests/hs2_test.sh and hud_test.sh. What 2.0.1
// lacks, and what stands in for it: docs/handoffs/2026-11-30-hammerspoon2-migration.md.

if (!hs.permissions.checkAccessibility()) {
  hs.permissions.requestAccessibility();
  throw new Error(
    'Hammerspoon 2 lacks Accessibility: allow it in System Settings > Privacy & Security > ' +
      'System & App Protection Override, then reload',
  );
}

// An app that hangs holds everything here for this long, not macOS's 6 s.
hs.accessibilityTimeout = 1;

// No hs.ipc.start(): any program can run `hs2`, and would act with this app's Accessibility.

require('./event_log.js').prune();
require('./force_us_layout.js');
require('./url_dispatcher.js');
require('./clear_notifications.js');
require('./ghostty_upload.js');
require('./dock_cycle.js');
require('./eye_breaks.js');
require('./mic_mute.js');
require('./hud.js');
require('./cmd_tab.js');
require('./appearance.js');
require('./mpv_night_shift.js');
require('./chrome_names_server.js');
