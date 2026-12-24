# Neovim (nvim) from its own release tarball, pinned by hash: the pinned
# nixpkgs release has an older one than the config (home/.config/nvim) is
# written for. Nothing to compile. Unlike pkgs.neovim there is no wrapper
# script, so what that wrapper passed on the command line (the remote-plugin
# providers switched off) is in the config, lua/core/options.lua. Bump: the
# version below, then each system's hash from `nix store prefetch-file <url>`
# (2026-12-14)
{ pkgs, system }:

let
  version = "0.13.0";
  release = {
    x86_64-linux = { arch = "linux-x86_64"; hash = "sha256-xXKfcvThkotamGI39rngdRRxckc0OJw9YRDauFeoBaA="; };
    aarch64-linux = { arch = "linux-arm64"; hash = "sha256-K3AI9/fb95S12emiFCLWKbTkbfmJVLZ+yh4HAMIfmLg="; };
    aarch64-darwin = { arch = "macos-arm64"; hash = "sha256-5zcMUw0JPw4wkftJoCUfVBv6LcrcCfOazHhSHg8BHEc="; };
  }.${system};
  inherit (pkgs.stdenv.hostPlatform) isLinux;
  nixpkgsVersion = pkgs.neovim-unwrapped.version;
in
# scripts/check_nix_flake.sh fails on an evaluation warning, so the lock bump
# that makes this file redundant is stopped there.
pkgs.lib.warnIf (pkgs.lib.versionAtLeast nixpkgsVersion version)
  "nix/neovim.nix: the pinned nixpkgs has neovim ${nixpkgsVersion}; delete this file and take pkgs.neovim again (nix/flake.nix, nix/packages.nix, LOCAL_OK in scripts/check_nix_flake.sh, .github/workflows/configs.yml, tests.yml)"
  pkgs.stdenvNoCC.mkDerivation
{
  pname = "neovim-bin";
  inherit version;
  src = pkgs.fetchurl {
    url = "https://github.com/neovim/neovim/releases/download/v${version}/nvim-${release.arch}.tar.gz";
    inherit (release) hash;
  };
  # The Linux build asks the host for its loader, libc, libm and libgcc_s;
  # autoPatchelf points nvim and its treesitter parsers at Nix's instead, so
  # it runs the same on every box. The macOS build links only system
  # libraries and is installed as released.
  nativeBuildInputs = pkgs.lib.optionals isLinux [ pkgs.autoPatchelfHook ];
  buildInputs = pkgs.lib.optionals isLinux [ pkgs.stdenv.cc.cc.lib ];
  dontConfigure = true;
  dontBuild = true;
  # strip would break the macOS binary's ad-hoc code signature, and an arm64
  # Mac refuses to run an unsigned binary.
  dontStrip = true;
  installPhase = ''
    runHook preInstall
    mkdir -p $out
    cp -R bin lib share $out/
    runHook postInstall
  '';
  meta = {
    description = "Vim-fork focused on extensibility and usability (upstream's release build)";
    homepage = "https://neovim.io";
    license = with pkgs.lib.licenses; [ asl20 vim ];
    sourceProvenance = [ pkgs.lib.sourceTypes.binaryNativeCode ];
    mainProgram = "nvim";
  };
}
