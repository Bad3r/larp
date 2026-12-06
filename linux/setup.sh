#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
SCRIPT_PATH="$SCRIPT_DIR/$(basename "${BASH_SOURCE[0]}")"
# shellcheck source=/dev/null
source "$SCRIPT_DIR/common.sh"

REPO_ROOT="$(larp_repo_root)"
larp_load_config "$REPO_ROOT"

CONFIG_FILE="${LARP_LINUX_CONFIG:-${XDG_CONFIG_HOME:-$HOME/.config}/larp/linux.env}"
CHECK_ONLY=0
NON_INTERACTIVE=0
SKIP_D3DCOMPILER=0
FORCE_D3DCOMPILER=0
ACCEPT_D3DCOMPILER_LICENSE="${D3DCOMPILER_ACCEPT_LICENSE:-0}"
D3DCOMPILER_PATH_ARG="${D3DCOMPILER_47:-}"
SKIP_VCREDIST=0
FORCE_VCREDIST=0
ACCEPT_VCREDIST_LICENSE="${VCREDIST_ACCEPT_LICENSE:-0}"
VCREDIST_DIR_ARG="${VCREDIST_DIR:-}"
SKIP_DXIL=0
FORCE_DXIL=0
ACCEPT_DXIL_LICENSE="${DXIL_ACCEPT_LICENSE:-${DEBUG_DLLS_ACCEPT_LICENSE:-0}}"
DXIL_PATH_ARG="${DXIL_DLL:-}"
SKIP_DBGHELP=0
FORCE_DBGHELP=0
ACCEPT_DBGHELP_LICENSE="${DBGHELP_ACCEPT_LICENSE:-${DEBUG_DLLS_ACCEPT_LICENSE:-0}}"
DBGHELP_PATH_ARG="${DBGHELP_DLL:-}"
SKIP_PIX=0
FORCE_PIX=0
ACCEPT_PIX_LICENSE="${PIX_ACCEPT_LICENSE:-${DEBUG_DLLS_ACCEPT_LICENSE:-0}}"
PIX_DIR_ARG="${PIX_DIR:-}"
SKIP_DLSS=0
FORCE_DLSS=0
ACCEPT_DLSS_LICENSE="${DLSS_ACCEPT_LICENSE:-0}"
DLSS_SOURCE_ARG=""
SKIP_FSR=0
FORCE_FSR=0
ACCEPT_FSR_LICENSE="${FSR_ACCEPT_LICENSE:-0}"
SKIP_STREAMLINE=0
FORCE_STREAMLINE=0
ACCEPT_STREAMLINE_LICENSE="${STREAMLINE_ACCEPT_LICENSE:-0}"

D3DCOMPILER_VERSION="${D3DCOMPILER_VERSION:-10.0.26100.7705}"
D3DCOMPILER_SHA256="${D3DCOMPILER_SHA256:-ff455660bee071a744715a9665666fa29c07681579d3d815959a9eec5a556424}"
D3DCOMPILER_URL="${D3DCOMPILER_URL:-https://api.nuget.org/v3-flatcontainer/microsoft.windows.sdk.cpp/$D3DCOMPILER_VERSION/microsoft.windows.sdk.cpp.$D3DCOMPILER_VERSION.nupkg}"

VCREDIST_VERSION="${VCREDIST_VERSION:-14.44.35211.0}"
VCREDIST_SHA256="${VCREDIST_SHA256:-cc0ff0eb1dc3f5188ae6300faef32bf5beeba4bdd6e8e445a9184072096b713b}"
VCREDIST_URL="${VCREDIST_URL:-https://download.visualstudio.microsoft.com/download/pr/e9604e21-4b79-4096-a4b3-1b63d4b55b4d/CC0FF0EB1DC3F5188AE6300FAEF32BF5BEEBA4BDD6E8E445A9184072096B713B/VC_redist.x64.exe}"

DBGENG_VERSION="${DBGENG_VERSION:-20260319.1511.0}"
DBGENG_SHA256="${DBGENG_SHA256:-875678516f9ceed4a1c8b9b106d165106fcaa38723ad7c584c47b95b231600de}"
DBGENG_URL="${DBGENG_URL:-https://api.nuget.org/v3-flatcontainer/microsoft.debugging.platform.dbgeng/$DBGENG_VERSION/microsoft.debugging.platform.dbgeng.$DBGENG_VERSION.nupkg}"

PIX_VERSION="${PIX_VERSION:-2612.02}"
PIX_SHA256="${PIX_SHA256:-a6f2141d74bd22f0ba10fee24ec444697336707aaa900662e8affc3d68f47baf}"
PIX_URL="${PIX_URL:-https://download.microsoft.com/download/d0c31be7-1fad-4c0c-965f-31b10becda44/PIX-2612.02-Installer-x64.exe}"

DLSS_VERSION="${DLSS_VERSION:-v310.9.16}"
DLSS_SHA256="${DLSS_SHA256:-d00b5b0ab29c3ca101b70c3a5ecb3a01b7ef33766a3383a28a18623083e6123e}"
DLSS_BASE_URL="${DLSS_BASE_URL:-https://github.com/NVIDIA/DLSS/raw/$DLSS_VERSION/lib/Windows_x86_64/rel}"
DLSS_URL="${DLSS_URL:-$DLSS_BASE_URL/nvngx_dlss.dll}"
# Frame generation and ray reconstruction from the same release. The driver's
# own copies stay the fallback; its nvngx_dlssg.dll 310.2.1 (driver 620.73)
# failed every evaluation of larp's frame generation.
DLSSG_SHA256="${DLSSG_SHA256:-8d59d49b36410dd6b62fef2503a5871d347415bd85d943fa0848563a95dd50c7}"
DLSSD_SHA256="${DLSSD_SHA256:-b49435ae346f227feafe7bbe937d88277ea0ee7323975ec06488f377fdb46cee}"

# The FSR runtime of AMD's FidelityFX SDK: the loader, the upscaler and the
# frame generator. The loader picks FSR 4 on the cards that have it, else 3.1.
FSR_VERSION="${FSR_VERSION:-v2.4.0}"
FSR_BASE_URL="${FSR_BASE_URL:-https://raw.githubusercontent.com/GPUOpen-LibrariesAndSDKs/FidelityFX-SDK/$FSR_VERSION/Kits/FidelityFX/signedbin}"
FSR_LICENSE_URL="https://github.com/GPUOpen-LibrariesAndSDKs/FidelityFX-SDK/blob/$FSR_VERSION/docs/license.md"
FSR_LOADER_SHA256="${FSR_LOADER_SHA256:-e2191d3c0828be45eb8affd4e3ec0378f2293adc345b772a7170edcf3b021ecb}"
FSR_UPSCALER_SHA256="${FSR_UPSCALER_SHA256:-aad4fccccb29084a655f9a4f9f613bd22c8c03fb4a0f8840148cc6543b4ccace}"
FSR_FRAMEGEN_SHA256="${FSR_FRAMEGEN_SHA256:-e6843252f58b0341a0d80f6a20bc0d840643ee95bc48c22cac08745344577bb6}"
FSR_DLLS=(amd_fidelityfx_loader_dx12.dll amd_fidelityfx_upscaler_dx12.dll amd_fidelityfx_framegeneration_dx12.dll)
FSR_STAMP="FidelityFX SDK $FSR_VERSION $FSR_LOADER_SHA256 $FSR_UPSCALER_SHA256 $FSR_FRAMEGEN_SHA256"

# NVIDIA Streamline, which LARP_FG_BACKEND=streamline runs DLSS frame generation
# and Reflex through: the interposer, its plugins and the DLSS-G model.
STREAMLINE_VERSION="${STREAMLINE_VERSION:-v2.14.16}"
STREAMLINE_ASSET="${STREAMLINE_ASSET:-streamline-sdk-$STREAMLINE_VERSION.zip}"
STREAMLINE_URL="${STREAMLINE_URL:-https://github.com/NVIDIA-RTX/Streamline/releases/download/$STREAMLINE_VERSION/$STREAMLINE_ASSET}"
STREAMLINE_LICENSE_URL="https://github.com/NVIDIA-RTX/Streamline/blob/$STREAMLINE_VERSION/license.txt"
STREAMLINE_SHA256="${STREAMLINE_SHA256:-32041e51db0cab709a271b72a352281b690c2abbd669a827809401a5dd23956b}"
STREAMLINE_DLLS=(sl.interposer.dll sl.common.dll sl.dlss.dll sl.dlss_d.dll sl.dlss_g.dll
  sl.deepdvc.dll sl.directsr.dll sl.nis.dll sl.nvperf.dll sl.pcl.dll sl.reflex.dll
  nvngx_dlssg.dll NvLowLatencyVk.dll)
# What larp.exe loads (crates/larp-gpu/src/slfg.rs); the rest of STREAMLINE_DLLS is the SDK's.
# shellcheck disable=SC2034 # fetched_set_state reads it by name.
STREAMLINE_REQUIRED=(sl.interposer.dll sl.common.dll sl.dlss_g.dll sl.reflex.dll sl.pcl.dll nvngx_dlssg.dll)
STREAMLINE_STAMP="Streamline $STREAMLINE_VERSION $STREAMLINE_SHA256"

# What setup.sh writes beside the FSR and Streamline DLLs it installs. A folder
# with any of those DLLs but without this file holds the user's own.
FETCH_STAMP=".fetched-by-setup.sh"

