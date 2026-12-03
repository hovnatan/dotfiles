#!/usr/bin/env bash
#
# The helper is needed because a zathura started straight from /nix/store has
# no bundle: macOS lists it as ".zathura-wrapped" with a generic icon. A
# process launched through LaunchServices stays tied to the bundle it was
# launched as, across exec (lsappinfo: bundleID set, executable in /nix/store).
#
# No shell may run inside the viewer's process: macOS asks for file access
# (Google Drive, Dropbox, Desktop, ...) in the name of whichever interpreter
# sits in that exec chain. With ~/.nix-profile/bin/zathura exec'd from the
# helper, the prompt read '"bash" wants to access files managed by "Google
# Drive"' (that wrapper is a Nix bash script), and allowing it would have
# given every Nix-bash script that access. So the helper is a
# compiled launcher, and the outer wrapper's two settings (plugin dir, `file`
# on PATH) are passed in by open-viewer.sh, which runs outside the viewer.
#
# The app is rebuilt byte for byte the same when nothing changed, so macOS
# keeps a file-access grant across rebuilds.

set -euo pipefail

[ "$(uname)" = "Darwin" ] || {
  echo "build_zathura_app.sh: macOS only" >&2
  exit 1
}

app="$HOME/Applications/Zathura.app"
# Not Zathura.app: `open -a Zathura` finds an app by its file name, and the
# first launch registers the helper, so a helper of that name is then the one
# started, without the settings open-viewer.sh passes, and exits unseen.
helper="$app/Contents/Helpers/Zathura Viewer.app"
plist="$app/Contents/Info.plist"
icons="$(cd "$(dirname "$0")" && pwd)/zathura_icon"
buddy=/usr/libexec/PlistBuddy
lsregister=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister

exts=(pdf epub djvu djv ps eps cbr cbz cbt cba cb7)

quiet_resign() {
  { "$@" 2>&1 >&3 3>&- | sed '/: replacing existing signature$/d' >&2; } 3>&1
}

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

# Prebuilt and tracked in zathura_icon/, never built here: actool only comes
# with a full Xcode, and its output differs on every run (it stamps UUIDs into
# the .car), which would change the app's signature and lose its file-access
# grants on each dotup.
#
# macOS 26+ only: there is no .icns (one appearance, the pre-26 format), so
# an older macOS would show a generic icon.
[ -f "$icons/Assets.car" ] || {
  echo "build_zathura_app.sh: $icons/Assets.car missing; it is tracked in ~/.dotfiles: git checkout it" >&2
  exit 1
}

# -n: one zathura process per document, as zathura has one window per process.
cat >"$work/open-viewer.sh" <<'EOF'
#!/bin/sh
# Start one zathura viewer (Helpers/Zathura Viewer.app) for $1, or an empty one.
# Written by scripts/macos/build_zathura_app.sh in ~/.dotfiles.
set -eu
app=$(cd "$(dirname "$0")/../.." && pwd)
outer=$(realpath "$HOME/.nix-profile/bin/zathura" 2>/dev/null) \
  || { echo "zathura not found at ~/.nix-profile/bin/zathura: install it with dotup (nix/flake.nix)" >&2; exit 1; }
# The Nix wrapper (a bash script) ends in: exec "<store>-zathura-<v>-bin/bin/zathura"  "$@"
inner=$(sed -n 's/^exec "\(.*\)"  "\$@" *$/\1/p' "$outer")
filebin=$(grep -o "/nix/store/[^':]*-file-[^/']*/bin" "$outer" | head -n 1)
plugins="${outer%/bin/zathura}/lib/zathura"
if [ ! -x "$inner" ] || [ ! -d "$filebin" ] || [ ! -d "$plugins" ]; then
  echo "cannot read the Nix zathura wrapper $outer (exec target '$inner', file '$filebin', plugins '$plugins'); its layout changed: update open-viewer.sh in ~/.dotfiles/scripts/macos/build_zathura_app.sh" >&2
  exit 1
fi
open -n -a "$app/Contents/Helpers/Zathura Viewer.app" \
  --env ZATHURA_APP_EXEC="$inner" \
  --env ZATHURA_PLUGINS_PATH="$plugins" \
  --env PATH="$filebin:/usr/bin:/bin:/usr/sbin:/sbin" \
  ${1+--args "$1"}
EOF
cat >"$work/applet.applescript" <<'EOF'
on run
	do shell script quoted form of POSIX path of (path to resource "open-viewer.sh")
end run

on open theFiles
	set viewer to quoted form of POSIX path of (path to resource "open-viewer.sh")
	repeat with f in theFiles
		do shell script viewer & " " & quoted form of POSIX path of f
	end repeat
end open
EOF
mkdir -p "$(dirname "$app")"
rm -rf "$app"
quiet_resign osacompile -o "$app" "$work/applet.applescript"
install -m 755 "$work/open-viewer.sh" "$app/Contents/Resources/open-viewer.sh"

# osacompile writes some of these keys and not others (no CFBundleIdentifier),
# so each is deleted if present, then added. Its icon comes from Assets.car
# via CFBundleIconName, which beats CFBundleIconFile: drop both for ours.
for key in CFBundleIdentifier CFBundleName CFBundleIconName CFBundleIconFile \
  CFBundleDocumentTypes UTImportedTypeDeclarations; do
  "$buddy" -c "Delete :$key" "$plist" 2>/dev/null || true
