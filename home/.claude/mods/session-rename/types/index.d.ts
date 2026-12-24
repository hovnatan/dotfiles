// What session-rename keeps for the session: the name the session went by
// when the mod last heard it, or null for one with no name. session-done reads
// it for its push's title.
declare module 'claude-code' {
  interface PluginState {
    'session-rename': { name: string | null };
  }
}
