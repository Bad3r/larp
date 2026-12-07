# Linux GPU & Driver Configuration

**Back to:** [Linux Guide](README.md) · [DLL Guide](dll.md) · [Troubleshooting](troubleshooting.md)

---

## NVIDIA

- Enables `VKD3D_CONFIG=pipeline_library_app_cache,no_descriptor_heap`, `PROTON_FORCE_NVAPI=1`, `VKD3D_FILTER_DEVICE_NAME=NVIDIA`, `DXVK_FILTER_DEVICE_NAME=NVIDIA`, and persistent NVIDIA GL/Vulkan shader caches outside the repo.
- Enables `LARP_UPSCALER=dlss`, `LARP_UPSCALER_SCALE=balanced`, and `LARP_REFLEX=boost` when `nvngx_dlss.dll` is present, plus `LARP_FRAME_GENERATION=2x` (`LARP_FRAME_GENERATOR=dlss`) when `nvngx_dlssg.dll` is present.
- `VKD3D_CONFIG=pipeline_library_app_cache` keeps compiled pipelines in `larp`'s own disk cache instead of duplicating them in `vkd3d-proton.cache`. `no_descriptor_heap` makes `vkd3d-proton` use `VK_EXT_descriptor_buffer` instead of `VK_EXT_descriptor_heap`, which was chosen for `vkd3d-proton` 3.2 on the NVIDIA 620 drivers.
- Windows `nvidiaProfileInspector` and `larp nv-profile` (which raise the Windows D3D12 DRS shader heap cap `0x001ABC0F` from 512 MiB to 1024/2048 MiB) do not apply under Linux/Proton, because rendering goes through Vulkan + `vkd3d-proton` rather than Windows D3D12 DRS. Shader caching is handled instead by `VKD3D_CONFIG=pipeline_library_app_cache`, `__GL_SHADER_DISK_CACHE=1`, and `__GL_SHADER_DISK_CACHE_SKIP_CLEANUP=1`, and DLSS presets use `LARP_DLSS_PRESET`.

---

## AMD (Mesa RADV)

- Defaults `AMD_VULKAN_ICD=RADV`, `VKD3D_CONFIG=pipeline_library_app_cache,no_descriptor_heap`, and `VKD3D_FORCE_WAVE32=1`.
- [`linux/vkd3d-proton/`](../../linux/vkd3d-proton) ships a prebuilt 64-bit `d3d12.dll` and `d3d12core.dll`, which `linux/run.sh` installs into the prefix on AMD. They are [vkd3d-proton](https://github.com/HansKristian-Work/vkd3d-proton) at commit `71cae091b065` (its `subprojects/dxil-spirv` at `b540c8a2484e`) with the two patches under [`patches/`](../../patches), taken from `larp-linux`; `vkd3d-proton` is under the LGPL 2.1 ([`linux/vkd3d-proton/LICENSE`](../../linux/vkd3d-proton/LICENSE)):
  - [`patches/vkd3d-proton-wave32.patch`](../../patches/vkd3d-proton-wave32.patch): honors `VKD3D_FORCE_WAVE32=1` by capping `WaveLaneCountMax` to `32` so compute shaders stay active.
  - [`patches/dxil-spirv-typed-uav-coherence.patch`](../../patches/dxil-spirv-typed-uav-coherence.patch): preserves typed UAV coherence across workgroup barriers to avoid skinning/face-network artifacts.
- The shipped DLLs are built with `-Denable_extended_emulation=true`. Without it, `vkd3d-proton` turns off WMMA on cards without FP8 matrix support (RDNA 3), and FSR 4 frame generation draws black frames (`Missing sufficient features to expose WMMA.`). With it, and with `DXIL_SPIRV_CONFIG=wmma_rdna3_workaround` (set by `--fsr4-fg`), RDNA 3 runs FSR 4 frame generation's FP8 shaders emulated in FP16.
- To use a build of your own instead, check out that commit with its submodules, apply `patches/vkd3d-proton-wave32.patch` at the top and `patches/dxil-spirv-typed-uav-coherence.patch` in `subprojects/dxil-spirv`, then build:

  ```bash
  meson setup --cross-file build-win64.txt --buildtype release --strip \
    -Denable_extended_emulation=true \
    --prefix "$PWD/inst" --bindir x64 --libdir x64 build-x64
  ninja -C build-x64 install
  ```

  Place the resulting `inst/x64/d3d12.dll` and `d3d12core.dll` in `$LARP_LINUX_DATA/vkd3d-proton/` (or set `LARP_VKD3D_PROTON_DIR`); either wins over the shipped build. On NVIDIA only `LARP_VKD3D_PROTON_DIR` is read, and without it the launcher leaves Proton's own `vkd3d-proton` in place. Optional `amdxcffx64.dll` for FSR 4 goes in `$LARP_LINUX_DATA/fsr4/` or `$LARP_LINUX_DATA/fsr/`. `linux/run.sh` installs them atomically into the prefix.
- The log's `[launcher] vkd3d-proton=` line says which build `linux/run.sh` installed: `patched (<dir>)` or `Proton's own`. Without the patched build `VKD3D_FORCE_WAVE32` does nothing; the log says so, and an AMD run warns.
- Proton's prefix setup copies its own `d3d12.dll` and `d3d12core.dll` into `system32` on every `umu-run` launch, after `linux/run.sh` installed the patched pair. The `[launcher] vkd3d-proton in the prefix after the run:` line therefore records which build the run really had, and the launcher warns when Proton replaced the patched build.
- With the FSR DLLs that `FSR_ACCEPT_LICENSE=1 ./linux/setup.sh` installs in `$LARP_LINUX_DATA/fsr`, or your own `amd_fidelityfx_loader_dx12.dll` with `LARP_FSR_PATH` pointing at its folder (as a `Z:\...` Windows path or Linux path), `linux/run.sh` enables FSR upscaling automatically.
- `linux/run.sh --fsr4-fg` (or `LARP_FSR4_FG=1` in `linux.env`) sets up FSR 4 frame generation. It exports `FSR4_UPGRADE=1`, so Proton's `amdxc64.dll` passes every FidelityFX request to the FSR 4 driver DLL. It also exports `DXIL_SPIRV_CONFIG=wmma_rdna3_workaround`, so RDNA 3 runs the FP8 matrix work emulated (see the shipped `vkd3d-proton` above). It needs a 64-bit `amdxcffx64.dll` in `$LARP_LINUX_DATA/fsr4/` or `$LARP_LINUX_DATA/fsr/`, and stops if there is none. Choose FSR as the frame generator in the `F10` menu. On RDNA 3 the first frame generation of a run compiles the emulated FP8 model, which freezes the picture for some seconds; `larp.exe` feeds the title's watchdog meanwhile. FSR 4's upscaler keeps its INT8 model, because `larp.exe` hides `DXIL_SPIRV_CONFIG` while the upscaler is made. The log's `[launcher] vkd3d-proton=` line shows `fsr4_fg=on`, `off`, or `off (not AMD)`. On another vendor's GPU the option is ignored with a warning.
