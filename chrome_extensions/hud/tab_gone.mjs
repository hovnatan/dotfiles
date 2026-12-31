// Whether Chrome refused a call because the tab it names has closed: its text is all that says so.
export const isTabGone = (err) => /no tab with id/i.test(String(err));
