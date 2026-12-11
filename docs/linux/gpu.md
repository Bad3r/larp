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
- The shipped DLLs are built with `-Denable_extended_emulation=true`, which enables FP16 emulation of FP8 matrix operations on hardware without native FP8 WMMA support.
- To use a build of your own instead, check out that commit with its submodules, apply `patches/vkd3d-proton-wave32.patch` at the top and `patches/dxil-spirv-typed-uav-coherence.patch` in `subprojects/dxil-spirv`, then build:

  ```bash
  meson setup --cross-file build-win64.txt --buildtype release --strip \
    -Denable_extended_emulation=true \
    --prefix "$PWD/inst" --bindir x64 --libdir x64 build-x64
  ninja -C build-x64 install
  ```

  Place the resulting `inst/x64/d3d12.dll` and `d3d12core.dll` in `$LARP_LINUX_DATA/vkd3d-proton/` (or set `LARP_VKD3D_PROTON_DIR`); either wins over the shipped build. On NVIDIA only `LARP_VKD3D_PROTON_DIR` is read, and without it the launcher leaves Proton's own `vkd3d-proton` in place. `linux/run.sh` installs them atomically into the prefix.
- The log's `[launcher] vkd3d-proton=` line says which build `linux/run.sh` installed: `patched (<dir>)` or `Proton's own`. Without the patched build `VKD3D_FORCE_WAVE32` does nothing; the log says so, and an AMD run warns.
- Proton's prefix setup copies its own `d3d12.dll` and `d3d12core.dll` into `system32` on every `umu-run` launch, after `linux/run.sh` installed the patched pair. The `[launcher] vkd3d-proton in the prefix after the run:` line therefore records which build the run really had, and the launcher warns when Proton replaced the patched build.
- With the FSR DLLs that `FSR_ACCEPT_LICENSE=1 ./linux/setup.sh` installs in `LARP_LINUX_FSR_DIR` (default `$LARP_LINUX_DATA/fsr`; on AMD it fetches them without asking), or your own `amd_fidelityfx_loader_dx12.dll` with `LARP_FSR_PATH` pointing at its folder (as a `Z:\...` Windows path or Linux path), `linux/run.sh` enables FSR upscaling automatically.
