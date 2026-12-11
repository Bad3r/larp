# Running larp on Linux (Proton / Wine)

`larp.exe` compiles on Linux as a Windows `x86_64-pc-windows-msvc` binary via `cargo-xwin`, then runs through `umu-launcher` and Steam Proton (`vkd3d-proton`).

## Linux Documentation Hub

| Guide | What It Covers |
|---|---|
| **[DLLs, Runtimes & Debugging Libraries](dll.md)** | Opt-in native `d3dcompiler_47.dll`, VC++ 2015–2022 Redistributable, NVIDIA DLSS/NGX, AMD FSR/DittoSR, `SDL3.dll`, debugging DLLs (`dbghelp.dll`, `dxil.dll`, PIX, Aftermath), and Wine-builtin boundaries |
| **[GPU, Vulkan & Driver Configuration](gpu.md)** | NVIDIA (`vkd3d-proton`, `dxvk-nvapi`, shader caches), AMD Mesa RADV (patched `vkd3d-proton`, Wave32, RDNA 2 fixes, FSR 4 frame generation) |
| **[Controls, DualSense & Input on Linux](controls-and-input.md)** | Direct `hidraw` DualSense/DS4 stack, 4-channel USB haptics, controller speaker, PS5 icon overrides, QMK/VIA keyboards (`LARP_CONTROLS=mnk`), `SDL3.dll`, and custom `controls.ini` |
| **[Linux & Ported Environment Variables](environment-variables.md)** | `linux/setup.sh` / `linux/run.sh` launcher switches, short aliases, and Linux-ported `LARP_*` runtime variables |
| **[Linux Troubleshooting & FAQ](troubleshooting.md)** | Startup asserts, `libvkd3d-1.dll` / `d3dcompiler_47.dll` errors, RDNA 2 caches, controller permissions, compositors, and GPU fault logging |

**Upstream Guides:** [Setup & Quick Start](../setup-and-quickstart.md) · [Controls & Input](../controls-and-input.md) · [Environment Variables](../environment-variables.md) · [Troubleshooting & Crash Offsets](../troubleshooting-and-crashes.md) · [FAQ](../faq.md) · [Releases](../releases.md)

---

## Self-Contained Linux Support Highlights

- **Cross-compilation (`linux/build.sh`):** Builds `larp.exe` (`x86_64-pc-windows-msvc`) via `cargo-xwin` and compiles the `85` `.hlsl` replacement shaders into `.dxil` under `target/shader-replace/`.
- **Guided & Scripted Setup (`linux/setup.sh`):** Configures `~/.config/larp/linux.env`, initializes the Proton prefix outside the repo (`.larp-root`), and installs opt-in SHA-256-pinned Microsoft, NVIDIA, and AMD DLLs (see [dll.md](dll.md)).
- **Isolated Runtime (`linux/run.sh`):** Runs `umu-run` inside `unshare --user --map-current-user --net`, validates `LARP_*` against an allowlist, configures GPU defaults, and captures timestamped logs.
- **Phone-Camera Copy-Back (`LARP_PHONE_PHOTO_BACK`):** Reads back `960x536` linear `R8G8B8A8_UNORM` render targets so saved Gallery and SMS photos are not black.
- **Sony Direct-HID Stack, USB Haptics & Speaker:** Native DualSense/DS4 support via `Z:\dev\hidrawN` with adaptive triggers, 4-channel USB audio haptics, internal controller speaker routing, and PS5 icon overrides (see [controls-and-input.md](controls-and-input.md)).
- **Credits:** Linux/Proton adaptations and direct-HID/AMD/FSR4 features incorporate work from **Radicle `larp-linux`** (`GPL-3.0-or-later`).

Runtime caches, saves, logs, and the Proton prefix are always kept outside the repository because of `.larp-root` (`~/.local/share/larp` and `~/.cache/larp` by default, or `LARP_HOME` if configured).

---

Upstream's own Linux guide, [docs/linux.md](../linux.md), covers idle inhibition, FSR 4 on AMD and the choice of Proton.

