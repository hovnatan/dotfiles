# Slack's own CLI (slack): sign in to a workspace, then manage apps
# and their manifests, and run or deploy Bolt and Deno apps. Not in
# nixpkgs (its slack-cli is an unrelated bash wrapper, last released
# 2018), so Slack's release tarball, pinned by hash: a static Go
# binary, Apache-2.0, nothing to compile. Bump: the version below,
# then each system's hash from `nix store prefetch-file <url>`
# (2026-10-25)
{ pkgs, system }:

let
  version = "4.11.0";
  release = {
    x86_64-linux = { arch = "linux_amd64"; hash = "sha256-+uvSXY0nUTuVqqu/2jtz+AxwWcAaU73mXc8um6b4mvs="; };
    aarch64-linux = { arch = "linux_arm64"; hash = "sha256-uK5HrlVFJAzc0h7IWkClbeom5/BzIHM6blJmGIwbZtw="; };
    aarch64-darwin = { arch = "macOS_arm64"; hash = "sha256-1mBJaSQksekQFN95KzgABwnFNhQp4/F/U+ZHINiuq7w="; };
  }.${system};
in
pkgs.stdenvNoCC.mkDerivation {
  pname = "slack-cli";
  inherit version;
  src = pkgs.fetchurl {
    url = "https://downloads.slack-edge.com/slack-cli/slack_cli_${version}_${release.arch}.tar.gz";
    inherit (release) hash;
  };
  # The tarball holds ./bin/slack (and, on Linux, ./LICENSE) with
  # no top directory of its own.
  sourceRoot = ".";
  dontConfigure = true;
  dontBuild = true;
  # Already stripped and static: installed as Slack built it.
  dontStrip = true;
  installPhase = ''
    runHook preInstall
    install -Dm755 bin/slack $out/bin/slack
    runHook postInstall
  '';
  meta = {
    description = "Slack's command-line interface for building and managing Slack apps";
    homepage = "https://docs.slack.dev/tools/slack-cli/";
    license = pkgs.lib.licenses.asl20;
    sourceProvenance = [ pkgs.lib.sourceTypes.binaryNativeCode ];
    mainProgram = "slack";
  };
}
