// What the extension keeps for the browser's session, as its service worker is
// stopped when idle: the window names as last read, and what went wrong opening
// or saving a set, for the popup, which is mostly closed by then.
export function createSession(storage) {
  const read = () => storage.get({ windowNames: {}, setError: null });

  return {
    read,
    setNames: (names) => storage.set({ windowNames: Object.fromEntries(names) }),
    keepError: (message) => storage.set({ setError: message }),
    async takeError() {
      const { setError } = await read();
      await storage.remove('setError');
      return setError;
    },
    onChange(listener) {
      storage.onChanged.addListener(async ({ setError, windowNames }) => {
        const errorChanged = setError !== undefined;
        const before = windowNames?.oldValue ?? {};
        const after = windowNames?.newValue ?? {};
        const changedWindows = new Set(
          [...new Set([...Object.keys(before), ...Object.keys(after)])]
            .filter((id) => before[id] !== after[id])
            .map(Number),
        );
        if (errorChanged || changedWindows.size > 0) {
          await listener({ errorChanged, changedWindows });
        }
      });
    },
  };
}
