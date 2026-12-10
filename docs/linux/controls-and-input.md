# Controls, DualSense & Input on Linux

**Back to:** [Linux Guide](README.md) · [Upstream Controls Guide](../controls-and-input.md) · [Environment Variables](environment-variables.md)

---

## Direct Sony HID (`Z:\dev\hidrawN` & USB Haptics)

When running under Wine/Proton via [`linux/run.sh`](../../linux/run.sh), `larp.exe` reads DualSense and DualShock 4 controllers directly from `Z:\dev\hidrawN` (`LARP_SONY_PAD=1` by default) to prevent SDL/XInput conflicts while keeping rumble, lightbar, adaptive triggers, 4-channel 48 kHz USB audio haptics, and the DualSense internal speaker synchronized:

- **`LARP_SONY_PAD=0`**: fall back to SDL3/XInput instead of direct `hidraw`.
- **`LARP_DUALSENSE_RUMBLE=0|1`**: toggle HID motor rumble while keeping 4-channel USB audio haptics.
- **`LARP_RUMBLE_GAIN=1`**: scale motor strength (`0.5` to `8`).
- **`LARP_HAPTICS_GAIN_DB=8.0` / `LARP_HAPTICS_LOG=0|1`**: tune 4-channel 48 kHz USB audio haptics gain (dB) or log routing initialization.
- **`LARP_PAD_EFFECTS_LOG=0|1`**: log decoded trigger/lightbar effect events and each change of a trigger's effect.
- **PS5 parity:** while a DualSense is the active pad, `R2` gets the PS5 build's notch at 70% of the pull in vehicles, and a single rumble strength is split between the motors with the PS5 build's curve. Other pads keep the Xbox behavior.

## DualSense Internal Speaker

- **`LARP_SPEAKER=0|1`**: route controller-speaker audio (phone, GPS, cop radio) to the DualSense USB speaker (`0` keeps it on main audio). When unset, routing turns on automatically if a DualSense is connected on USB at launch; without one, that audio stays on the main output. Setting `LARP_SPEAKER=1` routes it even with no DualSense at launch, for one plugged in later; until then that audio is silent.
- **`LARP_SPEAKER_GAIN_DB=10`**: set DualSense speaker gain in dB (also adjustable live in `F10` -> `Controller speaker volume`).
- **`LARP_SPEAKER_SCANNER=0|1`**: set `1` to mirror police scanner audio onto the DualSense speaker.

## PlayStation Icons & Overrides

- **`LARP_DUALSENSE_ICONS=auto|1|0`**: load optional custom PlayStation artwork if a DualSense or DualShock 4 is connected when the override is first checked (`auto`, default), load it regardless of the connected pad (`1`), or disable it (`0`). Without a custom movie, stock live prompts can follow a pad plugged in later.
- **`LARP_DUALSENSE_ICONS_PATH=<dir>`**: point to a folder (defaults to `$LARP_LINUX_DATA/data/dualsense-icons`) containing user-supplied `platform.ttpf` and/or `platform_ps5.input_icons.gfx` for full controller artwork/icon replacement. With a valid `.gfx` override, `LARP_PROMPTS=auto` and `LARP_CONTROLS=auto` use the custom movie with live prompt switching disabled. With fixed controls, the override takes precedence over PlayStation prompts chosen automatically at startup. Explicit `LARP_PROMPTS=playstation`, `keys`, and `xbox` retain their existing behavior.

## Keyboards, Mice & Generic Gamepads (`SDL3.dll` & `controls.ini`)

- **HID gamepad keyboards (`LARP_CONTROLS=mnk`):** Keyboards that expose an analog/gamepad HID interface (for example, QMK/VIA boards such as the Keychron V6) can trip `LARP_CONTROLS=auto` into controller-only mode and block keyboard, Raw Input mouse, and `F9`. Set `LARP_CONTROLS=mnk` in `~/.config/larp/linux.env` so keyboard, Raw Input mouse, and gamepads stay active simultaneously.
- **Netns controller hotplug (`SDL_JOYSTICK_DISABLE_UDEV=1`):** Automatically exported by `linux/run.sh` inside `unshare` netns so SDL watches `/dev/input` and woken or hotplugged controllers stay visible.
- **Host gamepads via SDL3 (`LARP_SDL_PATH`):** Point `LARP_SDL_PATH` at a directory holding a 64-bit `SDL3.dll` (Linux paths or `Z:\...` Windows paths are both accepted by `linux/run.sh` and exposed to Pressure Vessel).
- **Custom keybinds (`controls.ini`):** Copy [`docs/controls.example.ini`](../controls.example.ini) to a path of your choice (for example `~/.config/larp/controls.ini`) and set `LARP_CONTROLS_INI` to it in `linux.env`. `linux/run.sh` converts the Linux path to the `Z:\` path `larp.exe` reads. The Windows instruction to place `controls.ini` next to `options.ini` does not apply to a Linux build.
