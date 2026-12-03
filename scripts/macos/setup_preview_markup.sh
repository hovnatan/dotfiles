#!/usr/bin/env bash

# Preview has no settings UI for these -- it just remembers the last-used
# values in its prefs, so picking another color in the markup toolbar
# overrides this. Re-run this script to reset to magenta.

set -euo pipefail

[ "$(uname)" = "Darwin" ] || {
  echo "macOS only"
  exit 1
}

# Preview caches its prefs in-process and would overwrite ours on quit.
if pgrep -xq Preview; then
  echo "Quitting Preview..."
  osascript -e 'quit app "Preview"'
  sleep 2
fi

python3 - <<'EOF'
import plistlib
import subprocess

MAGENTA = (1.0, 0.0, 1.0)
BLACK = (0.0, 0.0, 0.0)
STROKE_AND_TEXT = MAGENTA
TEXT_BOX_FILL = BLACK


# An NSKeyedArchiver-encoded CIColor, the same format Preview writes
# itself (csid 15 = its default color space).
def cicolor(r, g, b, a=1.0):
    return plistlib.dumps({
        '$version': 100000,
        '$archiver': 'NSKeyedArchiver',
        '$top': {'root': plistlib.UID(1)},
        '$objects': [
            '$null',
            {'$class': plistlib.UID(2), 'csid': 15,
             'red': r, 'green': g, 'blue': b, 'alpha': a},
            {'$classname': 'CIColor', '$classes': ['CIColor', 'NSObject']},
        ],
    }, fmt=plistlib.FMT_BINARY)

# Text tool: RTF attribute sample -- 24pt (fs48 = half-points) centered
# Helvetica; color 2 in \colortbl is the text color (0-255 per channel).
rtf = (r"""{\rtf1\ansi\ansicpg1252\cocoartf2870
\cocoatextscaling0\cocoaplatform0{\fonttbl\f0\fswiss\fcharset0 Helvetica;}
{\colortbl;\red255\green255\blue255;\red%d\green%d\blue%d;}
{\*\expandedcolortbl;;\cssrgb\c%d\c%d\c%d;}
\pard\pardirnatural\qc\partightenfactor0

\f0\fs48 \cf2 a}""" % (*(round(c * 255) for c in STROKE_AND_TEXT),
                       *(round(c * 100000) for c in STROKE_AND_TEXT))).encode('ascii')


def write(key, data):
    subprocess.run(
        ['defaults', 'write', 'com.apple.Preview',
         'com.apple.AnnotationKit.' + key, '-data', data.hex()],
        check=True)


write('strokeColor', cicolor(*STROKE_AND_TEXT))
write('fillColor', cicolor(*TEXT_BOX_FILL))
write('textAttributes', rtf)
print('Preview markup defaults set: '
      'magenta stroke + magenta 24pt text on solid black fill')
EOF
