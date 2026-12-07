# Linux & Ported Environment Variables

**Back to:** [Linux Guide](README.md) · [Upstream Environment Variables](../environment-variables.md)

---

## 1. Launcher & Setup Variables (`linux/setup.sh` & `linux/run.sh`)

Set these in `~/.config/larp/linux.env` or in your shell environment. Unrecognized `LARP_*` variables outside the explicit allowlist in `linux/run.sh` are stripped with a warning before invoking `larp.exe`.

| Variable | Default | Purpose |
|---|---|---|
| `LARP_HOME` | `~/.local/share/larp` | Base directory outside the git repo for `pfx/`, `cache/`, `data/`, `dlss/`, `logs/`, and `play.log`. |
| `LARP_GAME_EXE` | unset | Path to `game_scarlett_master.exe` or its folder (persisted in `~/.config/larp/linux.env`). |
| `LARP_LINUX_CONFIG` | `~/.config/larp/linux.env` | Overrides path to the persistent Linux config file. |
| `LARP_LINUX_GPU` | `auto` | Overrides GPU vendor detection (`auto`, `nvidia`, `amd`). |
| `PROTONPATH` | auto-detected | Overrides the Steam Proton directory passed to `umu-run`. |
| `WINEDLLOVERRIDES` | `dxgi=n,b;d3dcompiler_47=n,b` | Prepended by `linux/run.sh` (inherited `d3d12`, `d3d12core`, `dxgi`, `d3d11`, `d3dcompiler_47` entries are stripped first so DXVK and native `d3dcompiler_47.dll` stay active). |
| `D3DCOMPILER_ACCEPT_LICENSE` | `0` | Set `1` for unattended opt-in NuGet extraction of native x64 `d3dcompiler_47.dll` in `linux/setup.sh`. |
| `D3DCOMPILER_47` | unset | Path to a user-supplied native x64 `d3dcompiler_47.dll` for `linux/setup.sh`. |
| `VCREDIST_ACCEPT_LICENSE` | `0` | Set `1` for unattended opt-in extraction of the 10 native x64 VC++ 2015–2022 DLLs from `VC_redist.x64.exe`. |
| `VCREDIST_DIR` | unset | Directory containing user-supplied native x64 VC++ 2015–2022 DLLs. |
| `DLSS_ACCEPT_LICENSE` | `0` | Set `1` for unattended opt-in download of x64 `nvngx_dlss.dll`, `nvngx_dlssg.dll`, and `nvngx_dlssd.dll` (`NVIDIA/DLSS` `v310.9.16`). |
| `FSR_ACCEPT_LICENSE` | `0` | Set `1` for unattended opt-in download of the x64 AMD FidelityFX SDK `v2.4.0` FSR DLLs into `$LARP_LINUX_DATA/fsr`. |
| `STREAMLINE_ACCEPT_LICENSE` | `0` | Set `1` for unattended opt-in download of NVIDIA Streamline `v2.14.16` into `$LARP_LINUX_DATA/streamline` (NVIDIA GPUs only). |
| `LARP_DLSS_SOURCE_DIR` | unset | Directory containing a user-supplied x64 `nvngx_dlss.dll`. |
| `DXIL_ACCEPT_LICENSE` | `0` | Set `1` for unattended opt-in extraction of `dxil.dll` from `Microsoft.Windows.SDK.CPP` (also enabled when `D3DCOMPILER_ACCEPT_LICENSE=1`). |
| `DXIL_DLL` | unset | Path to a user-supplied native x64 `dxil.dll`. |
| `DBGHELP_ACCEPT_LICENSE` | `0` | Set `1` for unattended opt-in extraction of `dbghelp.dll` from `Microsoft.Debugging.Platform.DbgEng`. |
| `DBGHELP_DLL` | unset | Path to a user-supplied native x64 `dbghelp.dll`. |
| `PIX_ACCEPT_LICENSE` | `0` | Set `1` for unattended opt-in extraction of `WinPixGpuCapturer.dll` and `WinPixTimingCapturer.dll` from `PIX-2612.02-Installer-x64.exe`. |
| `PIX_DIR` | unset | Directory containing user-supplied `WinPixGpuCapturer.dll` and `WinPixTimingCapturer.dll`. |
| `DEBUG_DLLS_ACCEPT_LICENSE` | `0` | Set `1` to enable `DXIL_ACCEPT_LICENSE`, `DBGHELP_ACCEPT_LICENSE`, and `PIX_ACCEPT_LICENSE` together. |
| `LARP_NO_NETNS` | `0` | Set `1` (or `--no-netns`) to disable `unshare --user --map-current-user --net` network isolation. |
| `SDL_JOYSTICK_DISABLE_UDEV` | `1` (in netns) | Watches `/dev/input` so hotplugged controllers reach Wine inside an isolated netns. |
| `LARP_KEEP_STEAM_MESA_CACHE` | `0` | Set `1` to keep Steam's `MESA_SHADER_CACHE_*` when launched via a Steam shortcut. |
| `LARP_NIX_AUTO` | `0` | Set `1` so `linux/*.sh` automatically re-exec inside `nix develop "path:."` when tools are missing. |
| `LARP_VKD3D_PROTON_DIR` | unset | Overrides the patched `vkd3d-proton` folder (`d3d12.dll` + `d3d12core.dll`) on AMD. On NVIDIA it installs a `vkd3d-proton` of your own from that folder; unset, NVIDIA keeps Proton's own. |
| `LARP_FSR4_FG` | `0` | Set `1` (or `--fsr4-fg`) on AMD to enable FSR 4 frame generation (`FSR4_UPGRADE=1` + `DXIL_SPIRV_CONFIG=wmma_rdna3_workaround`). |
| `VKD3D_FORCE_WAVE32` | `1` (on AMD) | Caps `WaveLaneCountMax` to `32` on Mesa RADV when using patched `vkd3d-proton`. |
| `GLIBC_TUNABLES` | `glibc.pthread.rseq=0` | Disables `rseq` under Wine for thread stability. |
| `DISABLE_LSFGVK` | `1` | Disables Lossless Scaling Vulkan layer interference unless explicitly overridden. |

