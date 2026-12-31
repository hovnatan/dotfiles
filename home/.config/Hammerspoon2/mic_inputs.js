// Muting every microphone at once: Zoom, Teams, Slack and Chrome can each hold one that is
// not macOS's default. An input with no mute of its own goes to volume 0, and back to the
// volume it had. Skipped, and logged once: an input with neither, and a virtual one that
// refuses, whose sound is no microphone's or that of one muted here. Microsoft Teams Audio
// shows a mute and a volume and keeps neither.
//
//   const inputs = require('./mic_inputs.js').create(fail, log);
//   inputs.setMuted(true)        -> null, or why there was nothing to mute
//   inputs.isMuted(device)
//   inputs.isOneLeftLive()       -> whether one that refused the last mute is live still
const APPLIED = 'applied';
const REFUSED = 'refused';
const SKIPPED = 'skipped';

// hs.audiodevice (2.0.0) reads inputMuted as false and takes a new value without a word on
// an input that has no mute, so each change is read back.
function create(fail, log) {
  const muteControl = new Set(); // uids of inputs seen to take a mute
  const volumes = new Map(); // uid -> the volume before it went to 0
  const skipped = new Set();
  let refusedMute = [];
  let applying = false;

  const isMuted = (device) =>
    device.inputMuted || (!muteControl.has(device.uid) && device.inputVolume !== null && device.inputVolume === 0);

  function setVolume(device, volume) {
    device.inputVolume = volume;
    return Math.abs(device.inputVolume - volume) < 0.05 ? APPLIED : REFUSED;
  }

  function skip({ uid, name }, why) {
    if (!skipped.has(uid)) log(`skipping ${name}: ${why}`);
    skipped.add(uid);
    return SKIPPED;
  }

  function apply(device, muted) {
    const outcome = change(device, muted);
    return outcome === REFUSED && device.transportType === 'virtual' ? skip(device, 'virtual, and refuses') : outcome;
  }

  function change(device, muted) {
    const { uid } = device;
    device.inputMuted = muted;
    if (muted && device.inputMuted) muteControl.add(uid);
    if (muteControl.has(uid)) return device.inputMuted === muted ? APPLIED : REFUSED;
    if (device.inputMuted !== muted && !muted) return REFUSED;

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

  function setMuted(muted) {
    const devices = hs.audiodevice.allInputDevices();
    if (devices.length === 0) return 'no input devices';
    applying = true;
    let results;
    try {
      results = devices.map((device) => [device, apply(device, muted)]);
    } finally {
      applying = false;
    }
    const refused = results.filter(([, outcome]) => outcome === REFUSED).map(([device]) => device);
    refusedMute = muted ? refused : [];
    if (refused.length > 0)
      fail(`could not ${muted ? 'mute' : 'unmute'}: ${refused.map(({ name }) => name).join(', ')}`);
    return results.some(([, outcome]) => outcome === APPLIED) ? null : 'no controllable input devices';
  }

  return {
    setMuted,
    isMuted,
    isOneLeftLive: () => refusedMute.some((device) => !isMuted(device)),
    isApplying: () => applying,
  };
}

module.exports = { create };
