declare module 'claude-code' {
  interface PluginState {
    // The Rex pane /grammar opened, "block:<uuid>", or null.
    'prompt-grammar': { pane: string | null };
  }
}