usage() {
  cat <<'EOF'
Usage: linux/setup.sh [options]

Interactive guided setup (when run in a terminal) or scripted setup for
runtime directories, Proton prefix, native d3dcompiler_47.dll (host ray tracing),
native Visual C++ 2015-2022 Redistributable DLLs, optional debugging DLLs
(dxil.dll, dbghelp.dll, WinPixGpuCapturer.dll, WinPixTimingCapturer.dll),
optional NVIDIA DLSS (nvngx_dlss.dll, nvngx_dlssg.dll, nvngx_dlssd.dll), optional AMD FSR
(FidelityFX SDK DLLs) and optional NVIDIA Streamline outside the larp repository.

Options:
  --check                        Check current Linux setup status without modifying anything
  --non-interactive              Do not prompt interactively; use flags/env defaults only
  --dlss-dir <dir>               Symlink/install user-provided nvngx_dlss.dll from <dir>
  --accept-dlss-license          Accept NVIDIA RTX SDKs license and fetch x64 nvngx_dlss/dlssg/dlssd.dll
  --skip-dlss                    Skip NVIDIA DLSS setup
  --force-dlss                   Reinstall the DLSS DLLs even if already present
  --accept-fsr-license           Accept the AMD FidelityFX SDK license and fetch the x64 FSR DLLs
  --skip-fsr                     Skip AMD FSR setup
  --force-fsr                    Reinstall the FSR DLLs even if already present
  --accept-streamline-license    Accept the NVIDIA Streamline SDK license and fetch its x64 DLLs
  --skip-streamline              Skip NVIDIA Streamline setup
  --force-streamline             Reinstall the Streamline DLLs even if already present
  --d3dcompiler <path>           Install a user-provided 64-bit native d3dcompiler_47.dll
  --accept-d3dcompiler-license   Accept the Microsoft Windows SDK license and extract x64 d3dcompiler_47.dll
  --skip-d3dcompiler             Skip installation of native d3dcompiler_47.dll
  --force-d3dcompiler            Reinstall native d3dcompiler_47.dll even if already present
  --vcredist-dir <dir>           Install user-provided x64 VC++ 2015-2022 DLLs from <dir>
  --accept-vcredist-license      Accept Visual C++ license terms and extract x64 VC++ 2015-2022 DLLs
  --skip-vcredist                Skip native Visual C++ 2015-2022 DLL setup
  --force-vcredist               Reinstall native VC++ 2015-2022 DLLs even if already present
  --dxil <path>                  Install a user-provided 64-bit native dxil.dll
  --accept-dxil-license          Accept Windows SDK license and extract x64 dxil.dll
  --skip-dxil                    Skip dxil.dll setup
  --force-dxil                   Reinstall dxil.dll even if already present
  --dbghelp <path>               Install a user-provided 64-bit native dbghelp.dll
  --accept-dbghelp-license       Accept Windows SDK / DbgEng license and extract x64 dbghelp.dll
  --skip-dbghelp                 Skip native dbghelp.dll setup
  --force-dbghelp                Reinstall dbghelp.dll even if already present
  --pix-dir <dir>                Install user-provided WinPixGpuCapturer/TimingCapturer DLLs from <dir>
  --accept-pix-license           Accept Microsoft PIX license and extract x64 PIX capture DLLs
  --skip-pix                     Skip Microsoft PIX capture DLL setup
  --force-pix                    Reinstall PIX capture DLLs even if already present
  --accept-debug-licenses        Accept licenses for all optional debugging DLLs (dxil, dbghelp, pix)
  --skip-debug                   Skip all optional debugging DLLs (dxil, dbghelp, pix)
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
    --non-interactive)
      NON_INTERACTIVE=1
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
    --accept-dlss-license)
      ACCEPT_DLSS_LICENSE=1
      shift
      ;;
    --skip-dlss)
      SKIP_DLSS=1
      shift
      ;;
    --force-dlss)
      FORCE_DLSS=1
      shift
      ;;
    --accept-fsr-license)
      ACCEPT_FSR_LICENSE=1
      shift
      ;;
    --skip-fsr)
      SKIP_FSR=1
      shift
      ;;
    --force-fsr)
      FORCE_FSR=1
      shift
      ;;
    --accept-streamline-license)
      ACCEPT_STREAMLINE_LICENSE=1
      shift
      ;;
    --skip-streamline)
      SKIP_STREAMLINE=1
      shift
      ;;
    --force-streamline)
      FORCE_STREAMLINE=1
      shift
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
    --vcredist-dir)
      if [[ $# -lt 2 ]]; then
        printf 'error: --vcredist-dir requires a directory argument.\n' >&2
        exit 1
      fi
      VCREDIST_DIR_ARG="$2"
      shift 2
      ;;
    --accept-vcredist-license)
      ACCEPT_VCREDIST_LICENSE=1
      shift
      ;;
    --skip-vcredist)
      SKIP_VCREDIST=1
      shift
      ;;
    --force-vcredist)
      FORCE_VCREDIST=1
      shift
      ;;
    --dxil)
      if [[ $# -lt 2 ]]; then
        printf 'error: --dxil requires a file path argument.\n' >&2
        exit 1
      fi
      DXIL_PATH_ARG="$2"
      shift 2
      ;;
    --accept-dxil-license)
      ACCEPT_DXIL_LICENSE=1
      shift
      ;;
    --skip-dxil)
      SKIP_DXIL=1
      shift
      ;;
    --force-dxil)
      FORCE_DXIL=1
      shift
      ;;
    --dbghelp)
      if [[ $# -lt 2 ]]; then
        printf 'error: --dbghelp requires a file path argument.\n' >&2
        exit 1
      fi
      DBGHELP_PATH_ARG="$2"
      shift 2
      ;;
    --accept-dbghelp-license)
      ACCEPT_DBGHELP_LICENSE=1
      shift
      ;;
    --skip-dbghelp)
      SKIP_DBGHELP=1
      shift
      ;;
    --force-dbghelp)
      FORCE_DBGHELP=1
      shift
      ;;
    --pix-dir)
      if [[ $# -lt 2 ]]; then
        printf 'error: --pix-dir requires a directory argument.\n' >&2
        exit 1
      fi
      PIX_DIR_ARG="$2"
      shift 2
      ;;
    --accept-pix-license)
      ACCEPT_PIX_LICENSE=1
      shift
      ;;
    --skip-pix)
      SKIP_PIX=1
      shift
      ;;
    --force-pix)
      FORCE_PIX=1
      shift
      ;;
    --accept-debug-licenses)
      ACCEPT_DXIL_LICENSE=1
      ACCEPT_DBGHELP_LICENSE=1
      ACCEPT_PIX_LICENSE=1
      shift
      ;;
    --skip-debug)
      SKIP_DXIL=1
      SKIP_DBGHELP=1
      SKIP_PIX=1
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

IS_INTERACTIVE=0
if [[ "$NON_INTERACTIVE" -eq 0 && "$CHECK_ONLY" -eq 0 && -t 0 && -t 1 ]]; then
  IS_INTERACTIVE=1
fi

CLEANUP=()
cleanup() {
  if [[ "${#CLEANUP[@]}" -gt 0 ]]; then
    rm -rf -- "${CLEANUP[@]}"
  fi
}
trap cleanup EXIT

# A function run inside $(...) works on a copy of CLEANUP, and the subshell
# has no EXIT trap: the paths it registers would never be removed. Give such
# a subshell its own list and trap.
own_cleanup_in_subshell() {
  if (( BASH_SUBSHELL > 0 )); then
    CLEANUP=()
    trap cleanup EXIT
  fi
}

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

ask_yn() {
  local prompt="$1" default="${2:-n}" suffix="[y/N]" reply=""
  [[ "$default" == "y" ]] && suffix="[Y/n]"
  while true; do
    printf '%s %s ' "$prompt" "$suffix" >&2
    if ! IFS= read -r reply; then
      printf '\n' >&2
      reply="$default"
      break
    fi
    reply="${reply,,}"
    reply="${reply#"${reply%%[![:space:]]*}"}"
    reply="${reply%"${reply##*[![:space:]]}"}"
    if [[ -z "$reply" ]]; then
      reply="$default"
      break
    fi
    case "$reply" in
      y|yes) reply="y"; break ;;
      n|no) reply="n"; break ;;
      *) printf 'Please answer y or n.\n' >&2 ;;
    esac
  done
  [[ "$reply" == "y" ]]
}

