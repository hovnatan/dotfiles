// Shared Ghostty facts: its bundle id and the grammar of its window titles.
const BUNDLE_ID = 'com.mitchellh.ghostty';

// A window title split into its body (out of tmux's "[<session>]" brackets), the machine
// it leads with (null without one) and whether Ghostty put a bell before it. The machine
// is one word of scripts/machine_name.sh's charset; no title of this repo leads with it
// since 2026-12-15, one of a machine not updated since does:
//   "(mbp) [eye-breaks]"  -> "eye-breaks", "mbp", false
//   "🔔 (vm) [bench]"     -> "bench", "vm", true
//   "(vm) fish: ~/work"   -> "fish: ~/work", "vm", false
//   "[vm/api]"            -> "vm/api", null, false
function parseWindowTitle(title) {
  const [, bell, machine, rest] = title.match(/^(🔔\s+(?=\S))?(?:\(([\w.-]+)\)\s+(?=\S))?(.*)$/su);
  const session = rest.match(/^\[([^[\]]*\S[^[\]]*)\]$/)?.[1];
  return { title: session ?? rest, machine: machine ?? null, bell: Boolean(bell) };
}

module.exports = { BUNDLE_ID, parseWindowTitle };