---

## 2. Linux-Ported & Extended Runtime Variables (`larp.exe`)

All variables below are allowlisted in `linux/run.sh`. Short aliases from `larp-linux` (such as `SONY_PAD`, `PHONE_PHOTO_BACK`, `OWNED_DURABLES`) are mapped automatically to their `LARP_*` counterparts.

### Input, Sony HID & Audio

| Variable | Values / Default | Description |
|---|---|---|
| `LARP_SONY_PAD` | `1` under Wine (`0` disables) | Direct-HID DualSense/DS4 stack via `Z:\dev\hidrawN` with RGB lightbar, adaptive triggers, and USB audio haptics; disables the XInput/HID hook to avoid contention. |
| `LARP_DUALSENSE_RUMBLE` | `1` | Set `0` to disable HID motor rumble while keeping 4-channel USB audio haptics. |
| `LARP_RUMBLE_GAIN` | `0.5`–`8` (default `1`) | Sony pad motor strength multiplier. |
| `LARP_HAPTICS_GAIN_DB` | float dB (default `8.0`) | DualSense 4-channel 48 kHz USB audio haptics gain in dB. |
| `LARP_HAPTICS_LOG` | `0`, `1` (default `0`) | Logs DualSense USB audio haptics initialization and routing events. |
| `LARP_SPEAKER` | auto / `0` / `1` | Routes controller-speaker audio (phone, GPS, radio) to the DualSense USB speaker (auto when DualSense is on USB at launch; `1` forces routing even if plugged in later). |
| `LARP_SPEAKER_GAIN_DB` | float dB (default `10`) | DualSense internal-speaker gain in dB (also live in `F10`). |
| `LARP_SPEAKER_SCANNER` | `0`, `1` (default `0`) | Set `1` to mirror police scanner audio onto the DualSense speaker. |
| `LARP_PAD_EFFECTS_LOG` | `0`, `1` (default `0`) | Logs decoded pad effect events and trigger effect changes. |
| `LARP_DUALSENSE_ICONS` | `auto`, `0`, `1` (default `auto`) | PlayStation button prompts: `auto` when a Sony pad is connected at first load, `1` always, `0` never. |
| `LARP_DUALSENSE_ICONS_PATH` | `<dir>` (`$LARP_LINUX_DATA/data/dualsense-icons`) | Directory containing user-supplied `platform.ttpf` and/or `platform_ps5.input_icons.gfx`. |
| `LARP_SDL_PATH` | `<dir>` | Folder containing native x64 `SDL3.dll` for host gamepads. |
| `LARP_CONTROLS_INI` | `<path>` | Explicit path to a custom `controls.ini` keybind file (`linux/run.sh` converts Linux paths to `Z:\...`). |

### Upscalers, Frame Generation & Display

