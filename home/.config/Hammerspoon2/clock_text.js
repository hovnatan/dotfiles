// The date and the time as the HUD and the break screen write them. hud.html loads this as
// a plain script, so there `module` is missing and clockParts is the page's own global.
const DAYS = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];
const MONTHS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

function clockParts(at) {
  const pad = (n) => String(n).padStart(2, '0');
  return {
    date: `${DAYS[at.getDay()]} ${at.getDate()} ${MONTHS[at.getMonth()]}`,
    time: `${pad(at.getHours())}:${pad(at.getMinutes())}`,
  };
}

if (typeof module !== 'undefined') {
  module.exports = { clockParts };
}