ask_value() {
  local prompt="$1" default="${2:-}" reply=""
  if [[ -n "$default" ]]; then
    printf '%s [%s]: ' "$prompt" "$default" >&2
  else
    printf '%s: ' "$prompt" >&2
  fi
  if ! IFS= read -r reply; then
    printf '\n' >&2
    reply="$default"
  fi
  reply="${reply#"${reply%%[![:space:]]*}"}"
  reply="${reply%"${reply##*[![:space:]]}"}"
  if [[ -z "$reply" ]]; then
    reply="$default"
  fi
  if [[ "$reply" == '~' ]]; then
    reply="$HOME"
  elif [[ "${#reply}" -ge 2 && "${reply:0:1}" == '~' && "${reply:1:1}" == '/' ]]; then
    reply="$HOME/${reply:2}"
  fi
  printf '%s\n' "$reply"
}

upsert_env_var() {
  local file="$1" key="$2" val="$3" escaped tmp line replaced=0
  mkdir -p "$(dirname "$file")"
  # Single quotes: the file is sourced, so \$, backticks and \$(...) in a
  # value must stay literal. An embedded ' becomes '\''.
  escaped="${val//\'/\'\\\'\'}"
  tmp="$(mktemp "${file}.tmp.XXXXXX")"
  CLEANUP+=("$tmp")
  if [[ -f "$file" ]]; then
    while IFS= read -r line || [[ -n "$line" ]]; do
      if [[ "$line" =~ ^[[:space:]]*(export[[:space:]]+)?${key}= ]]; then
        if [[ "$replaced" -eq 0 ]]; then
          printf "%s='%s'\n" "$key" "$escaped" >> "$tmp"
          replaced=1
        fi
      else
        printf '%s\n' "$line" >> "$tmp"
      fi
    done < "$file"
  fi
  if [[ "$replaced" -eq 0 ]]; then
    printf "%s='%s'\n" "$key" "$escaped" >> "$tmp"
  fi
  mv -f "$tmp" "$file"
}

resolve_game_exe_input() {
  local cand="$1"
  if [[ -f "$cand" ]]; then
    larp_abspath "$cand"
    return 0
  elif [[ -d "$cand" ]]; then
    if [[ -f "$cand/game_scarlett_master.exe" ]]; then
      larp_abspath "$cand/game_scarlett_master.exe"
      return 0
    elif [[ -f "$cand/game/game_scarlett_master.exe" ]]; then
      larp_abspath "$cand/game/game_scarlett_master.exe"
      return 0
    fi
  fi
  return 1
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

extract_zip_member() {
  local archive="$1" member="$2" out="$3" ok=0
  if command -v unzip >/dev/null 2>&1; then
    unzip -p "$archive" "$member" > "$out" 2>/dev/null && ok=1
  elif command -v bsdtar >/dev/null 2>&1; then
    bsdtar -xOf "$archive" "$member" > "$out" 2>/dev/null && ok=1
  elif command -v python3 >/dev/null 2>&1; then
    python3 -c 'import sys, zipfile; sys.stdout.buffer.write(zipfile.ZipFile(sys.argv[1]).read(sys.argv[2]))' \
      "$archive" "$member" > "$out" 2>/dev/null && ok=1
  else
    printf 'error: unzip, bsdtar, or python3 is required to extract %s\n' "$member" >&2
    return 1
  fi
  [[ "$ok" -eq 1 ]]
}

fetch_nuget_winsdk_dll() {
  local member="$1" dll_name="$2" cache_dir="$3" license_flag="$4"
  local archive="$LARP_LINUX_CACHE/d3dcompiler/microsoft.windows.sdk.cpp.$D3DCOMPILER_VERSION.nupkg"
  local cached_dll="$cache_dir/$dll_name"
  local stamp="$cache_dir/$dll_name.sha256"
  local tmp="${cached_dll}.part.$$"
  own_cleanup_in_subshell

  if [[ "$license_flag" != "1" ]]; then
    return 1
  fi

  if larp_is_pe64 "$cached_dll" && ! larp_is_wine_builtin "$cached_dll" \
      && [[ "$(cat "$stamp" 2>/dev/null || true)" == "$D3DCOMPILER_SHA256" ]]; then
    printf '%s\n' "$cached_dll"
    return 0
  fi

  download_pinned "$D3DCOMPILER_URL" "$archive" "$D3DCOMPILER_SHA256" || return 1

  mkdir -p "$cache_dir"
  CLEANUP+=("$tmp")
  rm -f "$tmp"

  if ! extract_zip_member "$archive" "$member" "$tmp" || ! larp_is_pe64 "$tmp" || larp_is_wine_builtin "$tmp"; then
    rm -f "$tmp"
    printf 'error: failed to extract 64-bit PE %s from %s\n' "$member" "$archive" >&2
    return 1
  fi

  mv -f "$tmp" "$cached_dll"
  printf '%s\n' "$D3DCOMPILER_SHA256" > "$stamp"
  printf '%s\n' "$cached_dll"
}

fetch_nuget_d3dcompiler() {
  fetch_nuget_winsdk_dll \
    "c/Redist/D3D/x64/d3dcompiler_47.dll" \
    "d3dcompiler_47.dll" \
    "$LARP_LINUX_CACHE/d3dcompiler" \
    "$ACCEPT_D3DCOMPILER_LICENSE"
}

fetch_nuget_dxil() {
  local accepted="$ACCEPT_DXIL_LICENSE"
  [[ "$ACCEPT_D3DCOMPILER_LICENSE" == "1" ]] && accepted=1
  fetch_nuget_winsdk_dll \
    "c/Redist/D3D/x64/dxil.dll" \
    "dxil.dll" \
    "$LARP_LINUX_CACHE/debug" \
    "$accepted"
}

fetch_nuget_dbghelp() {
  local cache_dir="$LARP_LINUX_CACHE/debug"
  local archive="$cache_dir/microsoft.debugging.platform.dbgeng.$DBGENG_VERSION.nupkg"
  local cached_dll="$cache_dir/dbghelp.dll"
  local stamp="$cache_dir/dbghelp.dll.sha256"
  local member="content/amd64/dbghelp.dll"
  local tmp="${cached_dll}.part.$$"
  own_cleanup_in_subshell

  if [[ "$ACCEPT_DBGHELP_LICENSE" != "1" ]]; then
    return 1
  fi

  if larp_is_pe64 "$cached_dll" && ! larp_is_wine_builtin "$cached_dll" \
      && [[ "$(cat "$stamp" 2>/dev/null || true)" == "$DBGENG_SHA256" ]]; then
    printf '%s\n' "$cached_dll"
    return 0
  fi

  download_pinned "$DBGENG_URL" "$archive" "$DBGENG_SHA256" || return 1

  mkdir -p "$cache_dir"
  CLEANUP+=("$tmp")
  rm -f "$tmp"

  if ! extract_zip_member "$archive" "$member" "$tmp" || ! larp_is_pe64 "$tmp" || larp_is_wine_builtin "$tmp"; then
    rm -f "$tmp"
    printf 'error: failed to extract 64-bit PE %s from %s\n' "$member" "$archive" >&2
    return 1
  fi

  mv -f "$tmp" "$cached_dll"
  printf '%s\n' "$DBGENG_SHA256" > "$stamp"
  printf '%s\n' "$cached_dll"
}

vcredist_cache_ready() {
  local cache_x64="$1" stamp="$2" dll
  [[ "$(cat "$stamp" 2>/dev/null || true)" == "$VCREDIST_SHA256" ]] || return 1
  while IFS= read -r dll; do
    larp_is_pe64 "$cache_x64/$dll" && ! larp_is_wine_builtin "$cache_x64/$dll" || return 1
  done < <(larp_vcredist_dlls)
}

fetch_vcredist_dlls() {
  local base_cache="$LARP_LINUX_CACHE/vcredist"
  local cache_x64="$base_cache/x64"
  local archive="$base_cache/vc_redist.x64.exe"
  local stamp="$cache_x64/.vcredist.sha256"
  local workdir cab dll src tmp
  own_cleanup_in_subshell

  if [[ "$ACCEPT_VCREDIST_LICENSE" != "1" ]]; then
    return 1
  fi

  if vcredist_cache_ready "$cache_x64" "$stamp"; then
    printf '%s\n' "$cache_x64"
    return 0
  fi

  if ! command -v cabextract >/dev/null 2>&1; then
    printf 'error: cabextract is required to unpack %s without executing Windows binaries.\n' "$archive" >&2
    return 1
  fi

  download_pinned "$VCREDIST_URL" "$archive" "$VCREDIST_SHA256" || return 1

  workdir="$(mktemp -d "${TMPDIR:-/tmp}/larp-vcredist.XXXXXX")"
  CLEANUP+=("$workdir")
  mkdir -p "$workdir/cabs" "$workdir/unpacked" "$cache_x64"

  if ! cabextract -q -d "$workdir/cabs" "$archive"; then
    printf 'error: cabextract failed on %s\n' "$archive" >&2
    return 1
  fi

  for cab in "$workdir/cabs"/a*; do
    [[ -f "$cab" ]] || continue
    # WiX Burn bundles mix MSIs (OLE compound files) and CAB payloads (MSCF header).
    if [[ "$(od -An -tx1 -N4 -- "$cab" 2>/dev/null | tr -d ' \n')" == "4d534346" ]]; then
      cabextract -q -d "$workdir/unpacked" "$cab" || true
    fi
  done

  while IFS= read -r dll; do
    src="$workdir/unpacked/${dll}_amd64"
    if ! larp_is_pe64 "$src" || larp_is_wine_builtin "$src"; then
      printf 'error: failed to extract 64-bit native PE %s from %s\n' "$dll" "$archive" >&2
      return 1
    fi
    tmp="$(mktemp "$cache_x64/.${dll}.tmp.XXXXXX")"
    CLEANUP+=("$tmp")
    install -m 0644 "$src" "$tmp"
    mv -fT "$tmp" "$cache_x64/$dll"
  done < <(larp_vcredist_dlls)

  printf '%s\n' "$VCREDIST_SHA256" > "$stamp"
  printf '%s\n' "$cache_x64"
}

pix_cache_ready() {
  local cache_dir="$1" stamp="$2" dll
  [[ "$(cat "$stamp" 2>/dev/null || true)" == "$PIX_SHA256" ]] || return 1
  for dll in WinPixGpuCapturer.dll WinPixTimingCapturer.dll; do
    larp_is_pe64 "$cache_dir/$dll" && ! larp_is_wine_builtin "$cache_dir/$dll" || return 1
  done
}

fetch_pix_capturers() {
  local debug_cache="$LARP_LINUX_CACHE/debug"
  local cache_dir="$debug_cache/pix-$PIX_VERSION"
  local archive="$debug_cache/PIX-$PIX_VERSION-Installer-x64.exe"
  local stamp="$cache_dir/.pix.sha256"
  local workdir dll src tmp
  own_cleanup_in_subshell

  if [[ "$ACCEPT_PIX_LICENSE" != "1" ]]; then
    return 1
  fi

  if pix_cache_ready "$cache_dir" "$stamp"; then
    printf '%s\n' "$cache_dir"
    return 0
  fi

  if ! command -v cabextract >/dev/null 2>&1 || ! command -v msiextract >/dev/null 2>&1; then
    printf 'error: cabextract and msiextract (msitools) are required to unpack %s.\n' "$archive" >&2
    return 1
  fi

  download_pinned "$PIX_URL" "$archive" "$PIX_SHA256" || return 1

  workdir="$(mktemp -d "${TMPDIR:-/tmp}/larp-pix.XXXXXX")"
  CLEANUP+=("$workdir")
  mkdir -p "$workdir/cabs" "$workdir/msi" "$cache_dir"

  if ! cabextract -q -d "$workdir/cabs" -F "a3" "$archive" || [[ ! -f "$workdir/cabs/a3" ]]; then
    printf 'error: failed to extract MSI payload from %s\n' "$archive" >&2
    return 1
  fi

  if ! msiextract -C "$workdir/msi" "$workdir/cabs/a3" >/dev/null; then
    printf 'error: msiextract failed on PIX MSI from %s\n' "$archive" >&2
    return 1
  fi

  for dll in WinPixGpuCapturer.dll WinPixTimingCapturer.dll; do
    src="$workdir/msi/Microsoft PIX/$PIX_VERSION/$dll"
    if ! larp_is_pe64 "$src" || larp_is_wine_builtin "$src"; then
      printf 'error: failed to extract 64-bit native PE %s from %s\n' "$dll" "$archive" >&2
      return 1
    fi
    tmp="$(mktemp "$cache_dir/.${dll}.tmp.XXXXXX")"
    CLEANUP+=("$tmp")
    install -m 0644 "$src" "$tmp"
    mv -fT "$tmp" "$cache_dir/$dll"
  done

  printf '%s\n' "$PIX_SHA256" > "$stamp"
  printf '%s\n' "$cache_dir"
}

# fetch_github_dlss <dll> <url> <sha256>: the cached, verified DLL's path.
fetch_github_dlss() {
  local dll="$1" url="$2" sha="$3"
  local cache_dir="$LARP_LINUX_CACHE/dlss"
  local cached_dll="$cache_dir/$dll"
  local stamp="$cache_dir/$dll.sha256"
  local tmp="${cached_dll}.part.$$"
  own_cleanup_in_subshell

  if [[ "$ACCEPT_DLSS_LICENSE" != "1" ]]; then
    return 1
  fi

  if larp_is_pe64 "$cached_dll" && ! larp_is_wine_builtin "$cached_dll" \
      && [[ "$(cat "$stamp" 2>/dev/null || true)" == "$sha" ]]; then
    printf '%s\n' "$cached_dll"
    return 0
  fi

  mkdir -p "$cache_dir"
  CLEANUP+=("$tmp")
  rm -f "$tmp"
  download_pinned "$url" "$tmp" "$sha" || return 1

  if ! larp_is_pe64 "$tmp" || larp_is_wine_builtin "$tmp"; then
    rm -f "$tmp"
    printf 'error: downloaded %s from %s is not a valid 64-bit PE DLL\n' "$dll" "$url" >&2
    return 1
  fi

  mv -f "$tmp" "$cached_dll"
  printf '%s\n' "$sha" > "$stamp"
  printf '%s\n' "$cached_dll"
}

# fetched_set_state <dir> <stamp> <required-array> <all-array>: the state of a
# DLL set in <dir>. With setup.sh's stamp beside it: "current" when the stamp is
# <stamp> and every required DLL is a native 64-bit PE, else "stale" (an older
# pin or an install cut short). Without the stamp: "own" when any DLL of the set
# is there, else "missing".
fetched_set_state() {
  local dir="$1" stamp="$2" dll
  local -n required="$3" all="$4"
  if [[ -f "$dir/$FETCH_STAMP" ]]; then
    if [[ "$(cat "$dir/$FETCH_STAMP")" != "$stamp" ]]; then
      printf 'stale\n'
      return 0
    fi
    for dll in "${required[@]}"; do
      if ! larp_is_pe64 "$dir/$dll" || larp_is_wine_builtin "$dir/$dll"; then
        printf 'stale\n'
        return 0
      fi
    done
    printf 'current\n'
    return 0
  fi
  for dll in "${all[@]}"; do
    if [[ -e "$dir/$dll" || -L "$dir/$dll" ]]; then
      printf 'own\n'
      return 0
    fi
  done
  printf 'missing\n'
}

# fetch_fsr_dlls: the cache folder holding the verified FSR DLLs.
fetch_fsr_dlls() {
  local cache_dir="$LARP_LINUX_CACHE/fsr/$FSR_VERSION" dll sha
  own_cleanup_in_subshell

  if [[ "$ACCEPT_FSR_LICENSE" != "1" ]]; then
    return 1
  fi

  for dll in "${FSR_DLLS[@]}"; do
    case "$dll" in
      amd_fidelityfx_loader_dx12.dll) sha="$FSR_LOADER_SHA256" ;;
      amd_fidelityfx_upscaler_dx12.dll) sha="$FSR_UPSCALER_SHA256" ;;
      amd_fidelityfx_framegeneration_dx12.dll) sha="$FSR_FRAMEGEN_SHA256" ;;
    esac
    download_pinned "$FSR_BASE_URL/$dll" "$cache_dir/$dll" "$sha" || return 1
    if ! larp_is_pe64 "$cache_dir/$dll"; then
      printf 'error: downloaded %s from %s is not a valid 64-bit PE DLL\n' "$dll" "$FSR_BASE_URL" >&2
      return 1
    fi
  done
  printf '%s\n' "$cache_dir"
}

