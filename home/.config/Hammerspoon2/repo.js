// This repo, by where the config's folder is linked from, and its scripts:
//
//   script('appearance.sh')   -> <dotfiles>/scripts/appearance.sh
const configDir = hs.fs.pathToAbsolute(hs.appinfo.configDir);
const root = configDir?.match(/^(.*)\/home\/\.config\/Hammerspoon2\/?$/)?.[1];
if (!root) throw new Error(`the config is in ${configDir}, not <dotfiles>/home/.config/Hammerspoon2`);

module.exports = { root, script: (name) => `${root}/scripts/${name}` };