| Variable | Values / Default | Description |
|---|---|---|
| `LARP_UPSCALER` | `off`, `dlss`, `fsr`, `dittosr` (or `0`..`3`) | Selects the active upscaler (`linux/run.sh` defaults to `dlss` / `fsr` when present). |
| `LARP_UPSCALER_SCALE` | `native`, `ultra quality`, `quality`, `balanced`, `performance`, `ultra performance`, or `0.33..1.0` | Internal render scale factor (`linux/run.sh` defaults to `balanced` when an upscaler is active; set it empty, `LARP_UPSCALER_SCALE=`, to choose it in the layer's menu instead). |
| `LARP_SHARPENING` | `off` or `0.0..1.0` (default `off`) | Upscaler sharpening pass intensity. |
| `LARP_REFLEX` | `off`, `on`, `boost` | NVIDIA Reflex low-latency mode (`linux/run.sh` defaults to `boost` with DLSS). |
| `LARP_FRAME_GENERATION` | `off`, `2x`, `3x`, `4x` | Frame generation multiplier (`linux/run.sh` defaults to `2x` when `nvngx_dlssg.dll` is present; set it empty, `LARP_FRAME_GENERATION=`, to choose it in the layer's menu instead). |
| `LARP_FRAME_GENERATOR` | `dlss`, `fsr`, `mvfg`, `ditto` (or `1`..`4`) | Chooses the frame generation backend (`linux/run.sh` defaults to `dlss` with `nvngx_dlssg.dll`; set it empty to choose it in the layer's menu). A setting a variable fixes is locked in the menu. |
| `LARP_FSR_FG_PROXY` | `0`, `1` (default `0`) | Wraps swap chain in AMD's frame generation swap chain when using FSR FG (short alias `FSR_FG_PROXY`). |
| `LARP_FSR_SWAPCHAIN_VERSION` | string (default newest FSR 4) | Version selector for AMD FG swap chain under `LARP_FSR_FG_PROXY=1` (short alias `FSR_SWAPCHAIN_VERSION`). |

### Shaders, Ray Tracing, Storage & Diagnostics

| Variable | Values / Default | Description |
|---|---|---|
| `LARP_PHONE_PHOTO_BACK` | `0`, `1` (default `1`) | Reads back `960x536` linear `R8G8B8A8_UNORM` render targets so saved Gallery and SMS photos are not black (short alias `PHONE_PHOTO_BACK`). |
| `LARP_OWNED_DURABLES` | `none`, `<ID1>,<ID2>` | Xbox Store durable add-on IDs reported as licensed offline (short aliases `LARP_OWNED`, `OWNED_DURABLES`). |
| `LARP_HEAP_FIRST_LANE` | `0`, `1` (`1` on RDNA 2, else `0`) | Pixel-shader `WaveReadLaneFirst` before view-heap clamp (part of shader cache key; short alias `HEAP_FIRST_LANE`). |
| `LARP_HEAP_NONUNIFORM` | `default`, `on`/`1`, `off`/`0`/`none`, `<hash>,...` | Marks non-constant heap indices `NonUniformResourceIndex` (`3e28ebd6128bd351` on RDNA 2; part of shader cache key; short alias `HEAP_NONUNIFORM`). |
| `LARP_MESH_COUNTS` | `exact` (unset by default) | Mesh shaders with `GS_ALLOC_REQ` declare requested output counts instead of maxima (short alias `MESH_COUNTS`). |
| `LARP_RT_COPY_SRV` | `0`, `1` (default `0`) | Experimental AMD RDNA 2 ray-tracing triangle pool read-only SRV workaround under RADV (short alias `RT_COPY_SRV`). |
| `LARP_SHADER_REPLACE` | `<dir>`, `0` | Directory containing compiled `.dxil` replacement shaders (`target/shader-replace/` built by `linux/build.sh`; do not point at raw `.hlsl` sources). |
| `LARP_CACHE_GC` | `0`/`off`/`false`, `1` (default enabled) | Automatically prunes stale pipeline blobs, unused host folders, and old translated shader generations after a complete menu warm-up; set `0` to keep all old entries (short alias `CACHE_GC`). |
| `LARP_DSTORAGE_STAGING_MB` | `16..512` (`128` in `run.sh`) | DirectStorage staging buffer size in MiB. |
| `LARP_DSTORAGE_CACHE_GB` | integer GiB (`64` in `run.sh`) | Maximum DirectStorage decoded-asset disk cache size in GiB. |
| `LARP_TRANSFER_STATS` | `0`, `1` (default `0`) | Logs queue copy/submission counts every 10 s (short alias `TRANSFER_STATS`). |
| `LARP_SHADER_OPT` | `0`, `1` | Short alias `SHADER_OPT` forwarded by `linux/run.sh`. |
| `LARP_MESH_EDGE_FLAGS` | `0`, `1` | Short alias `MESH_EDGE_FLAGS` forwarded by `linux/run.sh`. |
