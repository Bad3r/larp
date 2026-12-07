# Linux / Proton DLL Guide

This repository contains **zero** game files, Windows system DLLs, MSVC/Windows SDK redistributables, or GPU vendor binaries. All third-party DLLs are either supplied by the user or fetched opt-in by [`linux/setup.sh`](../../linux/setup.sh) into `$LARP_LINUX_CACHE` and the external Proton prefix (`$WINEPREFIX`).

**Back to:** [Linux Guide](README.md) · [GPU Guide](gpu.md) · [Environment Variables](environment-variables.md)

---

## 1. Required & Recommended Native Microsoft DLLs

### `d3dcompiler_47.dll` (Host Ray Tracing)

- **Source:** `Microsoft.Windows.SDK.CPP` (`10.0.26100.7705`) via NuGet (`c/Redist/D3D/x64/d3dcompiler_47.dll`, SHA-256 pinned in `linux/setup.sh`).
- **Installed path:** `$WINEPREFIX/pfx/drive_c/windows/system32/d3dcompiler_47.dll`.
- **Override:** `linux/run.sh` prepends `d3dcompiler_47=n,b` in `WINEDLLOVERRIDES`.
- **Why needed:** Wine's builtin `d3dcompiler_47.dll` (`vkd3d-shader`) fails to compile `RWByteAddressBuffer::Load4` (`E5005: Method 'Load4' is not defined`), which disables host ray tracing.
- **Install:**
  ```bash
  D3DCOMPILER_ACCEPT_LICENSE=1 ./linux/setup.sh
  # Or supply a local x64 copy:
  ./linux/setup.sh --d3dcompiler /path/to/d3dcompiler_47.dll
  ```

### Visual C++ 2015–2022 Redistributable (10 x64 DLLs)

Proton prefixes ship Wine-builtin reimplementations of the MSVC 14.x runtime. Both `game_scarlett_master.exe` (113 `MSVCP140.dll` imports, 24 `VCRUNTIME140*.dll` imports), `libHttpClient.GDK.dll`, `XboxBvhBuilder.dll`, `Bink2Scarlett.dll`, `larp-hle` (`files.rs`), and `larp.exe` call these DLLs directly.

- **Source:** Official Microsoft `VC_redist.x64.exe` (`14.44.35211.0`, SHA-256 `cc0ff0eb1dc3f5188ae6300faef32bf5beeba4bdd6e8e445a9184072096b713b`), unpacked with `cabextract` without executing any Windows binary.
- **Cached path:** `$LARP_LINUX_CACHE/vcredist/x64/`.
- **Installed path:** `$WINEPREFIX/pfx/drive_c/windows/system32/`.
- **Overrides:** `"<dll>"="native,builtin"` under `[Software\Wine\DllOverrides]` in `$WINEPREFIX/pfx/user.reg`.
- **DLLs installed:**
  - `vcruntime140.dll`
  - `vcruntime140_1.dll`
  - `msvcp140.dll`
  - `msvcp140_1.dll`
  - `msvcp140_2.dll`
  - `msvcp140_atomic_wait.dll`
  - `msvcp140_codecvt_ids.dll`
  - `concrt140.dll`
  - `vcomp140.dll`
  - `vccorlib140.dll`
- **Install:**
  ```bash
  VCREDIST_ACCEPT_LICENSE=1 ./linux/setup.sh
  # Or install from a local folder containing all 10 x64 DLLs:
  ./linux/setup.sh --vcredist-dir /path/to/x64-dlls
  ```
- **Do not replace `ucrtbase.dll`:** Keep Wine's builtin `ucrtbase.dll` intact; it integrates directly with Wine's `ntdll.dll`.
- **Do not copy game-directory `14.29` DLLs into `system32`:** `larp-hle` resolves host DLLs via `LOAD_LIBRARY_SEARCH_SYSTEM32` (`crates/larp-hle/src/host.rs`), and `larp.exe` targets a newer MSVC runtime ABI than older game-redistributed `14.29` copies.

---

## 2. Optional GPU Upscaling & Frame Generation DLLs

### NVIDIA DLSS / NGX / Streamline

