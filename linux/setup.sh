#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
SCRIPT_PATH="$SCRIPT_DIR/$(basename "${BASH_SOURCE[0]}")"
# shellcheck source=/dev/null
source "$SCRIPT_DIR/common.sh"

REPO_ROOT="$(larp_repo_root)"
larp_load_config "$REPO_ROOT"

CHECK_ONLY=0
SKIP_D3DCOMPILER=0
FORCE_D3DCOMPILER=0
ACCEPT_D3DCOMPILER_LICENSE="${D3DCOMPILER_ACCEPT_LICENSE:-0}"
D3DCOMPILER_PATH_ARG="${D3DCOMPILER_47:-}"
DLSS_SOURCE_ARG=""

D3DCOMPILER_VERSION="${D3DCOMPILER_VERSION:-10.0.26100.7705}"
D3DCOMPILER_SHA256="${D3DCOMPILER_SHA256:-ff455660bee071a744715a9665666fa29c07681579d3d815959a9eec5a556424}"
D3DCOMPILER_URL="${D3DCOMPILER_URL:-https://api.nuget.org/v3-flatcontainer/microsoft.windows.sdk.cpp/$D3DCOMPILER_VERSION/microsoft.windows.sdk.cpp.$D3DCOMPILER_VERSION.nupkg}"

