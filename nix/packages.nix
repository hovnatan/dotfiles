# packages.nix -- the curated list: what every machine gets (common) and
# the per-OS exceptions (linux, darwin). flake.nix builds one buildEnv from
# it; its header has how to install, apply, bump and check.
#
# Curated, not dumped: add packages here by hand, each with a comment saying
# why it is here and when (flake.nix's header says why). slack-cli, vobsub2srt,
# neovim and tmux are built beside this file (slack-cli.nix, vobsub2srt.nix,
# neovim.nix, tmux.nix), fish is picked there (fish.nix), and flake.nix hands
# them in.
{ pkgs, slack-cli, vobsub2srt, fish, neovim, tmux }:

{
  # Every machine: Linux boxes and Macs get the same tools at the
  # same versions (2026-09-23). The macOS entries came from the
  # Brewfile's formulae, their comments carried over.
  common = [
    # actionlint -- GitHub Actions workflow linter (expressions, job
    # references, shellcheck on `run:` blocks); CI checks
    # (scripts/check.sh yaml, .github/workflows/yaml.yml) (2026-10-07)
    pkgs.actionlint
    # ansible -- agentless configuration management over ssh
    # (ansible, ansible-playbook, ansible-galaxy); its Python and
    # modules come with it, so no pip install (2026-10-05)
    pkgs.ansible
    # atuin -- shell history in SQLite with context (cwd, exit code,
    # duration, host): ctrl-r in fish and zsh opens its search
    # (home/.atuin/config.toml) (2026-11-16)
    pkgs.atuin
    # awscli2 -- AWS CLI v2 (aws), beside az and gcloud; awscli is
    # the old v1 (2026-10-23)
    pkgs.awscli2
    # Microsoft Azure CLI, with its extensions declared here: Nix's az
    # runs a Python without pip, so `az extension add` fails, and
    # extensions pip-installed under another Python break on its
    # native modules (the Mac's brew-era ssh one, 2026-09-23).
    #   ssh             -- `az ssh vm` with AAD OpenSSH certificates
    #   costmanagement, quota -- in use on vm since 2026-07 (pip-
    #                      installed under apt's az, broken by Nix's)
    (pkgs.azure-cli.withExtensions (with pkgs.azure-cli-extensions; [
      ssh
      costmanagement
      quota
    ]))
    # bash 5 for `#!/usr/bin/env bash` scripts; macOS /bin/bash is 3.2
    pkgs.bashInteractive
    # biome -- TypeScript/JavaScript linter and formatter, rules in
    # biome.jsonc; CI checks (scripts/check.sh typescript) (2026-11-19)
    pkgs.biome
    # ccusage -- token usage and cost reports (daily, monthly, per
    # session, per 5-hour block) from the local session logs Claude
    # Code and other coding agents write; no API key (2026-10-28)
    pkgs.ccusage
    # chafa -- images in the terminal over ssh: Ghostty draws its Kitty
    # graphics, inside tmux too (the fish wrapper
    # home/.config/fish/functions/chafa.fish adds the flags); symbols
    # anywhere else. Known cost: it sends raw pixels, ~25 MB for a
    # full-pane screenshot, seconds to arrive over a remote link.
    # timg sends PNG (~0.7 MB for the same image) but pulls ~490 MiB
    # of ffmpeg/poppler vs chafa's ~57 MiB (2026-09-24)
    pkgs.chafa
    # GNU coreutils as gdate, gsed, ...: the g prefix keeps macOS's
    # BSD tools as the plain names, and Linux gets the same gdate, so
    # a script needing GNU date (worklog_commits.sh, the work-log
    # skill's window recipe) calls gdate everywhere (2026-09-28)
    pkgs.coreutils-prefixed
    # cowsay -- ASCII-art speech bubbles, e.g. `fortune | cowsay`
    # (2026-10-05)
    pkgs.cowsay
    # fd -- the file search behind fish's ctrl-o
    # (home/.config/fish/functions/fzf_find_file.fish)
    pkgs.fd
    # fish -- interactive shell, config in home/.config/fish with its
    # plugins vendored there; the login shell stays the account's own.
    # Its version is bumped by hand, in fish.nix (2026-12-24)
    fish
    # fortune -- random quotes (fortune-mod with its bundled
    # databases), the fish greeting
    # (home/.config/fish/functions/fish_greeting.fish) (2026-10-05)
    pkgs.fortune
    # fzf -- fish's ctrl-o file picker (fzf_find_file.fish) and kp,
    # and tmux's prefix s and prefix Tab (session-pick.sh, extrakto)
    pkgs.fzf
    # GitHub command-line tool
    pkgs.gh
    # GitLab CLI (glab): issues on GitLab-hosted projects
    pkgs.glab
    # git and git-lfs, the same version everywhere; the rest of the
    # former apt_base list of app_backend's setup_workspace.sh
    # follows under its own name (2026-09-23)
    pkgs.git
    pkgs.git-lfs
    # glow -- renders Markdown in the terminal: `glow FILE.md`, or
    # `glow -p FILE.md` in a pager; in nvim, render-markdown.nvim
    # does the same in the buffer (2026-11-13)
    pkgs.glow
    # GNU make 4.x; macOS ships 3.81
    pkgs.gnumake
    # Google Cloud SDK (gcloud, gsutil, bq); no extra components in use.
    # Was apt's google-cloud-cli via app_backend's setup_workspace.sh
    # (2026-09-23)
    pkgs.google-cloud-sdk
    # Google Workspace CLI (gws), driven by the work-log skill
    pkgs.gws
    # Improved top (interactive process viewer)
    pkgs.htop
    # hunspell with the en_US dictionary on its search path: Claude
    # Code's spell checker (home/.claude/settings.json), plus the
    # personal word list WORDLIST points at (2026-09-23)
    (pkgs.hunspell.withDicts (dicts: [ dicts.en_US ]))
    # Tools and libraries to manipulate images in select formats
    pkgs.imagemagick
    # jless -- pager for JSON: folds, searches and copies paths in a
    # file too big to read as jq's output (2026-12-15)
    pkgs.jless
    # jq -- JSON on the command line; setup_workspace.sh reads
    # devcontainer.json with it
    pkgs.jq
    # lazygit -- terminal UI for git: staging hunks, interactive
    # rebase, branches and stashes in one view (2026-11-02)
    pkgs.lazygit
    # Sophisticated file transfer program
    pkgs.lftp
    # Lua 5.4, the version Hammerspoon embeds: runs its modules
    # outside the app, against stub `hs` objects
    # (scripts/tests/hud_test.sh). CI installs the
    # same attribute (.github/workflows/tests.yml); without it here
    # the test only ran locally through `nix shell` (2026-10-02)
    pkgs.lua5_4
    # markdownlint-cli2 -- Markdown linter; rules for projects without
    # a config of their own in home/.config/markdownlint, this repo's
    # in .markdownlint-cli2.yaml, CI checks
    # (.github/workflows/markdown.yml). Pinned here so a new release's
    # rules cannot fail files nobody touched, as `npx` would (2026-10-01)
    pkgs.markdownlint-cli2
    # Unified display of technical and tag data for audio/video
    pkgs.mediainfo
    # Remote terminal application
    pkgs.mosh
    # neovim -- fish's EDITOR and its n/tc/jc abbreviations; upstream's
    # release build, from neovim.nix (2026-12-14)
    neovim
    # Node 24 LTS: app_web pins 24 (.nvmrc, CI node-version: 24)
    pkgs.nodejs_24
    # Swiss-army knife of markup format conversion
    pkgs.pandoc
    # playwright CLI; its wrapper defaults PLAYWRIGHT_BROWSERS_PATH to
    # Nix's browsers built for this exact version, so nothing is
    # downloaded and no host libraries are needed (2026-09-23)
    pkgs.playwright-test
    # PDF utilities (pdftotext, pdfinfo, ...) from poppler
    pkgs.poppler-utils
    # python3 -- stdlib-only scripts and tests (tmux_hooks_test.sh,
    # tmux_watched_test.sh); the Mac's replaces the python.org 3.12 in
    # /usr/local/bin, and on Linux it wins over /usr/bin/python3.
    # Packages go in uv projects or `uv run` scripts, not a global pip
    # (2026-09-23)
    pkgs.python3
    # Rsync for cloud storage
    pkgs.rclone
    # ripgrep -- rg; defaults in home/.config/ripgrep/rc
    pkgs.ripgrep
    # rsync 3.x; Apple's /usr/bin/rsync is openrsync
    pkgs.rsync
    # ruff -- Python linter and formatter; the user config outside
    # projects is home/.config/ruff (every rule on). Replaces a stray
    # binary in /opt/homebrew/bin that no package manager owned
    # (2026-09-27)
    pkgs.ruff
    # rustup -- the Rust toolchain manager, with its proxies (cargo,
    # rustc, rustfmt, clippy, rust-analyzer). Pinned here, so its
    # `self update` is off; toolchains still live in ~/.rustup, fetched
    # by `rustup default stable`. The default profile leaves out
    # rust-analyzer, whose proxy then falls back to itself and fails with
    # "infinite recursion": `rustup component add rust-analyzer`.
    # Replaces the curl-installed rustup in ~/.cargo/bin, on the Linux
    # boxes and the Mac; README.md, "Nix packages", retires it (2026-12-08)
    pkgs.rustup
    # Static analysis and lint tool, for (ba)sh scripts
    pkgs.shellcheck
    # slack -- Slack's own CLI, built in slack-cli.nix (2026-10-25)
    slack-cli
    # shfmt -- shell formatter, style in .editorconfig; CI checks
    # (scripts/check.sh shell) (2026-10-05)
    pkgs.shfmt
    # sqlite -- the sqlite3 shell, the same version on every machine
    # (Ubuntu has none by default); scripts/atuin_import_remote.sh
    # snapshots a live atuin history.db with its .backup (2026-11-16)
    pkgs.sqlite
    # stylua -- Lua formatter, style in .stylua.toml; nvim formats on
    # save (home/.config/nvim/lua/core/format.lua), CI checks
    # (.github/workflows/lua.yml) (2026-09-24)
    pkgs.stylua
    # Terraform, for app_backend/deploy_scripts; unfree, see pkgs in flake.nix
    pkgs.terraform
    # texliveSmall -- TeX Live (lualatex) for the resume repo's build
    # (build.sh): fontspec, hyperref and the tagged-PDF
    # packages (tagpdf, pdfmanagement-testphase, latex-lab). The smallest
    # prebuilt set that has them: texliveBasic lacks
    # pdfmanagement-testphase, and a hand-picked texlive.withPackages
    # would save ~150 MiB of 601 but builds locally on every machine
    # (2026-12-21)
    pkgs.texliveSmall
    # latexindent -- formats the resume repo's LaTeX sources (rewraps
    # bullet text; build.sh runs it first). Separate from texliveSmall,
    # which does not ship it. `.out` by name: the package installs no
    # output by default. The program comes from the cache; the
    # derivation that bundles it with its tex files and docs is not
    # cached and builds locally in under a second (LOCAL_OK in
    # scripts/check_nix_flake.sh) (2026-12-21)
    pkgs.texlivePackages.latexindent.out
    # tmux -- upstream's latest release, built in tmux.nix; Ubuntu 24.04
    # ships 3.4
    tmux
    # tmux-mem-cpu-load -- memory and CPU % for the tmux status bar
    # (home/.config/tmux/status.conf status-right); one binary for macOS and
    # Linux, no plugin manager (2026-11-03)
    pkgs.tmux-mem-cpu-load
    # tmux-thumbs -- Vimium-style in-place hints on the visible pane
    # (home/.config/tmux/keys.conf, prefix f): Rust binary, no plugin
    # manager (2026-11-27)
    pkgs.tmuxPlugins.tmux-thumbs
    # tree-sitter -- builds nvim-treesitter's parsers
    # (home/.config/nvim/lua/core/treesitter.lua) (2026-12-15)
    pkgs.tree-sitter
    # typescript -- tsc, the type check of the claude mods
    # (home/.claude/mods/, scripts/tests/claude_mods_test.sh) (2026-11-19)
    pkgs.typescript
    # unzip, xz, zstd -- archive tools; macOS has no xz or zstd
    pkgs.unzip
    pkgs.xz
    pkgs.zstd
    # Extremely fast Python package installer and resolver
    pkgs.uv
    # verapdf -- PDF/A and PDF/UA validator (Java, 357 MiB with its
    # JRE); the resume repo's build checks each PDF against PDF/UA-1
    # with it (build.sh) (2026-12-21)
    pkgs.verapdf
    # vim -- EDITOR in home/.profile.shared
    pkgs.vim
    # Internet file retriever
    pkgs.wget
    # yamlfmt and yamllint -- YAML formatter (layout in .yamlfmt.yaml)
    # and linter (rules in .yamllint.yaml); CI checks
    # (scripts/check.sh yaml, .github/workflows/yaml.yml). Pinned here
    # since yamlfmt's output and yamllint's rules shift between
    # releases (2026-10-07)
    pkgs.yamlfmt
    pkgs.yamllint
    # yazi -- terminal file manager in ranger's three columns with vim
    # keys: previews (images too, by the terminal's own graphics), and
    # fd, rg, fzf and zoxide searches from inside it. ~89 MiB beside
    # this set, half of it resvg for SVG previews (2026-12-17)
    pkgs.yazi
    # zoxide -- frecency-ranked directory jumper (`z`, `zi` with fzf), hooked
    # in fish and zsh, and invoked by yazi's Z key (2026-12-24)
    pkgs.zoxide
  ];

  # Linux only.
  linux = [
    # zsh -- the same zsh on every Linux box; it wins on PATH over the
    # distro's, and the login shell stays the account's. macOS ships
    # its own as the default shell (2026-09-23)
    pkgs.zsh
    # ffmpeg-headless -- ffmpeg and ffprobe, as darwin's ffmpeg below,
    # without ffplay: the full build brings SDL, GTK 4 and zenity
    # (~88 MiB) for a window a headless box cannot open (2026-12-10)
    pkgs.ffmpeg-headless
  ];

  darwin = [
    # duti -- default apps by UTI from the command line: VS Code opens
    # .qasm files (2026-08-05). From the Brewfile (2026-12-08)
    pkgs.duti
    # mas -- Mac App Store CLI, which `brew bundle` drives for the
    # Brewfile's `mas` entries; it finds this one on PATH. From the
    # Brewfile (2026-12-08)
    pkgs.mas
    # flock -- flock(1), which a work repo's setup script needs to
    # serialise its ~/.gitconfig writes. Mac only: Linux has
    # it from util-linux, macOS has none (2026-11-12)
    pkgs.flock
    # ffmpeg -- ffmpeg and ffprobe: cutting, converting and probing
    # video and audio, and the contact sheets agents tile from screen
    # recordings. The full build, since mpv links it: ~1 MiB beside
    # mpv. Linux gets ffmpeg-headless (2026-11-24)
    pkgs.ffmpeg
    # mpv -- media player, configured in home/.config/mpv; prebuilt by
    # cache.nixos.org, where Homebrew's
    # mpv.app cask was disabled 2026-09-01 (fails Gatekeeper). Its
    # mpv.app reaches Spotlight as a copy in "~/Applications/Nix Apps"
    # (scripts/macos/nix_apps.sh). Mac only: the Linux boxes are
    # headless (2026-11-23)
    pkgs.mpv
    # yt-dlp -- downloads video and audio from YouTube and many other
    # sites; merges the streams with the ffmpeg it brings. mpv already
    # pulls it in, so it adds nothing here. Mac only: not needed on the
    # Linux boxes (2026-12-16)
    pkgs.yt-dlp
    # scantailor-advanced -- cleans up scanned pages before they
    # become a PDF or DjVu: splits spreads, deskews, crops to the
    # content, sets margins, writes black-and-white or mixed TIFFs.
    # The fork of ScanTailor still maintained in nixpkgs (vigri's);
    # ~143 MiB beside this set, mostly Qt 5. A CLI binary
    # (scantailor), no .app: start it from a terminal. Mac only: the
    # Linux boxes are headless (2026-11-26)
    pkgs.scantailor-advanced
    # tesseract and vobsub2srt -- picture subtitles (VobSub .idx/.sub)
    # to text .srt for mpv, by scripts/vobsub_to_srt.py. vobsub2srt's
    # own OCR is a 2014 build on tesseract 3, which reads the capital
    # I as l or |; it is here for --dump-images (one .pgm per line)
    # and the timings in the .srt it writes, and tesseract 5 reads
    # the images. ~2.1 GiB, nearly all of it language data, every
    # language once for each tesseract: the cache's builds, where an
    # English-only override would compile vobsub2srt here. Mac only,
    # beside mpv (2026-11-25)
    pkgs.tesseract
    vobsub2srt
    # zathura -- PDF, EPUB, DjVu, PostScript and comic-book viewer, recoloured
    # to the theme (home/.config/zathura/zathurarc); DjVu is why not
    # sioyek (MuPDF has no DjVu). A CLI binary, no .app: start it from
    # a terminal. Mac only: the Linux boxes are headless (2026-09-24)
    pkgs.zathura
    # dbus -- the session bus zathura takes commands on: dbus-daemon
    # (scripts/macos/dbus_session.sh) and dbus-send, with which
    # scripts/appearance.sh recolours open zathura windows when the
    # system turns light or dark. macOS has no session bus of its
    # own (2026-09-29)
    pkgs.dbus
    # vagrant -- scripted VMs on the VirtualBox cask (Brewfile). Mac
    # only: the Linux boxes are cloud VMs with no hypervisor to drive,
    # and as an unfree package every machine listing it builds it
    # locally after each lock bump (2026-10-05)
    pkgs.vagrant
  ];
}
