# Zathura.app icon

`Assets.car` is the compiled icon that `scripts/macos/build_zathura_app.sh` copies
into the app. It is committed because `actool` output is not reproducible, and a
changed file makes macOS ask for file access again.

| File                            | Holds                                        |
| ------------------------------- | -------------------------------------------- |
| `AppIcon.icon/icon.json`        | background and glyph fill, per appearance    |
| `AppIcon.icon/Assets/glyph.svg` | zathura's SVG without its white disc         |
| `Assets.car`                    | the two above, compiled; named `AppIcon`     |

- Light: black glyph on white, upstream's colours.
- Dark: gruvbox fg `#ebdbb2` on bg `#282828`, as in
  `home/.config/zathura/gruvbox-dark`.
- Tinted and clear: macOS derives them from the same layers.

The system draws the rounded square itself, so the disc upstream puts behind the
glyph is dropped and the fill colours replace it. The canvas is 1024 pt and the
SVG 128, so the layer is scaled by 6.5: the glyph is a little over half the icon's
width, where 8 would run it to the edges.

## Recompile after editing `AppIcon.icon`

Needs Xcode 26 or later.

```bash
cd ~/.dotfiles/scripts/macos/zathura_icon
xcrun actool AppIcon.icon --compile . --app-icon AppIcon \
  --output-partial-info-plist /dev/null \
  --platform macosx --minimum-deployment-target 11.0
rm AppIcon.icns
```

Commit the new `Assets.car`. macOS asks for file access once after the next build.
