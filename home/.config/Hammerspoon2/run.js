// An external command, run to its end:
//
//   const { code, out, err } = await run('/usr/bin/open', ['-a', 'Mail'], { label: 'open', timeout: 30 });
//
// It throws where the command could not start, was killed, took over `timeout` seconds
// (and is then terminated) or wrote what is not UTF-8. A reload terminates it. Where any
// exit code but 0 is a failure too:
//
//   const out = await must('/usr/bin/open', ...);   throws "open failed (exit 1): <its errors>"
//
// The output goes through files: hs.task (2.0.0) drops, without a word, each piece of it
// that is not UTF-8 by itself, as where a piece ends inside a character.
const WRAPPER = 'out=$1; err=$2; shift 2; exec "$@" >"$out" 2>"$err"';

let count = 0;

async function run(path, args, { label, timeout, environment }) {
  count += 1;
  const base = `${hs.fs.tempDirectory().replace(/\/$/, '')}/hs2_run_${Date.now()}_${count}`;
  const files = [`${base}.out`, `${base}.err`];
  try {
    let code = 0;
    let shell = '';
    try {
      await hs.task.runAsync('/bin/sh', ['-c', WRAPPER, 'sh', ...files, path, ...args], { timeout, environment });
    } catch (err) {
      if (err.code === 'ETIMEDOUT') throw new Error(`${label} took over ${timeout} s`);
      if (err.reason !== 'exit') throw new Error(`${label}: ${err.message}`);
      code = err.exitCode;
      shell = err.stderr;
    }
    const [out, err] = files.map((file) => (hs.fs.exists(file) ? hs.fs.read(file) : ''));
    if (typeof out !== 'string' || typeof err !== 'string') {
      throw new Error(`${label} wrote output that is not UTF-8 (exit ${code})`);
    }
    return { code, out, err: err + shell };
  } finally {
    for (const file of files) if (hs.fs.exists(file)) hs.fs.deletePath(file);
  }
}

async function must(path, args, options) {
  const { code, out, err } = await run(path, args, options);
  if (code !== 0) throw new Error(`${options.label} failed (exit ${code}): ${(err + out).trim()}`);
  return out;
}

module.exports = { run, must };
