// Chrome's window names over loopback HTTP, for chrome_extensions/hud/, which can neither
// read nor set them itself: chrome_names.js does.
//
//   POST 127.0.0.1:47891/names         { window, name } names it; {} reads them all
//                                      -> { ticket }
//   POST 127.0.0.1:47891/names/result  { ticket } -> { ended, error, windows }
//
// A read takes a moment, and an answer cannot wait: the ticket is for asking after it.
const contract = require('./chrome_names_contract.js');

const MAX_BODY_BYTES = 1024 * 1024;
const JSON_HEADERS = { 'Content-Type': 'application/json' };

const log = require('./event_log.js').create('chrome_names');
const failure = require('./failure.js').create('chrome_names', log);
const names = require('./chrome_names.js').create(failure, log);

// Throws where `data` is not of `fields`, naming the one that is off.
function check(data, fields, label) {
  if (typeof data !== 'object' || data === null || Array.isArray(data)) throw new Error(`${label} must be an object`);
  for (const key of Object.keys(data)) {
    if (!Object.hasOwn(fields, key)) throw new Error(`${label} has unknown field: ${key}`);
  }
  for (const [key, kind] of Object.entries(fields)) {
    if (!kind.split(' or ').includes(typeof data[key])) throw new Error(`${label}.${key} must be a ${kind}`);
  }
  if (data.version !== contract.NAMES_VERSION) throw new Error(`unsupported ${label} version: ${data.version}`);
}

const RECEIVERS = {
  [contract.NAMES_PATH](data) {
    check(data, contract.NAMES_FIELDS, 'names');
    return names.request(data.window, data.name);
  },
  [contract.NAMES_RESULT_PATH](data) {
    check(data, contract.NAMES_RESULT_FIELDS, 'names result');
    return names.result(data.ticket);
  },
};

const answer = (status, body) => ({ status, headers: JSON_HEADERS, body: JSON.stringify(body) });

function reject(status, error, detail) {
  log(`http rejected (${status}): ${detail}`);
  return answer(status, { ok: false, error });
}

function handleRequest(method, path, headers, body) {
  if (!Object.hasOwn(RECEIVERS, path)) return reject(404, 'not found', `${method} ${path}`);
  if (method !== 'POST') return reject(405, 'method not allowed', `${method} ${path}`);
  const header = Object.fromEntries(Object.entries(headers).map(([key, value]) => [key.toLowerCase(), value]));
  if (!header.origin?.startsWith('chrome-extension://')) {
    return reject(403, 'forbidden origin', `invalid origin ${header.origin}`);
  }
  if (header['content-type']?.split(';')[0].trim().toLowerCase() !== 'application/json') {
    return reject(415, 'unsupported media type', `invalid content-type ${header['content-type']}`);
  }
  let data;
  try {
    data = JSON.parse(body);
  } catch {
    return reject(400, 'invalid json', 'invalid JSON body');
  }
  try {
    return answer(200, RECEIVERS[path](data));
  } catch (err) {
    return reject(400, err.message, `${err.message} (${header.origin})`);
  }
}

hs.httpserver
  .create()
  .setInterface(contract.HOST)
  .setPort(contract.PORT)
  .setMaxBodySize(MAX_BODY_BYTES)
  .setCallback(handleRequest)
  .start();
log(`listening on http://${contract.HOST}:${contract.PORT}${contract.NAMES_PATH} and ${contract.NAMES_RESULT_PATH}`);