# fetch_streamline_dlls: the cache folder holding the Streamline DLLs, unpacked
# from the verified SDK archive.
fetch_streamline_dlls() {
  local cache_dir="$LARP_LINUX_CACHE/streamline/$STREAMLINE_VERSION"
  local archive="$LARP_LINUX_CACHE/streamline/$STREAMLINE_ASSET"
  local tmp="$cache_dir.partial.$$" dll
  own_cleanup_in_subshell

  if [[ "$ACCEPT_STREAMLINE_LICENSE" != "1" ]]; then
    return 1
  fi

  if [[ "$(fetched_set_state "$cache_dir" "$STREAMLINE_STAMP" STREAMLINE_DLLS STREAMLINE_DLLS)" == current ]]; then
    printf '%s\n' "$cache_dir"
    return 0
  fi

  download_pinned "$STREAMLINE_URL" "$archive" "$STREAMLINE_SHA256" || return 1
  CLEANUP+=("$tmp")
  rm -rf "$tmp"
  mkdir -p "$tmp" || return 1
  for dll in "${STREAMLINE_DLLS[@]}"; do
    if ! extract_zip_member "$archive" "bin/x64/$dll" "$tmp/$dll" || ! larp_is_pe64 "$tmp/$dll"; then
      printf 'error: bin/x64/%s in %s is not a valid 64-bit PE DLL\n' "$dll" "$archive" >&2
      return 1
    fi
  done
  printf '%s\n' "$STREAMLINE_STAMP" > "$tmp/$FETCH_STAMP" || return 1
  rm -rf "$cache_dir" || return 1
  mv -T "$tmp" "$cache_dir" || return 1
  # The unpacked DLLs carry the stamp; the 276 MB archive is not needed again.
  rm -f "$archive"
  printf '%s\n' "$cache_dir"
}

# install_fetched_set <src> <dest> <stamp> <dll>...: copies the DLLs into <dest>
# and stamps them. Other files in <dest> (amdxcffx64.dll for --fsr4-fg) stay.
# Until the last copy lands, the stamp says "incomplete", which reads as stale.
install_fetched_set() {
  local src="$1" dest="$2" stamp="$3" dll
  shift 3
  mkdir -p "$dest" || return 1
  printf 'incomplete\n' > "$dest/$FETCH_STAMP" || return 1
  for dll in "$@"; do
    larp_install_if_changed "$src/$dll" "$dest/$dll" 1 || return 1
  done
  printf '%s\n' "$stamp" > "$dest/$FETCH_STAMP"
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
  printf '  cabextract:    %s\n' "$(command -v cabextract || echo MISSING)"
  printf '  msiextract:    %s\n' "$(command -v msiextract || echo MISSING)"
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
  vcredist_count=0
  vcredist_total=0
  while IFS= read -r vc_dll; do
    vcredist_total=$((vcredist_total + 1))
    if larp_has_native_sys32_dll "$vc_dll"; then
      vcredist_count=$((vcredist_count + 1))
    fi
  done < <(larp_vcredist_dlls)
  if [[ "$vcredist_count" -eq "$vcredist_total" ]]; then
    printf '  vcredist:      native x64 Microsoft VC++ 2015-2022 (%s/%s DLLs)\n' "$vcredist_count" "$vcredist_total"
  else
    printf '  vcredist:      %s/%s native x64 DLLs (remaining are Wine builtin or missing)\n' "$vcredist_count" "$vcredist_total"
  fi
  if larp_has_native_sys32_dll dbghelp.dll; then
    printf '  dbghelp:       native x64 Microsoft dbghelp.dll installed\n'
  else
    printf '  dbghelp:       Wine builtin or missing (optional crash minidumps)\n'
  fi
  if larp_has_native_sys32_dll dxil.dll; then
    printf '  dxil:          native x64 Microsoft dxil.dll installed\n'
  else
    printf '  dxil:          not installed (optional DXIL shader validator)\n'
  fi
  if larp_is_pe64 "$WINEPREFIX/pfx/drive_c/Program Files/Microsoft PIX/$PIX_VERSION/WinPixGpuCapturer.dll" \
      && larp_is_pe64 "$WINEPREFIX/pfx/drive_c/Program Files/Microsoft PIX/$PIX_VERSION/WinPixTimingCapturer.dll"; then
    printf '  pix:           native x64 Microsoft PIX %s capture DLLs installed\n' "$PIX_VERSION"
  else
    printf '  pix:           not installed (optional Windows PIX capture DLLs)\n'
  fi
  if [[ -f "$LARP_LINUX_DATA/debug/aftermath/GFSDK_Aftermath_Lib.x64.dll" ]]; then
    printf '  aftermath:     staged in %s/debug/aftermath/\n' "$LARP_LINUX_DATA"
  else
    printf '  aftermath:     not staged (NVIDIA Developer login required; disabled under Wine)\n'
  fi
  fsr_state="$(fetched_set_state "$LARP_LINUX_DATA/fsr" "$FSR_STAMP" FSR_DLLS FSR_DLLS)"
  case "$fsr_state" in
    current) printf '  fsr:           AMD FidelityFX SDK %s DLLs in %s/fsr\n' "$FSR_VERSION" "$LARP_LINUX_DATA" ;;
    own) printf '  fsr:           your own FSR DLLs in %s/fsr\n' "$LARP_LINUX_DATA" ;;
    stale) printf '  fsr:           an older or incomplete setup.sh download in %s/fsr (FSR_ACCEPT_LICENSE=1 updates it)\n' "$LARP_LINUX_DATA" ;;
    *) printf '  fsr:           not installed (optional FSR upscaling and frame generation)\n' ;;
  esac
  if [[ "$GPU_VENDOR" == "nvidia" ]]; then
    for dll in nvngx_dlss.dll nvngx_dlssg.dll nvngx_dlssd.dll; do
      if [[ -e "$LARP_LINUX_DLSS_DIR/$dll" ]]; then
        printf '  %s: present (%s)\n' "$dll" "$LARP_LINUX_DLSS_DIR/$dll"
      else
        printf '  %s: missing in %s\n' "$dll" "$LARP_LINUX_DLSS_DIR"
      fi
    done
    sl_state="$(fetched_set_state "$LARP_LINUX_DATA/streamline" "$STREAMLINE_STAMP" STREAMLINE_REQUIRED STREAMLINE_DLLS)"
    case "$sl_state" in
      current) printf '  streamline:    NVIDIA Streamline %s in %s/streamline\n' "$STREAMLINE_VERSION" "$LARP_LINUX_DATA" ;;
      own) printf '  streamline:    your own Streamline DLLs in %s/streamline\n' "$LARP_LINUX_DATA" ;;
      stale) printf '  streamline:    an older or incomplete setup.sh download in %s/streamline (STREAMLINE_ACCEPT_LICENSE=1 updates it)\n' "$LARP_LINUX_DATA" ;;
      *) printf '  streamline:    not installed (optional LARP_FG_BACKEND=streamline)\n' ;;
    esac
  fi
  exit 0
