// Muting every microphone at once: Zoom, Teams, Slack and Chrome can each hold one that is
// not macOS's default. An input with no mute of its own goes to volume 0, and back to the
// volume it had. Skipped, and logged once: an input with neither, and a virtual one that
// refuses, whose sound is no microphone's or that of one muted here. Microsoft Teams Audio
// (2026-12-25) shows a mute and a volume and keeps neither.
//
//   const inputs = require('./mic_inputs.js').create(fail, log);
//   inputs.setMuted(true)        -> null, or why there was nothing to mute
//   inputs.isMuted(device)
//
// hs.audiodevice (2.0.0) reads inputMuted as false and takes a new value without a word on
// an input that has no mute, so each change is read back.
function create(fail, log) {
  const muteControl = new Set(); // uids of inputs seen to take a mute
  const volumes = new Map(); // uid -> the volume before it went to 0
  const skipped = new Set();
  let applying = false;

  const isMuted = (device) =>
    device.inputMuted || (!muteControl.has(device.uid) && device.inputVolume !== null && device.inputVolume === 0);

  function setVolume(device, volume) {
    device.inputVolume = volume;
    return Math.abs(device.inputVolume - volume) < 0.05;
  }

  function skip({ uid, name }, why) {
    if (!skipped.has(uid)) log(`skipping ${name}: ${why}`);
    skipped.add(uid);
    return null;
  }

  // true once applied, false where the device refused, null where it is skipped.
  function apply(device, muted) {
    const done = change(device, muted);
    return done === false && device.transportType === 'virtual' ? skip(device, 'virtual, and refuses') : done;
  }

  function change(device, muted) {
    const { uid } = device;
    device.inputMuted = muted;
    if (muted && device.inputMuted) muteControl.add(uid);
    if (muteControl.has(uid)) return device.inputMuted === muted;
    if (device.inputMuted !== muted && !muted) return false;

    const volume = device.inputVolume;
    if (volume === null) return skip(device, 'no mute or gain control');
    if (muted) {
      if (volume > 0) volumes.set(uid, volume);
      return setVolume(device, 0);
    }
    const before = volumes.get(uid) ?? (volume === 0 ? 1 : volume);
    volumes.delete(uid);
    return setVolume(device, before);
  }

  // Alerts and throws where an input refuses: a mute that did not take must not pass for one.
  function setMuted(muted) {
    const devices = hs.audiodevice.allInputDevices();
    if (devices.length === 0) return 'no input devices';
    applying = true;
    let results;
    try {
      results = devices.map((device) => [device.name, apply(device, muted)]);
    } finally {
      applying = false;
    }
    const refused = results.filter(([, done]) => done === false).map(([name]) => name);
    if (refused.length > 0) fail(`could not ${muted ? 'mute' : 'unmute'}: ${refused.join(', ')}`);
    return results.some(([, done]) => done) ? null : 'no controllable input devices';
  }

  return {
    setMuted,
    isMuted,
    // Whether a change under way is setMuted's own.
    isApplying: () => applying,
  };
}

module.exports = { create };
