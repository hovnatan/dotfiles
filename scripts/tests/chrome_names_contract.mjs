// What home/.hammerspoon/chrome_names_server.lua declares of its wire contract, for
// the test that holds the extension to it.
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { repo } from './node_runner.js';

const lua = fs.readFileSync(path.join(repo, 'home/.hammerspoon/chrome_names_server.lua'), 'utf8');

export function luaConst(name) {
  const found = lua.match(new RegExp(`^local ${name} = "?([^"\\n]+)"?$`, 'm'));
  assert(found, `chrome_names_server.lua has no "local ${name} = ..." line`);
  return found[1];
}

export function luaFieldNames(table) {
  const found = lua.match(new RegExp(`^local ${table} = \\{([^}]*)\\}$`, 'm'));
  assert(found, `chrome_names_server.lua has no ${table} table`);
  return [...found[1].matchAll(/(\w+) = /g)].map((field) => field[1]).sort();
}