## Requirements

### Nix / NixOS (`devenv`, `direnv`, or `nix develop`)

The included [devenv.nix](../../devenv.nix), [devenv.yaml](../../devenv.yaml), [.envrc](../../.envrc), and [flake.nix](../../flake.nix) provide every build and runtime dependency (`cargo-xwin`, unwrapped `clang-cl`, `lld-link`, `dxc`, `umu-run`, `winetricks`, `unzip`, `cabextract`, `msitools`, `util-linux`, `curl`, `shellcheck`). They also provide the Rust toolchain that [rust-toolchain.toml](../../rust-toolchain.toml) names, with the `x86_64-pc-windows-msvc` target, built through [rust-overlay](https://github.com/oxalica/rust-overlay) into the Nix store. No `rustup` is needed inside these shells. A rustup toolchain on NixOS stores Nix paths that garbage collection can delete, which breaks its linker.

Choose whichever workflow you prefer:

- **`devenv`**: run `devenv shell` in the repository root, or invoke the bundled commands (`larp-build`, `larp-setup`, `larp-run`, `larp-check`).
- **`direnv`**: run `direnv allow` once so entering the repository directory loads `devenv` automatically (falling back to `use flake` when `devenv` is not installed).
- **`nix develop` / scripts directly**: the scripts under `linux/` enter `nix develop` by themselves when `nix` is installed, the checkout has a `flake.nix` and a tool is missing. They start the shell from a copy of `flake.nix`, `flake.lock` and `rust-toolchain.toml` under the cache directory. Set `LARP_NO_NIX_AUTO=1` to turn this off.

### Arch / Fedora / Debian & Ubuntu

Install the cross-compile, extraction, and Proton runtime dependencies with your package manager:

- **Arch Linux**: `pacman -S clang lld llvm cargo-xwin directx-shader-compiler umu-launcher winetricks unzip cabextract msitools util-linux curl`
- **Fedora**: `dnf install clang lld llvm cargo-xwin directx-shader-compiler umu-launcher winetricks unzip cabextract msitools util-linux curl`
- **Debian / Ubuntu**: install `clang`, `lld`, `llvm`, `winetricks`, `unzip`, `cabextract`, `msitools`, `util-linux`, `curl`, `umu-launcher` (or Steam runtime), `cargo install cargo-xwin`, and `dxc` from the DirectXShaderCompiler releases.
- **All distros**: install the pinned Rust target via `rustup toolchain install 1.98.1 --profile minimal --target x86_64-pc-windows-msvc`.

Install **Proton - Experimental** through Steam (or set `PROTONPATH=/path/to/proton`). On X11/Wayland multi-GPU systems (e.g., Intel/AMD iGPU + discrete NVIDIA), ensure Vulkan ICDs are installed for your discrete GPU.

---

## Quickstart

1. **Cross-compile `larp.exe` and replacement DXIL shaders:**

   ```bash
   ./linux/build.sh --install-toolchain
   ```

   Pass `--diag` for diagnostics builds or `--tracy` for Tracy builds. `linux/build.sh` compiles the `.hlsl` sources into `.dxil` binaries under `target/shader-replace/`, and `linux/run.sh` points `LARP_SHADER_REPLACE` to that compiled `.dxil` directory automatically.

2. **Run the guided interactive setup:**

   Run `linux/setup.sh` in a terminal to walk through configuring `~/.config/larp/linux.env`, initializing the Proton prefix, installing native `d3dcompiler_47.dll` through `winetricks`, reviewing and accepting or skipping native VC++ 2015–2022 DLLs, optional debugging DLLs (`dxil.dll`, `dbghelp.dll`, PIX), `nvngx_dlss*.dll`, the AMD FSR DLLs, and NVIDIA Streamline, or providing local paths:

   ```bash
   ./linux/setup.sh
   ```

   For unattended or scripted setup, pass `--non-interactive` with explicit license opt-ins or local paths (see [dll.md](dll.md) for all license URLs and flags):

   ```bash
   VCREDIST_ACCEPT_LICENSE=1 DLSS_ACCEPT_LICENSE=1 FSR_ACCEPT_LICENSE=1 ./linux/setup.sh --non-interactive
   # Add optional debugging DLLs (dxil.dll, dbghelp.dll, PIX):
   DEBUG_DLLS_ACCEPT_LICENSE=1 ./linux/setup.sh --non-interactive
   ```

   Pass `--check` for a read-only status check.

3. **Launch the title:**

   ```bash
   ./linux/run.sh /path/to/game/game_scarlett_master.exe
   ```

   Pass `--log-level=warn` to show only warnings and errors from LARP tracing. The flag overrides `LARP_LOG` for this launch. Use a diagnostics build for `debug` or `trace` output.

   Full output is written to timestamped `logs/play-YYYYMMDD-HHMMSS.log` (symlinked at `play.log`) inside your data directory and streamed to the terminal (`--no-tail` disables streaming; `--dry-run` skips `--execute`). On non-zero exit, `linux/run.sh` prints key error lines and actionable hints.

---

## Persistent Configuration (`~/.config/larp/linux.env`)

Copy [linux/config.example.env](../../linux/config.example.env) to `~/.config/larp/linux.env` to store your local game path, custom data directory (`LARP_HOME`), Proton path, or preferred `LARP_*` defaults without modifying tracked files:

```bash
mkdir -p ~/.config/larp
cp linux/config.example.env ~/.config/larp/linux.env
```

Once configured, you can start the game simply with:

```bash
./linux/run.sh
```

`linux/run.sh` automatically populates `PRESSURE_VESSEL_FILESYSTEMS_RW` with non-standard directories outside `$HOME` and `/tmp` (such as `/games`, `/mnt`, `/data`, `/run/media/...`, or resolved external DLSS symlink targets) for Proton's `steamrt4` container. Because `steamrt4` already shares `$HOME` (under default `--share-home`) and `/tmp`, `PRESSURE_VESSEL_FILESYSTEMS_RW` stays empty by design when all configured paths live inside `$HOME` or `/tmp`. Unrecognized `LARP_*` environment variables outside the explicit runtime allowlist are stripped with a warning before launching `larp.exe`.

---

## Command Quick Reference

| Script | Key Flags | Purpose |
|---|---|---|
| [`linux/build.sh`](../../linux/build.sh) | `--install-toolchain`, `--check-deps`, `--diag`, `--tracy` | Cross-compiles `larp.exe` (`x86_64-pc-windows-msvc`) and compiles `85` `.dxil` replacement shaders. |
| [`linux/setup.sh`](../../linux/setup.sh) | `--check`, `--non-interactive`, `--accept-vcredist-license`, `--accept-dlss-license`, `--accept-fsr-license`, `--accept-streamline-license`, `--accept-dxil-license`, `--accept-dbghelp-license`, `--accept-pix-license`, `--accept-debug-licenses`, `--vcredist-dir <dir>`, `--dlss-dir <dir>`, `--dxil <path>`, `--dbghelp <path>`, `--pix-dir <dir>`, `--skip-*`, `--force-*` | Walks through `~/.config/larp/linux.env`, initializes the Proton prefix, installs `d3dcompiler_47.dll` through `winetricks`, and installs opt-in VC++ 2015–2022 DLLs, debugging DLLs, NVIDIA DLSS DLLs, AMD FSR DLLs, and NVIDIA Streamline. |
| [`linux/run.sh`](../../linux/run.sh) | `--dry-run`, `--print-env`, `--setup`, `--rebuild`, `--no-netns`, `--no-tail`, `--gpu auto\|nvidia\|amd`, `--profile release\|diag\|tracy`, `--log-level=<level>`, `-- <larp args>` | Launches `larp.exe` under `umu-run` with isolated netns, GPU defaults, and failure diagnostics. |

### Which build runs

`larp.exe` records the commit it was built from, followed by `-dirty` when the source (`apps`, `crates`, `shaders`, `Cargo.toml`, `Cargo.lock`, `rust-toolchain.toml`, `.cargo`) differed from that commit. It shows the stamp in the window title after `larp`, on the first line of its output (`larp           14f14a4`) and in `larp.exe --version`. A build made outside a git checkout says `unknown`.

`linux/run.sh` reads the stamp from the file and warns, on the terminal and in `play.log`, when `larp.exe` is not the build of the checkout: built from another commit, or built with or without uncommitted source changes that the checkout does not share. `linux/run.sh --rebuild` runs `linux/build.sh` for the selected `--profile` first and then launches the result.

---

## VRAM Profiles (`series-s` vs `series-x`), Saves & Shader Cache

- **VRAM profile (`series-x` vs `series-s`):** `linux/run.sh` defaults to `series-x`. For **8–12 GB VRAM** cards, pass extra arguments after `--` to run the Series S profile and cap streaming memory:
  ```bash
  ./linux/run.sh -- --console series-s --stream-budget 2500
  ```
- **Save directory (`7952987A`):** Saves and Xbox storage live under `$LARP_LINUX_DATA/data/7952987A/` (`~/.local/share/larp/data/7952987A/` or `$LARP_HOME/data/7952987A/`). When migrating saves from Windows, Darner, or VIctory, copy **both** `saves/` and `storage/` (never `settings.ini`).
- **Clearing shader caches:** Removing `$LARP_LINUX_CACHE` (`~/.cache/larp` or `$LARP_HOME/cache`) clears cached pipelines and shader artifacts without touching your saves or Proton prefix.

---

## Network Isolation & Linux Stability Defaults

- **Isolated network namespace**: `linux/run.sh` runs `umu-run` inside `unshare --user --map-current-user --net` by default, preventing outbound crash uploads (such as Backtrace) without breaking X11 or host audio. Pass `--no-netns` or set `LARP_NO_NETNS=1` to run in the host network namespace.
- **Controller hotplug in netns**: when network isolation is active, `linux/run.sh` sets `SDL_JOYSTICK_DISABLE_UDEV=1` (unless overridden to `0`) so SDL watches `/dev/input` instead of udev netlink sockets. If Wine detects an isolated namespace without `SDL_JOYSTICK_DISABLE_UDEV`, a startup diagnostic logs a warning.
- **Started from Steam (non-Steam shortcut, Game Mode)**: Steam turns on its Fossilize capture layer and points `MESA_SHADER_CACHE_DIR` and `MESA_SHADER_CACHE_MAX_SIZE` at its own shader cache. `linux/run.sh` always turns the layer off (`DISABLE_VK_LAYER_VALVE_steam_fossilize_1=1`) and unsets `STEAM_FOSSILIZE_*`. When Steam started it, it also drops the two Mesa variables unless `LARP_KEEP_STEAM_MESA_CACHE=1`. The Mesa cache then defaults to `$LARP_LINUX_CACHE/mesa` at `32G`. A `MESA_SHADER_CACHE_DIR` or `MESA_SHADER_CACHE_MAX_SIZE` set in `linux.env`, or for a start from a terminal, is used as it is.
- **Runtime stability env defaults**: `GLIBC_TUNABLES="glibc.pthread.rseq=0"` and `DISABLE_LSFGVK=1` are exported by default unless already set.

---

## First-Run Shader Pre-Warming & Overlays

- **Two-stage pipeline pre-warming**: on a cold first launch, `larp` pre-warms roughly `~60,000` startup pipelines while holding title input on the landing screen (`Compiling pipelines` bar at the top). Press **Cross (`X`) / `A` / `Enter`** after input unlocks to start loading, which triggers a second render-phase batch (`~23,500` pipelines). Both batches cache to disk for fast subsequent launches.
- **Overlays & windowing**:
  - `F9`: Toggle performance overlay.
  - `F10`: Toggle live `larp` settings menu (writes to `settings.ini`).
  - `Alt+Enter`: Toggle borderless fullscreen (`LARP_DISPLAY_MODE=borderless` can also be used safely at startup).
