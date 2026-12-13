// What home/.hammerspoon/chrome_tabs.lua declares of its wire contracts, for
// the tests that hold an extension to them.
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { repo } from './node_runner.js';

const lua = fs.readFileSync(path.join(repo, 'home/.hammerspoon/chrome_tabs.lua'), 'utf8');

export function luaConst(name) {
  const found = lua.match(new RegExp(`^local ${name} = "?([^"\\n]+)"?$`, 'm'));
  assert(found, `chrome_tabs.lua has no "local ${name} = ..." line`);
  return found[1];
}

export function luaFieldNames(table) {
  const found = lua.match(new RegExp(`^local ${table} = \\{([^}]*)\\}$`, 'm'));
  assert(found, `chrome_tabs.lua has no ${table} table`);
  return [...found[1].matchAll(/(\w+) = /g)].map((field) => field[1]).sort();
}
