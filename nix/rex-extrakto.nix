# rex-extrakto -- extrakto for Rex: fzf over the words, paths and URLs of a
# tab's panes (home/.config/rex/init.lua). Not in nixpkgs, and upstream's
# installer downloads release binaries, so it is compiled here from a pinned
# commit: the plugin's Lua, its three Rust helpers and fzf in one directory,
# share/rex-plugins/rex-extrakto, which is the layout its Lua looks for
# (bin/ and deps/ beside extrakto.lua). Nothing lands in bin/ of the profile.
# Bump: the rev and version below, the hash from
# `nix flake prefetch github:fky2015/rex-extrakto/<rev>`, then cargoHash from
# the mismatch a build reports (2026-12-15)
{ pkgs }:

pkgs.rustPlatform.buildRustPackage {
  pname = "rex-extrakto";
  version = "0.1.11-unstable-2026-12-04";

  src = pkgs.fetchFromGitHub {
    owner = "fky2015";
    repo = "rex-extrakto";
    rev = "b8d301377967755517dab656e9bab2b84dbbe7ca";
    hash = "sha256-yMZ4n9HV0Qqq10l3MncoilAXqvYnEgdh7fjapZAo/AE=";
  };

  cargoHash = "sha256-wiu/EVBT3sS23XXZYDt1NIq/cawGsHfcBXsojJdbDqE=";

  postInstall = ''
    plugin=$out/share/rex-plugins/rex-extrakto
    mkdir -p $plugin/deps
    cp init.lua extrakto.lua plugin.json $plugin/
    mv $out/bin $plugin/bin
    ln -s ${pkgs.fzf}/bin/fzf $plugin/deps/fzf
  '';
}
