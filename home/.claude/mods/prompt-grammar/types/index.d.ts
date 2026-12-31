declare module 'claude-code' {
  interface PluginState {
    // The Rex pane on the slips, "block:<uuid>", or null.
    'prompt-grammar': { pane: string | null };
  }
}