fi

missing_tools=()
if ! command -v umu-run >/dev/null 2>&1; then
  missing_tools+=(umu-run)
fi
if [[ "$SKIP_D3DCOMPILER" -eq 0 && ( "$IS_INTERACTIVE" -eq 1 || "$ACCEPT_D3DCOMPILER_LICENSE" == "1" ) ]]; then
  extract_tool >/dev/null 2>&1 || missing_tools+=(unzip)
  command -v curl >/dev/null 2>&1 || command -v wget >/dev/null 2>&1 || missing_tools+=(curl)
fi
if [[ "$SKIP_VCREDIST" -eq 0 && "$ACCEPT_VCREDIST_LICENSE" == "1" ]]; then
  command -v cabextract >/dev/null 2>&1 || missing_tools+=(cabextract)
  command -v curl >/dev/null 2>&1 || command -v wget >/dev/null 2>&1 || missing_tools+=(curl)
fi
if [[ "$SKIP_DXIL" -eq 0 && ( "$ACCEPT_DXIL_LICENSE" == "1" || "$ACCEPT_D3DCOMPILER_LICENSE" == "1" ) ]]; then
  extract_tool >/dev/null 2>&1 || missing_tools+=(unzip)
  command -v curl >/dev/null 2>&1 || command -v wget >/dev/null 2>&1 || missing_tools+=(curl)
fi
if [[ "$SKIP_DBGHELP" -eq 0 && "$ACCEPT_DBGHELP_LICENSE" == "1" ]]; then
  extract_tool >/dev/null 2>&1 || missing_tools+=(unzip)
  command -v curl >/dev/null 2>&1 || command -v wget >/dev/null 2>&1 || missing_tools+=(curl)
fi
if [[ "$SKIP_PIX" -eq 0 && "$ACCEPT_PIX_LICENSE" == "1" ]]; then
  command -v cabextract >/dev/null 2>&1 || missing_tools+=(cabextract)
  command -v msiextract >/dev/null 2>&1 || missing_tools+=(msitools)
  command -v curl >/dev/null 2>&1 || command -v wget >/dev/null 2>&1 || missing_tools+=(curl)
fi
if [[ "$GPU_VENDOR" == "nvidia" && "$SKIP_DLSS" -eq 0 && ( "$IS_INTERACTIVE" -eq 1 || "$ACCEPT_DLSS_LICENSE" == "1" ) ]]; then
  command -v curl >/dev/null 2>&1 || command -v wget >/dev/null 2>&1 || missing_tools+=(curl)
fi
if [[ "$SKIP_FSR" -eq 0 && ( "$IS_INTERACTIVE" -eq 1 || "$ACCEPT_FSR_LICENSE" == "1" ) ]]; then
  command -v curl >/dev/null 2>&1 || command -v wget >/dev/null 2>&1 || missing_tools+=(curl)
fi
if [[ "$GPU_VENDOR" == "nvidia" && "$SKIP_STREAMLINE" -eq 0 && ( "$IS_INTERACTIVE" -eq 1 || "$ACCEPT_STREAMLINE_LICENSE" == "1" ) ]]; then
  extract_tool >/dev/null 2>&1 || missing_tools+=(unzip)
  command -v curl >/dev/null 2>&1 || command -v wget >/dev/null 2>&1 || missing_tools+=(curl)
fi

if [[ "${#missing_tools[@]}" -gt 0 ]]; then
  larp_reexec_in_nix "$REPO_ROOT" "$SCRIPT_PATH" "${ORIG_ARGS[@]}" || true
  printf 'error: missing required runtime tool(s): %s\n' "${missing_tools[*]}" >&2
  printf 'Install them with your package manager, run nix develop "path:%s", or set LARP_NIX_AUTO=1.\n' "$REPO_ROOT" >&2
  exit 1
fi

if [[ -z "$PROTON_DIR" ]]; then
  printf 'error: no Steam Proton installation found.\n' >&2
  printf 'Install Proton Experimental via Steam, or set PROTONPATH=/path/to/proton.\n' >&2
  exit 1
fi

if [[ "$IS_INTERACTIVE" -eq 1 ]]; then
  printf '=== larp Linux Guided Setup ===\n'
  printf '  GPU:      %s\n' "$GPU_VENDOR"
  printf '  Proton:   %s\n' "$PROTON_DIR"
  printf '  Data dir: %s\n' "$LARP_LINUX_DATA"
  printf '  Config:   %s\n\n' "$CONFIG_FILE"

  do_config=0
  if [[ ! -f "$CONFIG_FILE" || -z "${LARP_GAME_EXE:-}" ]]; then
    do_config=1
  elif ask_yn "Configuration already exists at $CONFIG_FILE. Review or update it?" n; then
    do_config=1
  fi

  if [[ "$do_config" -eq 1 ]]; then
    chosen_game="${LARP_GAME_EXE:-}"
    while true; do
      game_input="$(ask_value 'Path to game_scarlett_master.exe or game folder (blank to skip)' "$chosen_game")"
      if [[ -z "$game_input" ]]; then
        chosen_game=""
        break
      fi
      if resolved_game="$(resolve_game_exe_input "$game_input")"; then
        chosen_game="$resolved_game"
        break
      fi
      printf 'warning: could not find game_scarlett_master.exe at "%s".\n' "$game_input" >&2
    done

    chosen_home="${LARP_HOME:-$LARP_LINUX_DATA}"
    while true; do
      home_input="$(ask_value 'Runtime data/prefix directory outside repo (LARP_HOME)' "$chosen_home")"
      if larp_is_inside_repo "$home_input" "$REPO_ROOT"; then
        printf 'error: "%s" is inside the repo (%s); pick a directory outside because of .larp-root.\n' "$home_input" "$REPO_ROOT" >&2
        continue
      fi
      chosen_home="$(larp_abspath "$home_input")"
      break
    done

    if [[ "$chosen_home" != "${LARP_HOME:-$LARP_LINUX_DATA}" ]]; then
      export LARP_HOME="$chosen_home"
      export LARP_LINUX_DATA="$chosen_home"
      export LARP_LINUX_CACHE="$chosen_home/cache"
      export WINEPREFIX="$chosen_home/pfx"
      export LARP_LINUX_DLSS_DIR="$chosen_home/dlss"
      export LARP_LINUX_LOG="$chosen_home/play.log"
    fi

    display_default="y"
    if [[ "${LARP_DISPLAY_MODE:-borderless}" == "windowed" ]]; then
      display_default="n"
    fi
    chosen_display="windowed"
    if ask_yn 'Start in borderless fullscreen by default (LARP_DISPLAY_MODE=borderless)?' "$display_default"; then
      chosen_display="borderless"
    fi

    if [[ "$CONFIG_FILE" != "/dev/null" ]] && ask_yn "Save these settings to $CONFIG_FILE?" y; then
      [[ -n "$chosen_game" ]] && upsert_env_var "$CONFIG_FILE" LARP_GAME_EXE "$chosen_game"
      upsert_env_var "$CONFIG_FILE" LARP_HOME "$chosen_home"
      upsert_env_var "$CONFIG_FILE" LARP_DISPLAY_MODE "$chosen_display"
      printf 'Saved configuration to %s.\n\n' "$CONFIG_FILE"
    fi
  fi
fi

mkdir -p \
  "$LARP_LINUX_DATA/data" \
  "$LARP_LINUX_DATA/logs" \
  "$LARP_LINUX_DLSS_DIR" \
  "$WINEPREFIX" \
  "$LARP_LINUX_CACHE/d3dcompiler" \
  "$LARP_LINUX_CACHE/vcredist/x64" \
  "$LARP_LINUX_CACHE/debug" \
  "$LARP_LINUX_CACHE/dlss" \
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