- **Official DLSS (`NVIDIA/DLSS` `v310.9.16`):** `nvngx_dlss.dll`, `nvngx_dlssg.dll` (frame generation), and `nvngx_dlssd.dll` (ray reconstruction) can be downloaded opt-in via `DLSS_ACCEPT_LICENSE=1 ./linux/setup.sh` (or linked from your own directory via `--dlss-dir /path/to/dir`). They are stored in `$LARP_LINUX_DLSS_DIR` (`$LARP_LINUX_DATA/dlss`) and exposed to `larp.exe` via `LARP_DLSS_PATH`.
- **Driver fallback warning:** Without the `v310.9.16` download, `setup.sh` symlinks `nvngx_dlssg.dll` and `nvngx_dlssd.dll` from your NVIDIA driver's Wine directory (for example `/run/opengl-driver/lib/nvidia/wine/`). Driver `620.73`'s `nvngx_dlssg.dll` (`310.2.1`) fails `larp`'s frame generation with `0xbad00005` ("cached size cannot be zero"); `DLSS_ACCEPT_LICENSE=1` replaces that link with the working `v310.9.16` DLL.
- **NGX bridge (`_nvngx.dll`, `nvngx.dll`):** Provided automatically by the host NVIDIA driver inside `system32` when Proton initializes the prefix.
- **NVIDIA Streamline (`LARP_FG_BACKEND=streamline`):** Optional opt-in frame generation backend (`sl.interposer.dll`, `sl.common.dll`, `sl.dlss_g.dll`, `sl.reflex.dll`, `sl.pcl.dll`, `nvngx_dlssg.dll`) pointed to by `LARP_STREAMLINE_DIR`. Not needed for the default `ngx` backend. `STREAMLINE_ACCEPT_LICENSE=1 ./linux/setup.sh` downloads the `NVIDIA-RTX/Streamline` `v2.14.16` SDK (276 MB, SHA-256 pinned; license: <https://github.com/NVIDIA-RTX/Streamline/blob/v2.14.16/license.txt>) and installs its 13 x64 DLLs in `$LARP_LINUX_DATA/streamline`. `linux/run.sh` sets `LARP_STREAMLINE_DIR` to that folder when you have not set it.

### AMD FidelityFX (FSR) & DittoSR

- **AMD FSR (`LARP_FSR_PATH`):** `FSR_ACCEPT_LICENSE=1 ./linux/setup.sh` downloads `amd_fidelityfx_loader_dx12.dll`, `amd_fidelityfx_upscaler_dx12.dll`, and `amd_fidelityfx_framegeneration_dx12.dll` from the AMD FidelityFX SDK `v2.4.0` (SHA-256 pinned; license: <https://github.com/GPUOpen-LibrariesAndSDKs/FidelityFX-SDK/blob/v2.4.0/docs/license.md>) into `$LARP_LINUX_DATA/fsr`, on any GPU. `linux/run.sh` sets `LARP_FSR_PATH` to that folder when you have not set it. To use your own DLLs, set `LARP_FSR_PATH` to their folder; `linux/run.sh` converts Linux paths or accepts `Z:\...` Windows paths.
- **AMD FSR 4 Frame Generation (`--fsr4-fg`):** Place 64-bit `amdxcffx64.dll` in `$LARP_LINUX_DATA/fsr4/` or `$LARP_LINUX_DATA/fsr/`. `linux/run.sh` installs it into `system32` on AMD GPUs and sets `FSR4_UPGRADE=1` when `--fsr4-fg` / `LARP_FSR4_FG=1` is enabled.
- **Patched `vkd3d-proton` for AMD RADV:** Shipped in [`linux/vkd3d-proton/`](../../linux/vkd3d-proton) (`d3d12.dll` and `d3d12core.dll`) for AMD GPUs only (see [gpu.md](gpu.md)).
- **DittoSR (`LARP_DITTOSR_PATH`):** Point `LARP_DITTOSR_PATH` at the folder holding DittoSR's `amd_fidelityfx_dx12.dll` and `dittosr.ini`.

---

## 3. Controller Input (`SDL3.dll`)

- `larp.exe` loads `SDL3.dll` from `LARP_SDL_PATH` for host gamepads when direct Sony HID (`LARP_SONY_PAD`) is off or a non-Sony controller is used.
- `linux/run.sh` exposes `LARP_SDL_PATH` to Pressure Vessel and converts Linux paths to `Z:\...` automatically.

---

## 4. Optional Debugging DLLs

Debugging DLLs are **opt-in** in `linux/setup.sh` (pass `--accept-debug-licenses` / `DEBUG_DLLS_ACCEPT_LICENSE=1` for all three automated downloads below, or select individually).

### `dbghelp.dll` (Native Crash Minidumps)

- **Source:** `Microsoft.Debugging.Platform.DbgEng` (`20260319.1511.0`, `content/amd64/dbghelp.dll`) via NuGet.
- **Installed path:** `$WINEPREFIX/pfx/drive_c/windows/system32/dbghelp.dll` (replaces Proton's builtin symlink atomically without modifying the Proton installation).
- **Override:** `"dbghelp"="native,builtin"` in `$WINEPREFIX/pfx/user.reg`.
- **Purpose:** Used by the title's crash reporter when writing minidumps.
- **Install:**
  ```bash
  DBGHELP_ACCEPT_LICENSE=1 ./linux/setup.sh
  # Or local x64 copy:
  ./linux/setup.sh --dbghelp /path/to/dbghelp.dll
  ```

### `dxil.dll` (Offline DXIL Shader Validator)

- **Source:** `Microsoft.Windows.SDK.CPP` (`10.0.26100.7705`, `c/Redist/D3D/x64/dxil.dll`) via NuGet — the same archive used for `d3dcompiler_47.dll`.
- **Installed paths:**
  - `$WINEPREFIX/pfx/drive_c/Program Files (x86)/Windows Kits/10/bin/10.0.26100.0/x64/dxil.dll`
  - `$WINEPREFIX/pfx/drive_c/windows/system32/dxil.dll`
- **Purpose:** Checked by `crates/larp-shader/src/emit/validator.rs` (`LARP_DXIL`) to validate emitted DXIL shaders.
- **Install:**
  ```bash
  DXIL_ACCEPT_LICENSE=1 ./linux/setup.sh
  # Or local x64 copy:
  ./linux/setup.sh --dxil /path/to/dxil.dll
  ```

### `WinPixGpuCapturer.dll` & `WinPixTimingCapturer.dll` (Microsoft PIX)

- **Source:** Official `PIX-2612.02-Installer-x64.exe` (~452 MB), unpacked via `cabextract` + `msiextract` (`msitools`) without running any `.exe`.
- **Installed path:** `$WINEPREFIX/pfx/drive_c/Program Files/Microsoft PIX/2612.02/`.
- **Activation & Caveat:** Loaded by `crates/larp-gpu/src/pix.rs` only when `LARP_PIX=1` is set. Keep `LARP_PIX` unset for normal play; PIX capture libraries target Windows D3D12 and may fail to attach or behave unpredictably under Wine/`vkd3d-proton`.
- **Install:**
  ```bash
  PIX_ACCEPT_LICENSE=1 ./linux/setup.sh
  # Or local directory containing both DLLs:
  ./linux/setup.sh --pix-dir /path/to/pix-version-dir
  ```

### `GFSDK_Aftermath_Lib.x64.dll` (NVIDIA Nsight Aftermath — Manual Only)

- **Requirements:** `crates/larp-gpu/src/aftermath.rs` requires NVIDIA Nsight Aftermath SDK **v2.27** (`GFSDK_Aftermath_Version_API = 0x21B`) and is compiled only when building with `--features aftermath`.
- **Login gate:** Official downloads from <https://developer.nvidia.com/nsight-aftermath> require logging into the NVIDIA Developer Program, so `linux/setup.sh` cannot download this file automatically.
- **Do not use older copies:** Game-bundled copies such as `2.8.0.0` fail the API version check.
- **Linux/Proton limitation:** `aftermath.rs` explicitly disables Aftermath under Wine/Proton (`vkd3d-proton` does not expose NVIDIA's Windows D3D12 driver crash-dump interface). For GPU fault diagnostics on Linux, run with `VKD3D_CONFIG=fault VKD3D_DEBUG=err` instead.
- **Windows / staging path:** If using Aftermath on native Windows, stage `GFSDK_Aftermath_Lib.x64.dll` (`v2.27`) under `$LARP_LINUX_DATA/debug/aftermath/` (`LARP_AFTERMATH_PATH`), build with `--features aftermath`, and set `LARP_AFTERMATH=<dump_dir>`.

---

## 5. DLLs That Must Stay Proton / Wine-Builtin

Do **not** replace these with Windows system binaries:

- **`d3d12.dll` and `d3d12core.dll`:** Must remain `vkd3d-proton` (Proton's own on NVIDIA unless `LARP_VKD3D_PROTON_DIR` names one, or [`linux/vkd3d-proton/`](../../linux/vkd3d-proton) on AMD). Never place Microsoft's Agility SDK `D3D12\D3D12Core.dll` beside `larp.exe` on Linux.
- **`dxgi.dll`:** Must remain DXVK (`WINEDLLOVERRIDES="dxgi=n,b"`). Wine's builtin `dxgi.dll` causes pre-draw crashes in `libvkd3d-1.dll`.
- **`nvapi64.dll` and `nvofapi64.dll`:** Must remain Proton's `dxvk-nvapi` (`PROTON_FORCE_NVAPI=1`).
- **`xaudio2_9.dll`:** Proton's FAudio-backed builtin avoids Windows CoreAudio/WinRT dependencies.
- **`ucrtbase.dll`:** Tightly coupled to Wine's `ntdll.dll`.
- **`mfplat.dll`, `mfreadwrite.dll`, and core OS Win32 DLLs (`ntdll`, `kernel32`, `kernelbase`, `advapi32`, `ole32`, `combase`, `rpcrt4`, `ws2_32`, `winhttp`, `winmm`, `hid`, `setupapi`, `xinput1_4`):** Must remain Wine/Proton builtins.

---

## 6. `WINEDLLOVERRIDES`, `user.reg`, and Prefix Refresh

- `linux/run.sh` strips inherited overrides for `d3d12`, `d3d12core`, `dxgi`, `d3d11`, and `d3dcompiler_47` (preventing Steam non-Steam shortcut overrides like `dxgi=b` from breaking DXVK), then enforces `dxgi=n,b;d3dcompiler_47=n,b` (plus `d3d12=n,b;d3d12core=n,b` when a patched or custom `vkd3d-proton` is installed: AMD, or NVIDIA with `LARP_VKD3D_PROTON_DIR`).
- Do not pin `"*d3dcompiler_47"="native"` in `user.reg`; `linux/run.sh`'s `d3dcompiler_47=n,b` already prefers the native DLL while preserving fallback if removed.
- If a Proton update overwrites files in `$WINEPREFIX/pfx/drive_c/windows/system32/`, re-apply cached native DLLs without redownloading:
  ```bash
  ./linux/setup.sh --non-interactive --force-d3dcompiler --force-vcredist
  # Add --force-dbghelp --force-dxil --force-pix if debugging DLLs are installed
  ```

---

## 7. Opt-In Download License URLs

| Component | Package / Source | License / Terms URL |
|---|---|---|
| `d3dcompiler_47.dll` & `dxil.dll` | `Microsoft.Windows.SDK.CPP` (`10.0.26100.7705`) | <https://aka.ms/WinSDKLicenseURL> |
| `dbghelp.dll` | `Microsoft.Debugging.Platform.DbgEng` (`20260319.1511.0`) | <https://aka.ms/WinSDKLicenseURL> |
| Visual C++ 2015–2022 (`x64`) | `VC_redist.x64.exe` (`14.44.35211.0`) | <https://visualstudio.microsoft.com/license-terms/vs2022-ga-community/> |
| Microsoft PIX (`2612.02`) | `PIX-2612.02-Installer-x64.exe` | <https://devblogs.microsoft.com/pix/download/> |
| NVIDIA DLSS (`v310.9.16`) | `NVIDIA/DLSS` GitHub release | <https://github.com/NVIDIA/DLSS/blob/v310.9.16/LICENSE.txt> |
| NVIDIA Nsight Aftermath (`v2.27`) | NVIDIA Developer (manual) | <https://developer.nvidia.com/nsight-aftermath> |
