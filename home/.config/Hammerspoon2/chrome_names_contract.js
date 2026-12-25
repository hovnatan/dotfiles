// The wire contract of chrome_names_server.js, for chrome_extensions/hud/: its test holds
// window_names.mjs to this. A field with "or undefined" is left out when there is nothing
// to say.
module.exports = {
  HOST: '127.0.0.1',
  PORT: 47891,
  NAMES_PATH: '/names',
  NAMES_RESULT_PATH: '/names/result',
  NAMES_VERSION: 3,
  NAMES_FIELDS: { version: 'number', window: 'number or undefined', name: 'string or undefined' },
  NAMES_RESULT_FIELDS: { version: 'number', ticket: 'string' },
};