# --- Native d3dcompiler_47.dll (host ray tracing) ---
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
    if [[ "$IS_INTERACTIVE" -eq 1 && "$ACCEPT_D3DCOMPILER_LICENSE" != "1" ]]; then
      printf '\nNative x64 Microsoft d3dcompiler_47.dll is required for host ray tracing under Wine.\n'
      if ask_yn "Download & extract it from Microsoft.Windows.SDK.CPP ($D3DCOMPILER_VERSION) via NuGet?" y; then
        printf '  License: https://aka.ms/WinSDKLicenseURL\n'
        if ask_yn 'Do you accept the Microsoft Windows SDK License Terms?' n; then
          ACCEPT_D3DCOMPILER_LICENSE=1
        fi
      fi
      if [[ "$ACCEPT_D3DCOMPILER_LICENSE" != "1" ]]; then
        custom_d3d="$(ask_value 'Optional path to your own x64 d3dcompiler_47.dll (blank to skip)' '')"
        if [[ -n "$custom_d3d" ]]; then
          if ! larp_is_pe64 "$custom_d3d" || larp_is_wine_builtin "$custom_d3d"; then
            printf 'warning: %s is not a native 64-bit PE d3dcompiler_47.dll; skipping.\n' "$custom_d3d" >&2
          else
            NATIVE_SRC="$(larp_abspath "$custom_d3d")"
          fi
        fi
      fi
    fi

    if [[ -z "$NATIVE_SRC" ]]; then
      NATIVE_SRC="$(fetch_nuget_d3dcompiler || true)"
    fi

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

# --- Native Visual C++ 2015-2022 Redistributable (x64) ---
if [[ "$SKIP_VCREDIST" -eq 0 ]]; then
  SYS32="$(larp_wine_system32_dir)"
  USER_REG="$WINEPREFIX/pfx/user.reg"
  VCREDIST_SRC_DIR=""

  if [[ -n "$VCREDIST_DIR_ARG" ]]; then
    while IFS= read -r vc_dll; do
      if ! larp_is_pe64 "$VCREDIST_DIR_ARG/$vc_dll" || larp_is_wine_builtin "$VCREDIST_DIR_ARG/$vc_dll"; then
        printf 'error: %s/%s is not a native 64-bit Windows PE DLL.\n' "$VCREDIST_DIR_ARG" "$vc_dll" >&2
        exit 1
      fi
    done < <(larp_vcredist_dlls)
    VCREDIST_SRC_DIR="$(larp_abspath "$VCREDIST_DIR_ARG")"
  elif [[ "$FORCE_VCREDIST" -eq 0 ]] && larp_has_native_vcredist; then
    printf 'Native x64 VC++ 2015-2022 DLLs already present in %s.\n' "$SYS32"
    if [[ -f "$USER_REG" ]]; then
      while IFS= read -r vc_dll; do
        larp_upsert_wine_dll_override "$USER_REG" "${vc_dll%.dll}" "native,builtin"
      done < <(larp_vcredist_dlls)
    fi
  else
    if [[ "$IS_INTERACTIVE" -eq 1 && "$ACCEPT_VCREDIST_LICENSE" != "1" ]]; then
      printf '\nNative x64 Microsoft Visual C++ 2015-2022 Redistributable DLLs replace Wine builtins in system32.\n'
      if ask_yn "Download & extract x64 DLLs from Microsoft VC_redist.x64.exe ($VCREDIST_VERSION)?" y; then
        printf '  License: https://visualstudio.microsoft.com/license-terms/vs2022-ga-community/\n'
        if ask_yn 'Do you accept the Microsoft Visual C++ License Terms?' n; then
          ACCEPT_VCREDIST_LICENSE=1
        fi
      fi
      if [[ "$ACCEPT_VCREDIST_LICENSE" != "1" ]]; then
        custom_vc="$(ask_value 'Optional directory containing native x64 VC++ 2015-2022 DLLs (blank to skip)' '')"
        if [[ -n "$custom_vc" ]]; then
          vc_ok=1
          while IFS= read -r vc_dll; do
            if ! larp_is_pe64 "$custom_vc/$vc_dll" || larp_is_wine_builtin "$custom_vc/$vc_dll"; then
              printf 'warning: %s/%s is not a native 64-bit PE DLL; skipping VC++ dir.\n' "$custom_vc" "$vc_dll" >&2
              vc_ok=0
              break
            fi
          done < <(larp_vcredist_dlls)
          [[ "$vc_ok" -eq 1 ]] && VCREDIST_SRC_DIR="$(larp_abspath "$custom_vc")"
        fi
      fi
    fi

    if [[ -z "$VCREDIST_SRC_DIR" ]]; then
      VCREDIST_SRC_DIR="$(fetch_vcredist_dlls || true)"
    fi

    if [[ -z "$VCREDIST_SRC_DIR" ]]; then
      cat <<EOF
note: native Microsoft VC++ 2015-2022 x64 DLLs are not all installed in $SYS32.
To extract them from official Microsoft VC_redist.x64.exe ($VCREDIST_VERSION), read:
  https://visualstudio.microsoft.com/license-terms/vs2022-ga-community/
Then re-run with (requires cabextract):
  VCREDIST_ACCEPT_LICENSE=1 linux/setup.sh
Or provide a directory containing the 10 x64 DLLs:
  linux/setup.sh --vcredist-dir /path/to/x64-dlls
EOF
    fi
  fi

  if [[ -n "$VCREDIST_SRC_DIR" ]]; then
    while IFS= read -r vc_dll; do
      larp_install_if_changed "$VCREDIST_SRC_DIR/$vc_dll" "$SYS32/$vc_dll" 1
      if [[ -f "$USER_REG" ]]; then
        larp_upsert_wine_dll_override "$USER_REG" "${vc_dll%.dll}" "native,builtin"
      fi
    done < <(larp_vcredist_dlls)
    printf 'Installed 10 native x64 VC++ 2015-2022 DLLs into %s.\n' "$SYS32"
  fi
fi

# --- Optional Debugging DLLs (dxil.dll, dbghelp.dll, Microsoft PIX) ---
SYS32="$(larp_wine_system32_dir)"
USER_REG="$WINEPREFIX/pfx/user.reg"

if [[ "$SKIP_DXIL" -eq 0 ]]; then
  DXIL_KITS_DEST="$WINEPREFIX/pfx/drive_c/Program Files (x86)/Windows Kits/10/bin/10.0.26100.0/x64/dxil.dll"
  DXIL_SYS_DEST="$SYS32/dxil.dll"
  DXIL_SRC=""

  if [[ -n "$DXIL_PATH_ARG" ]]; then
    if ! larp_is_pe64 "$DXIL_PATH_ARG" || larp_is_wine_builtin "$DXIL_PATH_ARG"; then
      printf 'error: %s is not a native 64-bit Windows dxil.dll.\n' "$DXIL_PATH_ARG" >&2
      exit 1
    fi
    DXIL_SRC="$(larp_abspath "$DXIL_PATH_ARG")"
  elif [[ "$FORCE_DXIL" -eq 0 ]] && larp_has_native_sys32_dll dxil.dll && larp_is_pe64 "$DXIL_KITS_DEST"; then
    printf 'Native x64 dxil.dll already present.\n'
  else
    if [[ "$IS_INTERACTIVE" -eq 1 && "$ACCEPT_DXIL_LICENSE" != "1" ]]; then
      if [[ "$ACCEPT_D3DCOMPILER_LICENSE" == "1" ]]; then
        if ask_yn 'Install optional x64 dxil.dll (DXIL validator, LARP_DXIL) from the Windows SDK package?' n; then
          ACCEPT_DXIL_LICENSE=1
        fi
      else
        if ask_yn "Download & extract optional x64 dxil.dll from Microsoft.Windows.SDK.CPP ($D3DCOMPILER_VERSION)?" n; then
          printf '  License: https://aka.ms/WinSDKLicenseURL\n'
          if ask_yn 'Do you accept the Microsoft Windows SDK License Terms?' n; then
            ACCEPT_DXIL_LICENSE=1
          fi
        fi
      fi
      if [[ "$ACCEPT_DXIL_LICENSE" != "1" ]]; then
        custom_dxil="$(ask_value 'Optional path to your own x64 dxil.dll (blank to skip)' '')"
        if [[ -n "$custom_dxil" ]]; then
          if ! larp_is_pe64 "$custom_dxil" || larp_is_wine_builtin "$custom_dxil"; then
            printf 'warning: %s is not a native 64-bit PE dxil.dll; skipping.\n' "$custom_dxil" >&2
          else
            DXIL_SRC="$(larp_abspath "$custom_dxil")"
          fi
        fi
      fi
    fi

    if [[ -z "$DXIL_SRC" ]]; then
      DXIL_SRC="$(fetch_nuget_dxil || true)"
    fi
  fi

  if [[ -n "$DXIL_SRC" ]]; then
    larp_install_if_changed "$DXIL_SRC" "$DXIL_KITS_DEST" 1
    larp_install_if_changed "$DXIL_SRC" "$DXIL_SYS_DEST" 1
    printf 'Installed native x64 dxil.dll into Windows Kits x64 and %s.\n' "$SYS32"
  fi
fi

