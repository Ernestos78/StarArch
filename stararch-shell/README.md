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

## Files

| File | Role |
| --- | --- |
| `ui/main.slint` | All screens |
| `src/main.rs` | Wiring and refresh |
| `src/apps.rs` | `.desktop` files, icons, launching |
| `src/system.rs` | Battery, brightness, Wi-Fi |
| `src/files.rs` | File operations |
| `src/browser.rs` | File manager and background wiring |

## Run

Needs rustc 1.95 or newer (Slint 1.19). Full Arch Linux ARM install notes, and how to start this instead of Phosh, come in step 8.

System libraries the Slint winit backend expects: `pkgconf`, `fontconfig`, `libxkbcommon`, Wayland (and X11 only if you preview on a desktop).

```sh
cd stararch-shell
cargo run
```

Source in this directory is GPL-2.0-only, same as the rest of StarArch.
Slint is used under its royalty-free license, not the GPL-3 option.