done
rm -f "$app/Contents/Resources/Assets.car"
cp "$icons/Assets.car" "$app/Contents/Resources/Assets.car"
"$buddy" -c "Add :CFBundleIdentifier string com.hovnatan.zathura" \
  -c "Add :CFBundleName string Zathura" \
  -c "Add :CFBundleIconName string AppIcon" "$plist"

"$buddy" -c "Add :CFBundleDocumentTypes array" \
  -c "Add :CFBundleDocumentTypes:0 dict" \
  -c "Add :CFBundleDocumentTypes:0:CFBundleTypeName string Documents" \
  -c "Add :CFBundleDocumentTypes:0:CFBundleTypeRole string Viewer" \
  -c "Add :CFBundleDocumentTypes:0:LSHandlerRank string Alternate" \
  -c "Add :CFBundleDocumentTypes:0:CFBundleTypeExtensions array" "$plist"
for i in "${!exts[@]}"; do
  "$buddy" -c "Add :CFBundleDocumentTypes:0:CFBundleTypeExtensions:$i string ${exts[$i]}" "$plist"
done

# macOS has no type identifier for DjVu, only a per-extension dyn.* one that
# LaunchServices will not take a default for (duti: error -50). Declare the
# conventional com.lizardtech.djvu, "imported" so a real owner's
# declaration still wins.
"$buddy" -c "Add :UTImportedTypeDeclarations array" \
  -c "Add :UTImportedTypeDeclarations:0 dict" \
  -c "Add :UTImportedTypeDeclarations:0:UTTypeIdentifier string com.lizardtech.djvu" \
  -c "Add :UTImportedTypeDeclarations:0:UTTypeDescription string DjVu document" \
  -c "Add :UTImportedTypeDeclarations:0:UTTypeConformsTo array" \
  -c "Add :UTImportedTypeDeclarations:0:UTTypeConformsTo:0 string public.data" \
  -c "Add :UTImportedTypeDeclarations:0:UTTypeConformsTo:1 string public.content" \
  -c "Add :UTImportedTypeDeclarations:0:UTTypeTagSpecification dict" \
  -c "Add :UTImportedTypeDeclarations:0:UTTypeTagSpecification:public.filename-extension array" \
  -c "Add :UTImportedTypeDeclarations:0:UTTypeTagSpecification:public.filename-extension:0 string djvu" \
  -c "Add :UTImportedTypeDeclarations:0:UTTypeTagSpecification:public.filename-extension:1 string djv" \
  -c "Add :UTImportedTypeDeclarations:0:UTTypeTagSpecification:public.mime-type string image/vnd.djvu" "$plist"

mkdir -p "$helper/Contents/MacOS" "$helper/Contents/Resources"
cp "$icons/Assets.car" "$helper/Contents/Resources/Assets.car"
cat >"$work/launcher.c" <<'EOF'
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

int main(int argc, char **argv) {
  (void)argc;
  const char *target = getenv("ZATHURA_APP_EXEC");
  if (target == NULL || *target == '\0') {
    fprintf(stderr, "ZATHURA_APP_EXEC not set: start zathura via Zathura.app\n");
    return 1;
  }
  char *path = strdup(target);
  unsetenv("ZATHURA_APP_EXEC");
  argv[0] = "zathura";
  execv(path, argv);
  perror(path);
  return 1;
}
EOF
command -v clang >/dev/null \
  || {
    echo "build_zathura_app.sh: clang not found; xcode-select --install" >&2
    exit 1
  }
clang -O2 -Wall -Werror -o "$helper/Contents/MacOS/zathura" "$work/launcher.c"
"$buddy" -c "Add :CFBundleExecutable string zathura" \
  -c "Add :CFBundleIdentifier string com.hovnatan.zathura.viewer" \
  -c "Add :CFBundleName string Zathura" \
  -c "Add :CFBundlePackageType string APPL" \
  -c "Add :CFBundleIconName string AppIcon" "$helper/Contents/Info.plist" >/dev/null

# Editing the bundle breaks osacompile's ad-hoc signature, and Apple Silicon
# refuses to launch an app whose signature does not match ("damaged"). The
# nested helper is signed first, as the outer signature covers it.
quiet_resign codesign --force --sign - "$helper"
quiet_resign codesign --force --sign - "$app"
"$lsregister" -f "$app"
"$lsregister" -f "$helper"
named=$(osascript -l JavaScript -e 'ObjC.import("AppKit")
var path = $.NSWorkspace.sharedWorkspace.fullPathForApplication("Zathura")
path.isNil() ? "" : path.js')
[ "$named" = "$app" ] || {
  echo "build_zathura_app.sh: \`open -a Zathura\` would start '$named', not $app: remove or rename that other Zathura.app, then re-run" >&2
  exit 1
}

# By type identifier: duti's ".pdf" extension form resolves to a dyn.* type
# and fails with error -50. LaunchServices keeps a default once set: removing
# a type here does not hand it back, so set the new one once, e.g.
# `duti -s com.apple.Preview com.adobe.pdf all`.
default_for=(org.idpf.epub-container com.lizardtech.djvu)
command -v duti >/dev/null \
  || {
    echo "build_zathura_app.sh: duti not found; brew bundle --file=~/.dotfiles/Brewfile" >&2
    exit 1
  }
for uti in "${default_for[@]}"; do
  duti -s com.hovnatan.zathura "$uti" all
done

echo "Built $app (opens: ${exts[*]}; default for: ${default_for[*]})"
