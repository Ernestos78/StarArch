# StarArch Shell

Rust + Slint shell for the Samsung Galaxy S9+ (SM-G965F, 1440×2960, touch only, Panfrost Mali-G72).
This replaces Phosh. No GNOME, no JavaScript, no Python, no Android code.

Lives in `stararch-shell/` on the `stararch-shell` branch. Do not merge to `main` from these steps.

## Step 1 — top bar

Always visible:

- local time `HH:MM` and date
- battery percent from `/sys/class/power_supply/battery/capacity` (`--%` if that file is absent)
- brightness icon (level from `/sys/class/backlight` when present)
- signal bars and Wi-Fi icon (drawn idle until step 4)
- StarArch mark

Dark flat panel, neon-green hairline. No blur and no shadow, so the bar does not cost frames on the Mali-G72.

## Step 2: home screen

Grid of installed apps from `.desktop` files; tap to launch. Terminal apps are hidden for now.
Icons are letter tiles. Battery is now read from whichever supply has type `Battery`.

## Step 3: new look and settings

Gradient home screen with a large clock, app icons (letter tile as fallback) and a dock.
Settings: brightness (through logind), Wi-Fi on/off (`nmcli`), battery and about.
`ui/main.slint` replaces the screens from steps 1 and 2. Not tested on the phone.

## Step 4: file manager and backgrounds

Files: open folders and files (`xdg-open`), copy, move, delete with confirmation. It never overwrites
and does not follow symlinks. Large copies block the screen until they finish.
Background: four gradient presets in Settings, or any PNG/JPEG/SVG via Files → ⋮ → Fundal.
The choice is saved in `~/.config/stararch-shell.background`.

## Design tokens

| Token | Value | Use |
| --- | --- | --- |
| `text` | `#f5f6ff` | main text |
| `dim` | `#a9adda` | secondary text |
| `accent` | `#8ea0ff` | selection, sliders, switches |
| `card` | white 8 % | surfaces |
| `line` | white 12 % | borders, tracks |

Defined in `Theme` in `ui/main.slint`; use them instead of new colors.

## Separate apps and the bottom bar

Files and Settings are separate programs with `.desktop` entries. `stararch-bar` stays above every app:
close the current app, go home, show or hide the keyboard (squeekboard).
Tested in sway on a PC (home and close buttons). Not tested on the phone; the keyboard button is untested.
Holding the home handle opens the list of open apps (`stararch-recents`).
The top bar shows the time and battery; tapping it opens quick settings (`stararch-quick`).
The power button turns the screen off and on; it also goes off after 60 s without input (`stararch-power`).

Update without reflashing: `sudo stararch-update`.

## License

GPL-3.0-only (see `LICENSE`), because the interface uses [Slint](https://slint.dev) under its GPL-3.0 option. The rest of the StarArch repository stays GPL-2.0-only; the shell is a separate set of programs.
Files can create and rename, and copies in the background. Settings lists Wi-Fi networks and connects
(password on stdin, never on the command line).
Settings has volume (`wpctl`) and Bluetooth (`bluetoothctl`, devices without a PIN). Files opens the
microSD card (`udisksctl`). Notifications use `mako` if installed. None of this is tested on the phone.
Still missing: lock screen, quick settings panel, status bar over apps.

## Try it on the phone (no reflash)

Download the `stararch-shell-aarch64` artifact from the `stararch-shell` workflow, unpack it on the phone, then:

```sh
mkdir shell && tar -C shell -xzf stararch-shell-aarch64.tar.gz
sudo ./shell/install.sh
sudo stararch-ui shell && sudo systemctl restart greetd
```

Back to Phosh (also works over SSH): `sudo stararch-ui phosh && sudo systemctl restart greetd`.
If the session ends in the first minute, Phosh starts automatically.

## Files

| File | Role |
| --- | --- |
| `ui/home.slint`, `ui/files.slint`, `ui/settings.slint` | One per app |
| `ui/theme.slint` | Design tokens and shared components |
| `src/bin/` | `stararch-shell`, `-files`, `-settings`, `-bar` |
| `src/` | Shared code: apps, files, system, background |
| `data/` | Session scripts, installer, `.desktop` files |