if [[ "$SKIP_DBGHELP" -eq 0 ]]; then
  PREFIX_DBGHELP="$SYS32/dbghelp.dll"
  DBGHELP_SRC=""

  if [[ -n "$DBGHELP_PATH_ARG" ]]; then
    if ! larp_is_pe64 "$DBGHELP_PATH_ARG" || larp_is_wine_builtin "$DBGHELP_PATH_ARG"; then
      printf 'error: %s is not a native 64-bit Windows dbghelp.dll.\n' "$DBGHELP_PATH_ARG" >&2
      exit 1
    fi
    DBGHELP_SRC="$(larp_abspath "$DBGHELP_PATH_ARG")"
  elif [[ "$FORCE_DBGHELP" -eq 0 ]] && larp_has_native_sys32_dll dbghelp.dll; then
    printf 'Native x64 dbghelp.dll already present in %s.\n' "$SYS32"
    if [[ -f "$USER_REG" ]]; then
      larp_upsert_wine_dll_override "$USER_REG" "dbghelp" "native,builtin"
    fi
  else
    if [[ "$IS_INTERACTIVE" -eq 1 && "$ACCEPT_DBGHELP_LICENSE" != "1" ]]; then
      if ask_yn "Download & extract optional native x64 dbghelp.dll from Microsoft.Debugging.Platform.DbgEng ($DBGENG_VERSION)?" n; then
        printf '  License: https://aka.ms/WinSDKLicenseURL\n'
        if ask_yn 'Do you accept the Microsoft Windows SDK / DbgEng License Terms?' n; then
          ACCEPT_DBGHELP_LICENSE=1
        fi
      fi
      if [[ "$ACCEPT_DBGHELP_LICENSE" != "1" ]]; then
        custom_dbghelp="$(ask_value 'Optional path to your own x64 dbghelp.dll (blank to skip)' '')"
        if [[ -n "$custom_dbghelp" ]]; then
          if ! larp_is_pe64 "$custom_dbghelp" || larp_is_wine_builtin "$custom_dbghelp"; then
            printf 'warning: %s is not a native 64-bit PE dbghelp.dll; skipping.\n' "$custom_dbghelp" >&2
          else
            DBGHELP_SRC="$(larp_abspath "$custom_dbghelp")"
          fi
        fi
      fi
    fi

    if [[ -z "$DBGHELP_SRC" ]]; then
      DBGHELP_SRC="$(fetch_nuget_dbghelp || true)"
    fi
  fi

  if [[ -n "$DBGHELP_SRC" ]]; then
    larp_install_if_changed "$DBGHELP_SRC" "$PREFIX_DBGHELP" 1
    if [[ -f "$USER_REG" ]]; then
      larp_upsert_wine_dll_override "$USER_REG" "dbghelp" "native,builtin"
    fi
    printf 'Installed native x64 dbghelp.dll into %s.\n' "$PREFIX_DBGHELP"
  fi
fi

if [[ "$SKIP_PIX" -eq 0 ]]; then
  PIX_DEST_DIR="$WINEPREFIX/pfx/drive_c/Program Files/Microsoft PIX/$PIX_VERSION"
  PIX_SRC_DIR=""

  if [[ -n "$PIX_DIR_ARG" ]]; then
    for pix_dll in WinPixGpuCapturer.dll WinPixTimingCapturer.dll; do
      if ! larp_is_pe64 "$PIX_DIR_ARG/$pix_dll" || larp_is_wine_builtin "$PIX_DIR_ARG/$pix_dll"; then
        printf 'error: %s/%s is not a native 64-bit Windows PE DLL.\n' "$PIX_DIR_ARG" "$pix_dll" >&2
        exit 1
      fi
    done
    PIX_SRC_DIR="$(larp_abspath "$PIX_DIR_ARG")"
  elif [[ "$FORCE_PIX" -eq 0 ]] \
      && larp_is_pe64 "$PIX_DEST_DIR/WinPixGpuCapturer.dll" && ! larp_is_wine_builtin "$PIX_DEST_DIR/WinPixGpuCapturer.dll" \
      && larp_is_pe64 "$PIX_DEST_DIR/WinPixTimingCapturer.dll" && ! larp_is_wine_builtin "$PIX_DEST_DIR/WinPixTimingCapturer.dll"; then
    printf 'Microsoft PIX %s capture DLLs already present.\n' "$PIX_VERSION"
  else
    if [[ "$IS_INTERACTIVE" -eq 1 && "$ACCEPT_PIX_LICENSE" != "1" ]]; then
      if ask_yn "Download & extract optional Microsoft PIX $PIX_VERSION capture DLLs (~452 MB; LARP_PIX=1; Windows PIX target)?" n; then
        printf '  Download & terms: https://devblogs.microsoft.com/pix/download/\n'
        if ask_yn 'Do you accept the Microsoft PIX License Terms?' n; then
          ACCEPT_PIX_LICENSE=1
        fi
      fi
      if [[ "$ACCEPT_PIX_LICENSE" != "1" ]]; then
        custom_pix="$(ask_value 'Optional directory containing WinPixGpuCapturer.dll and WinPixTimingCapturer.dll (blank to skip)' '')"
        if [[ -n "$custom_pix" ]]; then
          if larp_is_pe64 "$custom_pix/WinPixGpuCapturer.dll" && larp_is_pe64 "$custom_pix/WinPixTimingCapturer.dll"; then
            PIX_SRC_DIR="$(larp_abspath "$custom_pix")"
          else
            printf 'warning: %s lacks valid 64-bit WinPixGpuCapturer.dll / WinPixTimingCapturer.dll; skipping.\n' "$custom_pix" >&2
          fi
        fi
      fi
    fi

    if [[ -z "$PIX_SRC_DIR" ]]; then
      PIX_SRC_DIR="$(fetch_pix_capturers || true)"
    fi
  fi

  if [[ -n "$PIX_SRC_DIR" ]]; then
    for pix_dll in WinPixGpuCapturer.dll WinPixTimingCapturer.dll; do
      larp_install_if_changed "$PIX_SRC_DIR/$pix_dll" "$PIX_DEST_DIR/$pix_dll" 1
    done
    printf 'Installed Microsoft PIX %s capture DLLs into %s.\n' "$PIX_VERSION" "$PIX_DEST_DIR"
  fi
fi

# --- NVIDIA DLSS (driver Wine DLLs + opt-in/user-supplied nvngx_dlss.dll) ---
if [[ "$GPU_VENDOR" == "nvidia" && "$SKIP_DLSS" -eq 0 ]]; then
  nv_wine_dir="$(larp_find_nvidia_wine_dir || true)"

  DLSS_DEST="$LARP_LINUX_DLSS_DIR/nvngx_dlss.dll"
  dlss_src="${DLSS_SOURCE_ARG:-${LARP_DLSS_SOURCE_DIR:-}}"

  if [[ -n "$dlss_src" ]]; then
    if [[ -d "$dlss_src" ]]; then
      dlss_src="$dlss_src/nvngx_dlss.dll"
    fi
    if ! larp_is_pe64 "$dlss_src" || larp_is_wine_builtin "$dlss_src"; then
      printf 'error: %s is not a valid native 64-bit nvngx_dlss.dll.\n' "$dlss_src" >&2
      exit 1
    fi
    ln -sf "$(larp_abspath "$dlss_src")" "$DLSS_DEST"
    printf 'Linked user-supplied nvngx_dlss.dll -> %s\n' "$dlss_src"
  elif [[ "$FORCE_DLSS" -eq 0 ]] && larp_is_pe64 "$DLSS_DEST" && ! larp_is_wine_builtin "$DLSS_DEST"; then
    printf 'NVIDIA nvngx_dlss.dll already present in %s.\n' "$LARP_LINUX_DLSS_DIR"
  else
    dlss_fetched=""
    if [[ "$IS_INTERACTIVE" -eq 1 && "$ACCEPT_DLSS_LICENSE" != "1" ]]; then
      printf '\nNVIDIA DLSS Super Resolution requires x64 nvngx_dlss.dll in %s.\n' "$LARP_LINUX_DLSS_DIR"
      if ask_yn "Download x64 nvngx_dlss.dll from the official NVIDIA/DLSS ($DLSS_VERSION) repository?" y; then
        printf '  License: https://github.com/NVIDIA/DLSS/blob/%s/LICENSE.txt\n' "$DLSS_VERSION"
        if ask_yn 'Do you accept the NVIDIA RTX SDKs License Terms?' n; then
          ACCEPT_DLSS_LICENSE=1
        fi
      fi
      if [[ "$ACCEPT_DLSS_LICENSE" != "1" ]]; then
        custom_dlss="$(ask_value 'Optional path to a local nvngx_dlss.dll or folder (blank to skip)' '')"
        if [[ -n "$custom_dlss" ]]; then
          [[ -d "$custom_dlss" ]] && custom_dlss="$custom_dlss/nvngx_dlss.dll"
          if ! larp_is_pe64 "$custom_dlss" || larp_is_wine_builtin "$custom_dlss"; then
            printf 'warning: %s is not a valid 64-bit PE nvngx_dlss.dll; skipping.\n' "$custom_dlss" >&2
          else
            ln -sf "$(larp_abspath "$custom_dlss")" "$DLSS_DEST"
            printf 'Linked user-supplied nvngx_dlss.dll -> %s\n' "$custom_dlss"
          fi
        fi
      fi
    fi

    if [[ ! -e "$DLSS_DEST" || "$FORCE_DLSS" -eq 1 ]]; then
      dlss_fetched="$(fetch_github_dlss nvngx_dlss.dll "$DLSS_URL" "$DLSS_SHA256" || true)"
      if [[ -n "$dlss_fetched" ]]; then
        if [[ ! -f "$dlss_fetched" ]] || ! larp_is_pe64 "$dlss_fetched" || larp_is_wine_builtin "$dlss_fetched"; then
          printf 'error: %s is not a valid x64 nvngx_dlss.dll.\n' "$dlss_fetched" >&2
          exit 1
        fi
        if [[ -f "$DLSS_DEST" && ! -L "$DLSS_DEST" ]] && cmp -s "$dlss_fetched" "$DLSS_DEST"; then
          printf 'nvngx_dlss.dll in %s is already %s.\n' "$LARP_LINUX_DLSS_DIR" "$DLSS_VERSION"
        else
          larp_install_if_changed "$dlss_fetched" "$DLSS_DEST" 1
          printf 'Installed x64 nvngx_dlss.dll (%s) into %s.\n' "$DLSS_VERSION" "$DLSS_DEST"
        fi
      elif [[ ! -e "$DLSS_DEST" ]]; then
        cat <<EOF