usage() {
  cat <<'EOF'
Usage: linux/setup.sh [options]

Prepare runtime directories, Proton prefix, native d3dcompiler_47.dll (for host ray tracing),
and optional NVIDIA DLSS symlinks outside the larp repository.

Options:
  --check                        Check current Linux setup status without modifying anything
  --dlss-dir <dir>               Copy/symlink user-provided nvngx_dlss.dll from <dir>
  --d3dcompiler <path>           Install a user-provided 64-bit native d3dcompiler_47.dll
  --accept-d3dcompiler-license   Accept the Microsoft Windows SDK license (https://aka.ms/WinSDKLicenseURL)
                                 and extract x64 d3dcompiler_47.dll from the pinned NuGet package
  --skip-d3dcompiler             Skip installation of native d3dcompiler_47.dll
  --force-d3dcompiler            Reinstall native d3dcompiler_47.dll even if already present
  -h, --help                     Show this help message
EOF
}

ORIG_ARGS=("$@")
while [[ $# -gt 0 ]]; do
  case "$1" in
    --check)
      CHECK_ONLY=1
      shift
      ;;
    --dlss-dir)
      if [[ $# -lt 2 ]]; then
        printf 'error: --dlss-dir requires a directory argument.\n' >&2
        exit 1
      fi
      DLSS_SOURCE_ARG="$2"
      shift 2
      ;;
    --d3dcompiler)
      if [[ $# -lt 2 ]]; then
        printf 'error: --d3dcompiler requires a file path argument.\n' >&2
        exit 1
      fi
      D3DCOMPILER_PATH_ARG="$2"
      shift 2
      ;;
    --accept-d3dcompiler-license)
      ACCEPT_D3DCOMPILER_LICENSE=1
      shift
      ;;
    --skip-d3dcompiler)
      SKIP_D3DCOMPILER=1
      shift
      ;;
    --force-d3dcompiler)
      FORCE_D3DCOMPILER=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      printf 'error: unknown option: %s\n' "$1" >&2
      usage >&2
      exit 1
      ;;
  esac
done

CLEANUP=()
cleanup() {
  if [[ "${#CLEANUP[@]}" -gt 0 ]]; then
    rm -rf -- "${CLEANUP[@]}"
  fi
}
trap cleanup EXIT

extract_tool() {
  if command -v unzip >/dev/null 2>&1; then
    printf 'unzip\n'
  elif command -v bsdtar >/dev/null 2>&1; then
    printf 'bsdtar\n'
  elif command -v python3 >/dev/null 2>&1; then
    printf 'python3\n'
  else
    return 1
  fi
}

download_pinned() {
  local url="$1" out="$2" want="$3" part actual
  part="${out}.part.$$"
  CLEANUP+=("$part")
  rm -f "$part"
  mkdir -p "$(dirname "$out")"

  if [[ ! -f "$out" ]] || [[ "$(larp_sha256_of "$out" 2>/dev/null || true)" != "$want" ]]; then
    printf 'Downloading %s...\n' "$url" >&2
    if command -v curl >/dev/null 2>&1; then
      curl -fL --retry 3 --connect-timeout 20 -o "$part" "$url" || { rm -f "$part"; return 1; }
    elif command -v wget >/dev/null 2>&1; then
      wget -O "$part" "$url" || { rm -f "$part"; return 1; }
    else
      printf 'error: curl or wget is required to download %s\n' "$url" >&2
      return 1
    fi
    mv -f "$part" "$out"
  fi

  actual="$(larp_sha256_of "$out" 2>/dev/null || true)"
  if [[ "$actual" != "$want" ]]; then
    rm -f "$out"
    printf 'error: SHA-256 mismatch for %s (expected %s, got %s)\n' "$url" "$want" "${actual:-none}" >&2
    return 1
  fi
}

fetch_nuget_d3dcompiler() {
  local cache_dir="$LARP_LINUX_CACHE/d3dcompiler"
  local archive="$cache_dir/microsoft.windows.sdk.cpp.$D3DCOMPILER_VERSION.nupkg"
  local cached_dll="$cache_dir/d3dcompiler_47.dll"
  local stamp="$cache_dir/d3dcompiler_47.dll.sha256"
  local member="c/Redist/D3D/x64/d3dcompiler_47.dll"
  local tmp="${cached_dll}.part.$$"
  local ok=0

  if larp_is_pe64 "$cached_dll" && ! larp_is_wine_builtin "$cached_dll" \
      && [[ "$(cat "$stamp" 2>/dev/null || true)" == "$D3DCOMPILER_SHA256" ]]; then
    printf '%s\n' "$cached_dll"
    return 0
  fi

  if [[ "$ACCEPT_D3DCOMPILER_LICENSE" != "1" ]]; then
    return 1
  fi

  download_pinned "$D3DCOMPILER_URL" "$archive" "$D3DCOMPILER_SHA256" || return 1

  mkdir -p "$cache_dir"
  CLEANUP+=("$tmp")
  rm -f "$tmp"

  if command -v unzip >/dev/null 2>&1; then
    unzip -p "$archive" "$member" > "$tmp" 2>/dev/null && ok=1
  elif command -v bsdtar >/dev/null 2>&1; then
    bsdtar -xOf "$archive" "$member" > "$tmp" 2>/dev/null && ok=1
  elif command -v python3 >/dev/null 2>&1; then
    python3 -c 'import sys, zipfile; sys.stdout.buffer.write(zipfile.ZipFile(sys.argv[1]).read(sys.argv[2]))' \
      "$archive" "$member" > "$tmp" 2>/dev/null && ok=1
  else
    printf 'error: unzip, bsdtar, or python3 is required to extract %s\n' "$member" >&2
    return 1
  fi

  if [[ "$ok" -ne 1 ]] || ! larp_is_pe64 "$tmp" || larp_is_wine_builtin "$tmp"; then
    rm -f "$tmp"
    printf 'error: failed to extract 64-bit PE %s from %s\n' "$member" "$archive" >&2
    return 1
  fi

  mv -f "$tmp" "$cached_dll"
  printf '%s\n' "$D3DCOMPILER_SHA256" > "$stamp"
  printf '%s\n' "$cached_dll"
}

GPU_VENDOR="$(larp_detect_gpu)"
PROTON_DIR="$(larp_find_proton || true)"

if [[ "$CHECK_ONLY" -eq 1 ]]; then
  printf 'larp Linux setup check\n'
  printf '  repo:          %s\n' "$REPO_ROOT"
  printf '  data dir:      %s\n' "$LARP_LINUX_DATA"
  printf '  cache dir:     %s\n' "$LARP_LINUX_CACHE"
  printf '  wineprefix:    %s\n' "$WINEPREFIX"
  printf '  gpu:           %s\n' "$GPU_VENDOR"
  printf '  proton:        %s\n' "${PROTON_DIR:-MISSING}"
  printf '  umu-run:       %s\n' "$(command -v umu-run || echo MISSING)"
  printf '  unshare:       %s\n' "$(command -v unshare || echo MISSING)"
  printf '  unzip/python3: %s\n' "$(extract_tool || echo MISSING)"
  if [[ -f "$WINEPREFIX/pfx/system.reg" ]]; then
    printf '  prefix init:   yes\n'
  else
    printf '  prefix init:   no\n'
  fi
  if larp_has_native_d3dcompiler; then
    printf '  d3dcompiler:   native x64 Microsoft d3dcompiler_47.dll installed\n'
  else
    printf '  d3dcompiler:   missing or Wine builtin (host ray tracing disabled)\n'
  fi
  if [[ "$GPU_VENDOR" == "nvidia" ]]; then
    for dll in nvngx_dlss.dll nvngx_dlssg.dll nvngx_dlssd.dll; do
      if [[ -e "$LARP_LINUX_DLSS_DIR/$dll" ]]; then
        printf '  %s: present (%s)\n' "$dll" "$LARP_LINUX_DLSS_DIR/$dll"
      else
        printf '  %s: missing in %s\n' "$dll" "$LARP_LINUX_DLSS_DIR"
      fi
    done
  fi
  exit 0
fi

missing_tools=()
if ! command -v umu-run >/dev/null 2>&1; then
  missing_tools+=(umu-run)
fi
if [[ "$SKIP_D3DCOMPILER" -eq 0 && "$ACCEPT_D3DCOMPILER_LICENSE" == "1" ]]; then
  if ! extract_tool >/dev/null 2>&1; then
    missing_tools+=(unzip)
  fi
  if ! command -v curl >/dev/null 2>&1 && ! command -v wget >/dev/null 2>&1; then
    missing_tools+=(curl)
  fi
fi

if [[ "${#missing_tools[@]}" -gt 0 ]]; then
  larp_reexec_in_nix "$REPO_ROOT" "$SCRIPT_PATH" "${ORIG_ARGS[@]}" || true
  printf 'error: missing required runtime tool(s): %s\n' "${missing_tools[*]}" >&2
  printf 'Install them with your package manager or run: nix develop "path:%s"\n' "$REPO_ROOT" >&2
  exit 1
fi

if [[ -z "$PROTON_DIR" ]]; then
  printf 'error: no Steam Proton installation found.\n' >&2
  printf 'Install Proton Experimental via Steam, or set PROTONPATH=/path/to/proton.\n' >&2
  exit 1
fi

mkdir -p \
  "$LARP_LINUX_DATA/data" \
  "$LARP_LINUX_DATA/logs" \
  "$LARP_LINUX_DLSS_DIR" \
  "$WINEPREFIX" \
  "$LARP_LINUX_CACHE/d3dcompiler" \
  "$LARP_LINUX_CACHE/gl-shader-cache" \
  "$LARP_LINUX_CACHE/dstorage" \
  "$LARP_LINUX_CACHE/images" \
  "$LARP_LINUX_CACHE/pipelines" \
  "$LARP_LINUX_CACHE/shaders"

PV_RW="$(larp_collect_pv_paths "$REPO_ROOT" "$LARP_LINUX_DATA" "$LARP_LINUX_CACHE" "$WINEPREFIX")"
if [[ -n "$PV_RW" ]]; then
  export PRESSURE_VESSEL_FILESYSTEMS_RW="$PV_RW"
fi

export GAMEID="${GAMEID:-umu-default}"
export PROTONPATH="$PROTON_DIR"

if [[ ! -f "$WINEPREFIX/pfx/system.reg" ]]; then
  printf 'Initializing Proton prefix at %s...\n' "$WINEPREFIX"
  umu-run cmd /c exit 0
fi

if [[ "$SKIP_D3DCOMPILER" -eq 0 ]]; then
  SYS32="$(larp_wine_system32_dir)"
  PREFIX_D3DCOMPILER="$SYS32/d3dcompiler_47.dll"
  SAVED_D3DCOMPILER="$SYS32/d3dcompiler_47.dll.larp-saved"
  MANAGED_D3DCOMPILER="$WINEPREFIX/.larp-managed-d3dcompiler"
  NATIVE_SRC=""

  if [[ -n "$D3DCOMPILER_PATH_ARG" ]]; then
    if ! larp_is_pe64 "$D3DCOMPILER_PATH_ARG" || larp_is_wine_builtin "$D3DCOMPILER_PATH_ARG"; then
      printf 'error: %s is not a native 64-bit Windows d3dcompiler_47.dll.\n' "$D3DCOMPILER_PATH_ARG" >&2
      exit 1
    fi
    NATIVE_SRC="$(larp_abspath "$D3DCOMPILER_PATH_ARG")"
  elif [[ "$FORCE_D3DCOMPILER" -eq 0 ]] && larp_has_native_d3dcompiler; then
    printf 'Native d3dcompiler_47.dll already present in %s.\n' "$SYS32"
  else
    NATIVE_SRC="$(fetch_nuget_d3dcompiler || true)"
    if [[ -z "$NATIVE_SRC" ]]; then
      cat <<EOF
note: native Microsoft d3dcompiler_47.dll is not installed in $SYS32.
Wine's builtin d3dcompiler_47 disables host ray tracing in larp.exe.
To extract the x64 DLL from Microsoft.Windows.SDK.CPP ($D3DCOMPILER_VERSION), read:
  https://aka.ms/WinSDKLicenseURL
Then re-run with:
  D3DCOMPILER_ACCEPT_LICENSE=1 linux/setup.sh
Or provide your own x64 copy:
  linux/setup.sh --d3dcompiler /path/to/d3dcompiler_47.dll
EOF
    fi
  fi

  if [[ -n "$NATIVE_SRC" ]]; then
    if [[ ! -f "$NATIVE_SRC" ]] || ! larp_is_pe64 "$NATIVE_SRC" || larp_is_wine_builtin "$NATIVE_SRC"; then
      printf 'error: %s is not a valid native x64 d3dcompiler_47.dll.\n' "$NATIVE_SRC" >&2
      exit 1
    fi
    if [[ ! -f "$MANAGED_D3DCOMPILER" && ! -e "$SAVED_D3DCOMPILER" && -f "$PREFIX_D3DCOMPILER" && ! -L "$PREFIX_D3DCOMPILER" ]]; then
      if ! cmp -s "$NATIVE_SRC" "$PREFIX_D3DCOMPILER"; then
        mv -f "$PREFIX_D3DCOMPILER" "$SAVED_D3DCOMPILER"
      fi
    fi
    larp_install_if_changed "$NATIVE_SRC" "$PREFIX_D3DCOMPILER" 1
    : > "$MANAGED_D3DCOMPILER"
    printf 'Installed native x64 d3dcompiler_47.dll into %s.\n' "$PREFIX_D3DCOMPILER"
  fi
fi

if [[ "$GPU_VENDOR" == "nvidia" ]]; then
  nv_wine_dir="$(larp_find_nvidia_wine_dir || true)"
  if [[ -n "$nv_wine_dir" ]]; then
    for dll in nvngx_dlssg.dll nvngx_dlssd.dll; do
      if [[ ! -e "$LARP_LINUX_DLSS_DIR/$dll" && -e "$nv_wine_dir/$dll" ]]; then
        ln -s "$nv_wine_dir/$dll" "$LARP_LINUX_DLSS_DIR/$dll"
        printf 'Linked %s -> %s\n' "$LARP_LINUX_DLSS_DIR/$dll" "$nv_wine_dir/$dll"
      fi
    done
  fi

  dlss_src="${DLSS_SOURCE_ARG:-${LARP_DLSS_SOURCE_DIR:-}}"
  if [[ -n "$dlss_src" ]]; then
    if [[ -f "$dlss_src/nvngx_dlss.dll" ]]; then
      ln -sf "$(larp_abspath "$dlss_src/nvngx_dlss.dll")" "$LARP_LINUX_DLSS_DIR/nvngx_dlss.dll"
      printf 'Linked user-supplied nvngx_dlss.dll from %s\n' "$dlss_src"
    else
      printf 'warning: --dlss-dir / LARP_DLSS_SOURCE_DIR (%s) does not contain nvngx_dlss.dll\n' "$dlss_src" >&2
    fi
  fi

  if [[ ! -e "$LARP_LINUX_DLSS_DIR/nvngx_dlss.dll" ]]; then
    cat <<EOF
note: nvngx_dlss.dll was not found in $LARP_LINUX_DLSS_DIR.
NVIDIA DLSS upscaling requires you to supply your own nvngx_dlss.dll (not included with drivers or larp).
Copy or symlink nvngx_dlss.dll into $LARP_LINUX_DLSS_DIR, or re-run with --dlss-dir /path/to/dir.
EOF
  fi
fi

printf 'Setup complete.\n'
