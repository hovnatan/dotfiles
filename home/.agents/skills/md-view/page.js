// page.js -- the script of md_view.sh's page, which pandoc embeds into it: the folds' keys, the help, and the
// sorting of a table by a column. What a section or a table is was decided by fold.lua; this only shows it.

function cellValue(text) {
  const trimmed = text.trim();
  const m = trimmed.replace(/(\d),(?=\d{3})/g, '$1').match(/^[$€£]?\s*(-?\d+(\.\d+)?)/);
  return { text: trimmed, number: m ? Number.parseFloat(m[1]) : null };
}

function compare(a, b, sign) {
  if ((a.number === null) !== (b.number === null)) return a.number === null ? 1 : -1;
  if (a.number !== null && a.number !== b.number) return sign * (a.number - b.number);
  return sign * a.text.localeCompare(b.text, undefined, { numeric: true });
}

const SIGN = { ascending: 1, descending: -1 };

const FEWEST_STEPS_NOT_BY_CHANCE = 3;

function orderedColumn(columns) {
  let best = null;
  columns.forEach((values, column) => {
    for (const direction of ['ascending', 'descending']) {
      let steps = 0;
      const ordered = values.every((value, i) => {
        const order = i ? compare(values[i - 1], value, SIGN[direction]) : 0;
        if (order < 0) steps++;
        return order <= 0;
      });
      if (ordered && steps >= FEWEST_STEPS_NOT_BY_CHANCE && (!best || steps > best.steps))
        best = { column, direction, steps };
    }
  });
  return best && { column: best.column, direction: best.direction };
}

function nextSort(now, isHome) {
  if (now === 'ascending') return 'descending';
  return now === 'descending' && !isHome ? null : 'ascending';
}

function initPage(document, window) {
  const folds = [...document.querySelectorAll('details.fold')];
  const max = Math.max(0, ...folds.map((d) => +d.dataset.level));
  const help = document.querySelector('.help-popup');
  let level = 0;
  let hoveredFold = null;
  let pending = false;

  const setLevel = (n) => {
    level = Math.max(0, Math.min(max, n));
    for (const d of folds) d.open = +d.dataset.level <= level;
    help.querySelector('.help-level').textContent = `Open to level ${level} of ${max}.`;
  };
  const run = (key) => {
    if (key === 'R') setLevel(max);
    else if (key === 'M') setLevel(0);
    else if (key === 'r') setLevel(level + 1);
    else if (key === 'm') setLevel(level - 1);
    else if (hoveredFold && key === 'a') hoveredFold.open = !hoveredFold.open;
    else if (hoveredFold && key === 'o') hoveredFold.open = true;
    else if (hoveredFold && key === 'c') hoveredFold.open = false;
    else if (hoveredFold && key === 'O') {
      hoveredFold.open = true;
      for (const d of hoveredFold.querySelectorAll('details.fold')) d.open = true;
    }
  };
  const reveal = () => {
    const target = document.getElementById(decodeURIComponent(window.location.hash.slice(1)));
    for (let e = target; e; e = e.parentElement) if (e.matches('details.fold')) e.open = true;
    target?.scrollIntoView();
  };

  const tables = new WeakMap();
  const mark = (table, column, direction) => {
    for (const th of table.tHead.rows[0].cells) th.removeAttribute('aria-sort');
    table.tHead.rows[0].cells[column].setAttribute('aria-sort', direction);
  };
  const columnValues = (rows, column) => rows.map((row) => cellValue(row.cells[column]?.textContent ?? ''));
  for (const table of document.querySelectorAll('table')) {
    if (!table.tHead || !table.tBodies[0]) continue;
    const rows = [...table.tBodies[0].rows];
    const home = orderedColumn([...table.tHead.rows[0].cells].map((_, column) => columnValues(rows, column)));
    tables.set(table, { rows, home });
    if (home) mark(table, home.column, home.direction);
  }
  const sortBy = (th) => {
    const table = th.closest('table');
    const { rows, home } = tables.get(table);
    const next = nextSort(th.getAttribute('aria-sort'), home?.column === th.cellIndex);
    let shown = rows;
    if (next) {
      const values = new Map(columnValues(rows, th.cellIndex).map((value, i) => [rows[i], value]));
      shown = [...rows].sort((r1, r2) => compare(values.get(r1), values.get(r2), SIGN[next]));
      mark(table, th.cellIndex, next);
    } else if (home) mark(table, home.column, home.direction);
    else th.removeAttribute('aria-sort');
    table.tBodies[0].append(...shown);
  };

  document.addEventListener('click', (e) => {
    const th = e.target.closest('thead th');
    if (th && tables.has(th.closest('table'))) sortBy(th);
  });
  document.addEventListener('mouseover', (e) => {
    hoveredFold = e.target.closest('details.fold');
  });
  document.addEventListener('keydown', (e) => {
    if (e.metaKey || e.ctrlKey || e.altKey) return;
    if (pending) {
      pending = false;
      run(e.key);
    } else if (e.key === 'z') pending = true;
    else if (e.key === '?') help.togglePopover();
  });
  window.addEventListener('hashchange', reveal);
  setLevel(0);
  reveal();
}

if (typeof document !== 'undefined') {
  document.addEventListener('DOMContentLoaded', () => initPage(document, window));
}
if (typeof module !== 'undefined') {
  module.exports = { cellValue, compare, orderedColumn, nextSort };
}