note: nvngx_dlss.dll was not found in $LARP_LINUX_DLSS_DIR.
To download the x64 DLL from official NVIDIA/DLSS ($DLSS_VERSION), read:
  https://github.com/NVIDIA/DLSS/blob/$DLSS_VERSION/LICENSE.txt
Then re-run with:
  DLSS_ACCEPT_LICENSE=1 linux/setup.sh
Or copy/link your own nvngx_dlss.dll:
  linux/setup.sh --dlss-dir /path/to/dir
EOF
      fi
    fi
  fi

  # nvngx_dlssg.dll (frame generation) and nvngx_dlssd.dll (ray reconstruction):
  # NVIDIA/DLSS's when its license is accepted, else a link to the driver's.
  # A link into the driver's directory is replaced by the download; a file of
  # the user's only with --force-dlss.
  for dll in nvngx_dlssg.dll nvngx_dlssd.dll; do
    dest="$LARP_LINUX_DLSS_DIR/$dll"
    case "$dll" in
      nvngx_dlssg.dll) sha="$DLSSG_SHA256" ;;
      nvngx_dlssd.dll) sha="$DLSSD_SHA256" ;;
    esac
    driver_link=0
    if [[ -L "$dest" && -n "$nv_wine_dir" && "$(readlink "$dest")" == "$nv_wine_dir/$dll" ]]; then
      driver_link=1
    fi
    if [[ "$ACCEPT_DLSS_LICENSE" == "1" ]] && [[ ! -e "$dest" || "$driver_link" -eq 1 || "$FORCE_DLSS" -eq 1 ]]; then
      fetched="$(fetch_github_dlss "$dll" "$DLSS_BASE_URL/$dll" "$sha" || true)"
      if [[ -n "$fetched" ]]; then
        if [[ -f "$dest" && ! -L "$dest" ]] && cmp -s "$fetched" "$dest"; then
          printf '%s in %s is already %s.\n' "$dll" "$LARP_LINUX_DLSS_DIR" "$DLSS_VERSION"
        else
          larp_install_if_changed "$fetched" "$dest" 1
          printf 'Installed x64 %s (%s) into %s.\n' "$dll" "$DLSS_VERSION" "$dest"
        fi
        continue
      fi
      printf 'warning: %s from NVIDIA/DLSS %s could not be fetched; keeping what %s has.\n' "$dll" "$DLSS_VERSION" "$LARP_LINUX_DLSS_DIR" >&2
    fi
    if [[ ! -e "$dest" && -n "$nv_wine_dir" && -e "$nv_wine_dir/$dll" ]]; then
      ln -s "$nv_wine_dir/$dll" "$dest"
      printf 'Linked %s -> %s\n' "$dest" "$nv_wine_dir/$dll"
      driver_link=1
    fi
    if [[ "$driver_link" -eq 1 && "$ACCEPT_DLSS_LICENSE" != "1" ]]; then
      printf "note: %s is the NVIDIA driver's copy; DLSS_ACCEPT_LICENSE=1 linux/setup.sh installs NVIDIA/DLSS %s's.\n" "$dll" "$DLSS_VERSION"
    fi
  done
fi

# --- AMD FSR (FidelityFX SDK DLLs for the F10 menu's FSR rows, any GPU) ---
if [[ "$SKIP_FSR" -eq 0 ]]; then
  FSR_DEST_DIR="$LARP_LINUX_DATA/fsr"
  fsr_state="$(fetched_set_state "$FSR_DEST_DIR" "$FSR_STAMP" FSR_DLLS FSR_DLLS)"
  if [[ "$FORCE_FSR" -eq 0 && "$fsr_state" == current ]]; then
    printf 'AMD FidelityFX SDK %s DLLs already present in %s.\n' "$FSR_VERSION" "$FSR_DEST_DIR"
  elif [[ "$FORCE_FSR" -eq 0 && "$fsr_state" == own ]]; then
    printf 'Keeping your own FSR DLLs in %s (--force-fsr replaces them).\n' "$FSR_DEST_DIR"
  else
    if [[ "$IS_INTERACTIVE" -eq 1 && "$ACCEPT_FSR_LICENSE" != "1" ]]; then
      printf '\nFSR upscaling and frame generation in the F10 menu need the AMD FidelityFX SDK DLLs in %s.\n' "$FSR_DEST_DIR"
      if ask_yn "Download them from the official AMD FidelityFX SDK ($FSR_VERSION) repository?" y; then
        printf '  License: %s\n' "$FSR_LICENSE_URL"
        if ask_yn 'Do you accept the AMD FidelityFX SDK License Terms?' n; then
          ACCEPT_FSR_LICENSE=1
        fi
      fi
    fi
    if [[ "$ACCEPT_FSR_LICENSE" == "1" ]]; then
      if fsr_src="$(fetch_fsr_dlls)"; then
        install_fetched_set "$fsr_src" "$FSR_DEST_DIR" "$FSR_STAMP" "${FSR_DLLS[@]}" || exit 1
        printf 'Installed AMD FidelityFX SDK %s DLLs into %s.\n' "$FSR_VERSION" "$FSR_DEST_DIR"
      else
        printf 'warning: the FSR DLLs could not be fetched; the F10 menu will not offer FSR.\n' >&2
      fi
    elif [[ "$fsr_state" == stale ]]; then
      printf 'note: the FSR DLLs in %s are an older or incomplete setup.sh download; FSR_ACCEPT_LICENSE=1 linux/setup.sh updates them to %s.\n' "$FSR_DEST_DIR" "$FSR_VERSION"
    elif [[ "$fsr_state" != missing ]]; then
      printf 'note: --force-fsr downloads only with the license accepted (FSR_ACCEPT_LICENSE=1 or --accept-fsr-license); keeping the DLLs in %s.\n' "$FSR_DEST_DIR"
    else
      printf 'note: no FSR DLLs in %s, so the F10 menu will not offer FSR. Read %s, then run FSR_ACCEPT_LICENSE=1 linux/setup.sh.\n' "$FSR_DEST_DIR" "$FSR_LICENSE_URL"
    fi
  fi
fi

# --- NVIDIA Streamline (LARP_FG_BACKEND=streamline) ---
if [[ "$GPU_VENDOR" == "nvidia" && "$SKIP_STREAMLINE" -eq 0 ]]; then
  STREAMLINE_DEST_DIR="$LARP_LINUX_DATA/streamline"
  sl_state="$(fetched_set_state "$STREAMLINE_DEST_DIR" "$STREAMLINE_STAMP" STREAMLINE_REQUIRED STREAMLINE_DLLS)"
  if [[ "$FORCE_STREAMLINE" -eq 0 && "$sl_state" == current ]]; then
    printf 'NVIDIA Streamline %s already present in %s.\n' "$STREAMLINE_VERSION" "$STREAMLINE_DEST_DIR"
  elif [[ "$FORCE_STREAMLINE" -eq 0 && "$sl_state" == own ]]; then
    printf 'Keeping your own Streamline DLLs in %s (--force-streamline replaces them).\n' "$STREAMLINE_DEST_DIR"
  else
    if [[ "$IS_INTERACTIVE" -eq 1 && "$ACCEPT_STREAMLINE_LICENSE" != "1" ]]; then
      printf '\nDLSS frame generation and Reflex through LARP_FG_BACKEND=streamline need NVIDIA Streamline in %s.\n' "$STREAMLINE_DEST_DIR"
      if ask_yn "Download the NVIDIA Streamline SDK ($STREAMLINE_VERSION, 276 MB) from its official repository?" y; then
        printf '  License: %s\n' "$STREAMLINE_LICENSE_URL"
        if ask_yn 'Do you accept the NVIDIA Streamline SDK License Terms?' n; then
          ACCEPT_STREAMLINE_LICENSE=1
        fi
      fi
    fi
    if [[ "$ACCEPT_STREAMLINE_LICENSE" == "1" ]]; then
      if sl_src="$(fetch_streamline_dlls)"; then
        install_fetched_set "$sl_src" "$STREAMLINE_DEST_DIR" "$STREAMLINE_STAMP" "${STREAMLINE_DLLS[@]}" || exit 1
        printf 'Installed NVIDIA Streamline %s into %s.\n' "$STREAMLINE_VERSION" "$STREAMLINE_DEST_DIR"
      else
        printf 'warning: Streamline could not be fetched; LARP_FG_BACKEND=streamline will not start.\n' >&2
      fi
    elif [[ "$sl_state" == stale ]]; then
      printf 'note: the Streamline DLLs in %s are an older or incomplete setup.sh download; STREAMLINE_ACCEPT_LICENSE=1 linux/setup.sh updates them to %s.\n' "$STREAMLINE_DEST_DIR" "$STREAMLINE_VERSION"
    elif [[ "$sl_state" != missing ]]; then
      printf 'note: --force-streamline downloads only with the license accepted (STREAMLINE_ACCEPT_LICENSE=1 or --accept-streamline-license); keeping the DLLs in %s.\n' "$STREAMLINE_DEST_DIR"
    else
      printf 'note: no Streamline in %s; the default ngx frame generation backend does not need it. Read %s, then run STREAMLINE_ACCEPT_LICENSE=1 linux/setup.sh.\n' "$STREAMLINE_DEST_DIR" "$STREAMLINE_LICENSE_URL"
    fi
  fi
fi

printf '\nSetup complete.\n'
if [[ ! -f "$REPO_ROOT/target/x86_64-pc-windows-msvc/release/larp.exe" ]]; then
  printf 'Next step 1: build larp.exe with: %s/build.sh --install-toolchain\n' "$SCRIPT_DIR"
  printf 'Next step 2: launch the game with: %s/run.sh\n' "$SCRIPT_DIR"
else
  printf 'Next step: launch the game with: %s/run.sh\n' "$SCRIPT_DIR"
fi
