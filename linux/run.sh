#!/usr/bin/env bash
set -euo pipefail
# Started with standard error closed, the first warning would end the launcher under set -e.
# bash may then hold the script itself as fd 2, open for reading only.
larp_fd2_flags=""
if [[ -r /proc/self/fdinfo/2 ]]; then
  while read -r larp_fd2_key larp_fd2_val; do
    [[ "$larp_fd2_key" == "flags:" ]] && larp_fd2_flags="$larp_fd2_val"
  done < /proc/self/fdinfo/2
fi
if [[ ! -e /dev/fd/2 ]] || [[ -n "$larp_fd2_flags" && $((8#$larp_fd2_flags & 3)) -eq 0 ]]; then
  exec 2>/dev/null
fi
unset larp_fd2_flags larp_fd2_key larp_fd2_val

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
SCRIPT_PATH="$SCRIPT_DIR/$(basename "${BASH_SOURCE[0]}")"
# shellcheck source=/dev/null
source "$SCRIPT_DIR/common.sh"

REPO_ROOT="$(larp_repo_root)"
# The Mesa cache variables as the caller passed them, before linux.env can set its own
# (see FROM_STEAM below).
CALLER_MESA_DIR="${MESA_SHADER_CACHE_DIR-}"
CALLER_MESA_MAX="${MESA_SHADER_CACHE_MAX_SIZE-}"
# Every setting comes from the config file: the launcher sets no values of its own, and the
# title's options are left to the layer's menu. LARP_LINUX_CONFIG=/dev/null runs without one.
LARP_CONFIG_FILE="$(larp_config_path)"
if [[ "$LARP_CONFIG_FILE" != "/dev/null" && ! -f "$LARP_CONFIG_FILE" ]]; then
  printf 'error: no config file at %s.\n' "$LARP_CONFIG_FILE" >&2
  printf 'Copy %s there and edit it, or set LARP_LINUX_CONFIG.\n' "$SCRIPT_DIR/config.example.env" >&2
  exit 1
fi
larp_load_config "$REPO_ROOT"

DRY_RUN=0
RUN_SETUP=0
REBUILD=0
NO_TAIL=0
PRINT_ENV=0
NO_NETNS="${LARP_NO_NETNS:-0}"
PROFILE="release"
GAME_ARG=""
PASS_ARGS=()

usage() {
  cat <<'EOF'
Usage: linux/run.sh [options] [game_exe_or_dir] [-- extra larp args...]

Launch an Xbox Series title via larp.exe inside Proton (umu-run).

Options:
  --dry-run                Prepare without passing --execute to larp.exe
  --setup                  Run linux/setup.sh before launching
  --rebuild                Build larp.exe from this checkout (linux/build.sh) first, then run it
  --profile <name>         Binary profile: release (default), diag, or tracy
  --log-level=<level>      Set LARP_LOG for this run (off, error, warn, info, debug, trace)
  --gpu <auto|nvidia|amd>  Override GPU vendor detection
  --no-netns               Run in host network namespace instead of unshare --net
  --no-tail                Do not stream play.log to stdout while running
  --print-env              Print resolved environment and command, then exit
  -h, --help               Show this help message
EOF
}

ORIG_ARGS=("$@")
while [[ $# -gt 0 ]]; do
  case "$1" in
    --dry-run)
      DRY_RUN=1
      shift
      ;;
    --setup)
      RUN_SETUP=1
      shift
      ;;
    --rebuild)
      REBUILD=1
      shift
      ;;
    --profile)
      if [[ $# -lt 2 ]]; then
        printf 'error: --profile requires an argument.\n' >&2
        exit 1
      fi
      PROFILE="$2"
      shift 2
      ;;
    --log-level|--log-level=*)
      if [[ "$1" == --log-level ]]; then
        shift
        level="${1-}"
      else
        level="${1#--log-level=}"
      fi
      case "$level" in
        off|error|warn|info|debug|trace) export LARP_LOG="$level" ;;
        *)
          printf 'error: --log-level requires off, error, warn, info, debug, or trace.\n' >&2
          exit 1
          ;;
      esac
      shift
      ;;
    --gpu)
      if [[ $# -lt 2 ]]; then
        printf 'error: --gpu requires auto, nvidia, or amd.\n' >&2
        exit 1
      fi
      export LARP_LINUX_GPU="$2"
      shift 2
      ;;
    --no-netns)
      NO_NETNS=1
      shift
      ;;
    --no-tail)
      NO_TAIL=1
      shift
      ;;
    --print-env)
      PRINT_ENV=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    --)
      shift
      PASS_ARGS+=("$@")
      break
      ;;
    -*)
      PASS_ARGS+=("$1")
      shift
      ;;
    *)
      if [[ -z "$GAME_ARG" ]]; then
        GAME_ARG="$1"
      else
        PASS_ARGS+=("$1")
      fi
      shift
      ;;
  esac
done

case "$PROFILE" in
  release|diag|tracy) ;;
  *)
    printf 'error: invalid profile "%s" (expected release, diag, or tracy).\n' "$PROFILE" >&2
    exit 1
    ;;
esac

if [[ "$RUN_SETUP" -eq 1 && "$PRINT_ENV" -eq 0 ]]; then
  "$SCRIPT_DIR/setup.sh"
fi

if [[ "$PRINT_ENV" -eq 0 ]] && ! command -v umu-run >/dev/null 2>&1; then
  larp_reexec_in_nix "$REPO_ROOT" "$SCRIPT_PATH" "${ORIG_ARGS[@]}" || true
  printf 'error: umu-run is required to launch larp under Proton.\n' >&2
  if [[ -f "$REPO_ROOT/flake.nix" ]]; then
    printf 'Install umu-launcher or run: nix develop "%s"\n' "$REPO_ROOT" >&2
  else
    printf 'Install umu-launcher.\n' >&2
  fi
  exit 1
fi

GAME_INPUT="${GAME_ARG:-${LARP_GAME_EXE:-}}"
if [[ -z "$GAME_INPUT" ]]; then
  printf 'error: no game executable specified.\n' >&2
  printf 'Pass /path/to/game_scarlett_master.exe or set LARP_GAME_EXE in ~/.config/larp/linux.env.\n' >&2
  exit 1
fi

if [[ -d "$GAME_INPUT" ]]; then
  if [[ -f "$GAME_INPUT/game_scarlett_master.exe" ]]; then
    GAME_EXE="$GAME_INPUT/game_scarlett_master.exe"
  elif [[ -f "$GAME_INPUT/game/game_scarlett_master.exe" ]]; then
    GAME_EXE="$GAME_INPUT/game/game_scarlett_master.exe"
  else
    printf 'error: could not find game_scarlett_master.exe inside directory "%s".\n' "$GAME_INPUT" >&2
    exit 1
  fi
else
  GAME_EXE="$GAME_INPUT"
fi

if [[ ! -f "$GAME_EXE" ]]; then
  printf 'error: game executable not found: %s\n' "$GAME_EXE" >&2
  exit 1
fi
GAME_EXE="$(larp_abspath "$GAME_EXE")"
GAME_DIR="$(dirname "$GAME_EXE")"

LARP_EXE="$REPO_ROOT/target/x86_64-pc-windows-msvc/$PROFILE/larp.exe"
BUILD_HINT="$SCRIPT_DIR/build.sh$([[ "$PROFILE" == "release" ]] || printf ' --%s' "$PROFILE")"
if [[ "$REBUILD" -eq 1 && "$PRINT_ENV" -eq 0 ]]; then
  BUILD_ARGS=()
  [[ "$PROFILE" == "release" ]] || BUILD_ARGS+=("--$PROFILE")
  "$SCRIPT_DIR/build.sh" "${BUILD_ARGS[@]}"
fi
if [[ ! -f "$LARP_EXE" && -f "$REPO_ROOT/bin/larp.exe" ]]; then
  # Release package layout: prebuilt binary beside the linux/ folder.
  LARP_EXE="$REPO_ROOT/bin/larp.exe"
fi
if [[ ! -f "$LARP_EXE" ]]; then
  printf 'error: larp.exe not found at %s\n' "$LARP_EXE" >&2
  printf 'Build it first with: %s (or pass --rebuild), or use a release package (bin/larp.exe).\n' "$BUILD_HINT" >&2
  exit 1
fi

# Which build runs. larp.exe carries the commit it was built from, with -dirty after it when
# the source differed from that commit (apps/larp/src/stamp.rs); the launcher reads it out of
# the file and says when larp.exe is not the build of this checkout.
# SOURCE_PATHS is what counts as source, as SOURCE in apps/larp/build.rs.
SOURCE_PATHS=(apps crates shaders Cargo.toml Cargo.lock rust-toolchain.toml .cargo)
EXE_STAMP="$(LC_ALL=C grep -a -o -m 1 'larp-build-stamp:[0-9a-f]\{40\}\(-dirty\)\{0,1\};' -- "$LARP_EXE" 2>/dev/null | head -n 1 || true)"
EXE_STAMP="${EXE_STAMP#larp-build-stamp:}"
EXE_STAMP="${EXE_STAMP%;}"
EXE_COMMIT="${EXE_STAMP%-dirty}"
EXE_BUILD="unknown"
if [[ -n "$EXE_STAMP" ]]; then
  EXE_BUILD="${EXE_COMMIT:0:7}${EXE_STAMP#"$EXE_COMMIT"}"
fi
STALE_WARNING=""
if command -v git >/dev/null 2>&1 \
    && SRC_TOP="$(git -C "$REPO_ROOT" rev-parse --show-toplevel 2>/dev/null)" && [[ "$SRC_TOP" -ef "$REPO_ROOT" ]] \
    && SRC_COMMIT="$(git -C "$REPO_ROOT" rev-parse --verify HEAD 2>/dev/null)"; then
  SRC_CHANGED="$(git -C "$REPO_ROOT" --no-optional-locks status --porcelain --untracked-files=normal -- "${SOURCE_PATHS[@]}" 2>/dev/null | head -n 1 || true)"
  STALE=""
  STALE_ADVICE="Run $BUILD_HINT, or pass --rebuild, to build this checkout"
  if [[ -z "$EXE_STAMP" ]]; then
    STALE="does not say which commit it was built from, so it may not be a build of this checkout (at ${SRC_COMMIT:0:7})"
  elif [[ "$EXE_COMMIT" != "$SRC_COMMIT" ]]; then
    APART=""
    if git -C "$REPO_ROOT" merge-base --is-ancestor "$EXE_COMMIT" "$SRC_COMMIT" 2>/dev/null; then
      APART=", $(git -C "$REPO_ROOT" rev-list --count "$EXE_COMMIT..$SRC_COMMIT") commits later"
    elif git -C "$REPO_ROOT" merge-base --is-ancestor "$SRC_COMMIT" "$EXE_COMMIT" 2>/dev/null; then
      APART=", $(git -C "$REPO_ROOT" rev-list --count "$SRC_COMMIT..$EXE_COMMIT") commits earlier"
      STALE_ADVICE="larp.exe is the newer of the two; a rebuild would go back to this checkout's source"
    fi
    STALE="was built from commit ${EXE_COMMIT:0:7}, and this checkout is at ${SRC_COMMIT:0:7}$APART"
  elif [[ "$EXE_STAMP" == "$EXE_COMMIT" && -n "$SRC_CHANGED" ]]; then
    STALE="was built from commit ${EXE_COMMIT:0:7} as committed, and this checkout has uncommitted source changes"
  elif [[ "$EXE_STAMP" != "$EXE_COMMIT" && -z "$SRC_CHANGED" ]]; then
    STALE="was built with uncommitted changes that this checkout (at ${SRC_COMMIT:0:7}) does not have"
  fi
  if [[ -n "$STALE" ]]; then
    STALE_WARNING="warning: $LARP_EXE $STALE. $STALE_ADVICE."
    printf '%s\n' "$STALE_WARNING" >&2
  fi
fi

PROTON_DIR="$(larp_find_proton || true)"
if [[ -z "$PROTON_DIR" ]]; then
  printf 'error: no Steam Proton installation found. Set PROTONPATH=/path/to/proton.\n' >&2
  exit 1
fi

# Capture launcher-local paths before sanitizing LARP_* variables for larp.exe.
LOCAL_DATA_DIR="$LARP_LINUX_DATA"
LOCAL_CACHE_DIR="$LARP_LINUX_CACHE"
LOCAL_DLSS_DIR="$LARP_LINUX_DLSS_DIR"
LOCAL_LOG_CFG="$LARP_LINUX_LOG"
# The patched vkd3d-proton for AMD: LARP_VKD3D_PROTON_DIR, else a build of your own in
# $LOCAL_DATA_DIR/vkd3d-proton, else the one shipped in linux/vkd3d-proton.
if [[ -n "${LARP_VKD3D_PROTON_DIR:-}" ]]; then
  LOCAL_VKD3D_CUSTOM_DIR="$LARP_VKD3D_PROTON_DIR"
elif [[ -e "$LOCAL_DATA_DIR/vkd3d-proton/d3d12.dll" || -e "$LOCAL_DATA_DIR/vkd3d-proton/d3d12core.dll" ]]; then
  LOCAL_VKD3D_CUSTOM_DIR="$LOCAL_DATA_DIR/vkd3d-proton"
else
  LOCAL_VKD3D_CUSTOM_DIR="$SCRIPT_DIR/vkd3d-proton"
fi
SYS32="$(larp_wine_system32_dir)"

if [[ ! -f "$WINEPREFIX/pfx/system.reg" ]]; then
  printf 'warning: Proton prefix %s is not initialized yet; run %s/setup.sh first for best results.\n' "$WINEPREFIX" "$SCRIPT_DIR" >&2
elif larp_has_old_d3dcompiler; then
  printf 'warning: d3dcompiler_47.dll is an outdated 2013 version; run %s/setup.sh to update it for host ray tracing.\n' "$SCRIPT_DIR" >&2
elif ! larp_has_native_d3dcompiler; then
  printf 'warning: native d3dcompiler_47.dll is not installed in %s; host ray tracing will stay disabled until %s/setup.sh runs.\n' "$SYS32" "$SCRIPT_DIR" >&2
fi

GPU_VENDOR="$(larp_detect_gpu)"
export PROTONPATH="$PROTON_DIR"
# Proton's steam.exe starts the launch batch (cmd.exe) in a new console, which Wine shows as
# a window for the whole run. larp.exe writes to the log, never to that console, so Proton
# starts the batch hidden; windows it opens (the game's) still show. Set it to 0 to see it.
export PROTON_HIDE_PROCESS_WINDOW="${PROTON_HIDE_PROCESS_WINDOW-1}"

# Steam exports its own WINEDLLOVERRIDES (e.g. dxgi=n) into a non-Steam shortcut. Proton
# appends its own entries, and Wine takes the last entry for a DLL, but Proton reads an
# inherited dxgi=b as a request for Wine's builtin dxgi.dll and drops its own. Inherited
# entries for these DLLs are dropped, so Proton's defaults and the two below apply; the
# rest are kept.
larp_dll_overrides() {
  local own='dxgi=n,b;d3dcompiler_47=n,b'
  local kept="" entry suffix name joined entries=() names=() rest=()
  # Arrays, not unquoted expansions: Wine takes entries such as '*dxgi=n', which the shell
  # would otherwise match against file names.
  IFS=';' read -r -a entries <<< "${1:-}"
  for entry in ${entries[@]+"${entries[@]}"}; do
    suffix=""
    [[ "$entry" == *=* ]] && suffix="=${entry#*=}"
    # One entry can name several DLLs: d3d11,dxgi=n.
    IFS=',' read -r -a names <<< "${entry%%=*}"
    rest=()
    for name in ${names[@]+"${names[@]}"}; do
      case "$name" in
        d3d12|d3d12core|dxgi|d3d11|d3dcompiler_47|'') ;;
        *) rest+=("$name") ;;
      esac
    done
    if [[ ${#rest[@]} -gt 0 ]]; then
      joined="$(IFS=','; printf '%s' "${rest[*]}")"
      kept="${kept:+$kept;}$joined$suffix"
    fi
  done
  printf '%s\n' "${kept:+$kept;}$own"
}

WINEDLLOVERRIDES="$(larp_dll_overrides "${WINEDLLOVERRIDES:-}")"
export WINEDLLOVERRIDES

# Started from a Steam shortcut, Steam adds its Fossilize capture layer and points Mesa's
# shader cache at its own directory and size. The layer records each of the ~83,600
# pipelines larp.exe recreates on every start, a dump nothing here reads, and costs CPU per
# pipeline: it is always off. Steam's cache variables are dropped unless
# LARP_KEEP_STEAM_MESA_CACHE=1 keeps them. Steam's own variables show that Steam started
# the launcher; cache variables set for a start from a terminal or in linux.env are the user's and stay.
FROM_STEAM=0
if [[ -n "${SteamGameId:-}${SteamAppId:-}${SteamEnv:-}${ENABLE_VK_LAYER_VALVE_steam_fossilize_1:-}" ]] \
  || compgen -v STEAM_FOSSILIZE_ >/dev/null; then
  FROM_STEAM=1
fi
export DISABLE_VK_LAYER_VALVE_steam_fossilize_1=1
while IFS= read -r fossilize_var; do
  unset "$fossilize_var"
done < <(compgen -v STEAM_FOSSILIZE_ || true)
if [[ "$FROM_STEAM" -eq 1 && "${LARP_KEEP_STEAM_MESA_CACHE:-0}" != "1" ]]; then
  # A value linux.env set is the user's, not Steam's.
  if [[ "${MESA_SHADER_CACHE_DIR-}" == "$CALLER_MESA_DIR" ]]; then
    unset MESA_SHADER_CACHE_DIR
  fi
  if [[ "${MESA_SHADER_CACHE_MAX_SIZE-}" == "$CALLER_MESA_MAX" ]]; then
    unset MESA_SHADER_CACHE_MAX_SIZE
  fi
fi
export MESA_SHADER_CACHE_DIR="${MESA_SHADER_CACHE_DIR:-$LOCAL_CACHE_DIR/mesa}"

# Map short aliases (matching larp-linux) when LARP_* counterparts are unset.
map_short_alias() {
  local short_name="$1" larp_name="$2"
  if [[ -z "${!larp_name+x}" && -n "${!short_name+x}" ]]; then
    export "$larp_name=${!short_name}"
  fi
}

map_short_alias SONY_PAD LARP_SONY_PAD
map_short_alias DUALSENSE_RUMBLE LARP_DUALSENSE_RUMBLE
map_short_alias RUMBLE_GAIN LARP_RUMBLE_GAIN
map_short_alias HAPTICS_GAIN_DB LARP_HAPTICS_GAIN_DB
map_short_alias HAPTICS_LOG LARP_HAPTICS_LOG
map_short_alias SPEAKER LARP_SPEAKER
map_short_alias SPEAKER_GAIN_DB LARP_SPEAKER_GAIN_DB
map_short_alias SPEAKER_SCANNER LARP_SPEAKER_SCANNER
map_short_alias PAD_EFFECTS_LOG LARP_PAD_EFFECTS_LOG
map_short_alias DUALSENSE_ICONS LARP_DUALSENSE_ICONS
map_short_alias DUALSENSE_ICONS_PATH LARP_DUALSENSE_ICONS_PATH
map_short_alias PHONE_PHOTO_BACK LARP_PHONE_PHOTO_BACK
map_short_alias FRAME_RATE LARP_FRAME_RATE
map_short_alias SHADER_OPT LARP_SHADER_OPT
map_short_alias MESH_EDGE_FLAGS LARP_MESH_EDGE_FLAGS
map_short_alias TRANSFER_STATS LARP_TRANSFER_STATS
map_short_alias CACHE_GC LARP_CACHE_GC

export LARP_CACHE_DIR="${LARP_CACHE_DIR:-$(larp_to_wine_path "$LOCAL_CACHE_DIR")}"
export LARP_DATA_DIR="${LARP_DATA_DIR:-$(larp_to_wine_path "$LOCAL_DATA_DIR/data")}"

SHADER_REPLACE_DIR="$REPO_ROOT/target/shader-replace"
if [[ ! -d "$SHADER_REPLACE_DIR" && -d "$REPO_ROOT/bin/shader-replace" ]]; then
  # Release package layout.
  SHADER_REPLACE_DIR="$REPO_ROOT/bin/shader-replace"
fi
if [[ -d "$SHADER_REPLACE_DIR" && -z "${LARP_SHADER_REPLACE:-}" ]]; then
  export LARP_SHADER_REPLACE
  LARP_SHADER_REPLACE="$(larp_to_wine_path "$SHADER_REPLACE_DIR")"
fi

extra_pv_paths=()
larp_prepare_wine_path_var() {
  local var_name="$1" kind="$2"
  local val="${!var_name:-}" host_path=""
  [[ -n "$val" ]] || return 1
  if [[ "$val" == [Zz]:* ]]; then
    host_path="${val#[Zz]:}"
    host_path="${host_path//\\//}"
    if [[ "$kind" == "dir" && -d "$host_path" ]]; then
      extra_pv_paths+=("$host_path")
    elif [[ "$kind" == "file" && -f "$host_path" ]]; then
      extra_pv_paths+=("$(dirname "$(larp_abspath "$host_path")")")
    fi
    return 0
  elif [[ "$val" == [A-Za-z]:* ]]; then
    return 0
  fi
  if [[ "$kind" == "dir" && -d "$val" ]]; then
    extra_pv_paths+=("$val")
    printf -v "$var_name" '%s' "$(larp_to_wine_path "$val")"
    export "${var_name?}"
    return 0
  elif [[ "$kind" == "file" && -f "$val" ]]; then
    extra_pv_paths+=("$(dirname "$(larp_abspath "$val")")")
    printf -v "$var_name" '%s' "$(larp_to_wine_path "$val")"
    export "${var_name?}"
    return 0
  fi
  printf 'warning: %s="%s" does not exist; ignoring.\n' "$var_name" "$val" >&2
  unset "$var_name"
  return 1
}

if [[ -n "${LARP_DUALSENSE_ICONS_PATH:-}" ]]; then
  larp_prepare_wine_path_var LARP_DUALSENSE_ICONS_PATH dir || true
elif [[ -d "$LOCAL_DATA_DIR/data/dualsense-icons" ]]; then
  LARP_DUALSENSE_ICONS_PATH="$(larp_to_wine_path "$LOCAL_DATA_DIR/data/dualsense-icons")"
  export LARP_DUALSENSE_ICONS_PATH
fi

# FSR and Streamline as linux/setup.sh installs them, unless the caller named other folders.
if [[ -z "${LARP_FSR_PATH:-}" && -f "${LARP_LINUX_FSR_DIR:-$LOCAL_DATA_DIR/fsr}/amd_fidelityfx_loader_dx12.dll" ]]; then
  export LARP_FSR_PATH="${LARP_LINUX_FSR_DIR:-$LOCAL_DATA_DIR/fsr}"
elif [[ -z "${LARP_FSR_PATH:-}" && -f "$REPO_ROOT/bin/fsr/amd_fidelityfx_loader_dx12.dll" ]]; then
  # Release package: the DLLs it ships.
  export LARP_FSR_PATH="$REPO_ROOT/bin/fsr"
fi
if [[ -z "${LARP_STREAMLINE_DIR:-}" && -f "$LOCAL_DATA_DIR/streamline/sl.interposer.dll" ]]; then
  export LARP_STREAMLINE_DIR="$LOCAL_DATA_DIR/streamline"
fi

# larp.exe reads these as Windows paths.
larp_prepare_wine_path_var LARP_FSR_PATH dir || true
larp_prepare_wine_path_var LARP_CONTROLS_INI file || true
larp_prepare_wine_path_var LARP_SDL_PATH dir || true
larp_prepare_wine_path_var LARP_DITTOSR_PATH dir || true
larp_prepare_wine_path_var LARP_STREAMLINE_DIR dir || true
# larp.exe makes this folder itself, but Pressure Vessel exposes only folders that exist.
if [[ -n "${LARP_PIPELINE_CACHE_DIR:-}" && "$LARP_PIPELINE_CACHE_DIR" != [A-Za-z]:* ]]; then
  mkdir -p -- "$LARP_PIPELINE_CACHE_DIR" || true
fi
larp_prepare_wine_path_var LARP_PIPELINE_CACHE_DIR dir || true

dlss_symlinks=()
# Which vkd3d-proton goes into the prefix; the log records it. Only the patched build
# (patches/vkd3d-proton-wave32.patch) reads VKD3D_FORCE_WAVE32.
VKD3D_PROTON_USED="Proton's own"
VKD3D_PROTON_WARNING=""
VKD3D_PATCHED_DIR=""
# Prepares the custom vkd3d-proton in LOCAL_VKD3D_CUSTOM_DIR for installation inside the batch
# launch after Proton's prefix setup; fails when only one of the two DLLs is present.
larp_use_custom_vkd3d() {
  local vkd_dir vkd_dll
  vkd_dir="$(larp_abspath "$LOCAL_VKD3D_CUSTOM_DIR")"
  if [[ -f "$vkd_dir/d3d12.dll" && -f "$vkd_dir/d3d12core.dll" ]]; then
    for vkd_dll in d3d12.dll d3d12core.dll; do
      if ! larp_is_pe64 "$vkd_dir/$vkd_dll"; then
        printf 'error: %s/%s is not a 64-bit Windows PE DLL.\n' "$vkd_dir" "$vkd_dll" >&2
        exit 1
      fi
      if larp_is_wine_builtin "$vkd_dir/$vkd_dll"; then
        printf "error: %s/%s is Wine's builtin DLL, not vkd3d-proton.\n" "$vkd_dir" "$vkd_dll" >&2
        exit 1
      fi
    done
    extra_pv_paths+=("$vkd_dir")
    # larp_dll_overrides dropped any inherited d3d12 and d3d12core entries.
    export WINEDLLOVERRIDES="d3d12=n,b;d3d12core=n,b;$WINEDLLOVERRIDES"
    VKD3D_PROTON_USED="patched ($vkd_dir), installed after Proton's prefix setup"
    VKD3D_PATCHED_DIR="$vkd_dir"
  elif [[ -f "$vkd_dir/d3d12.dll" || -f "$vkd_dir/d3d12core.dll" ]]; then
    printf 'error: incomplete %s (need both 64-bit d3d12.dll and d3d12core.dll).\n' "$vkd_dir" >&2
    exit 1
  else
    return 1
  fi
}

case "$GPU_VENDOR" in
  nvidia)
    # A vkd3d-proton of your own only when LARP_VKD3D_PROTON_DIR names it: the shipped one is AMD's.
    if [[ -n "${LARP_VKD3D_PROTON_DIR:-}" ]] && ! larp_use_custom_vkd3d; then
      printf 'error: LARP_VKD3D_PROTON_DIR=%s has no d3d12.dll and d3d12core.dll.\n' "$LARP_VKD3D_PROTON_DIR" >&2
      exit 1
    fi
    export __GL_SHADER_DISK_CACHE_PATH="${__GL_SHADER_DISK_CACHE_PATH:-$LOCAL_CACHE_DIR/gl-shader-cache}"

    if [[ -e "$LOCAL_DLSS_DIR/nvngx_dlss.dll" ]]; then
      export LARP_DLSS_PATH="${LARP_DLSS_PATH:-$(larp_to_wine_path "$LOCAL_DLSS_DIR")}"
      dlss_symlinks+=("$LOCAL_DLSS_DIR/nvngx_dlss.dll")
      if [[ -e "$LOCAL_DLSS_DIR/nvngx_dlssg.dll" ]]; then
        dlss_symlinks+=("$LOCAL_DLSS_DIR/nvngx_dlssg.dll")
      fi
      if [[ -e "$LOCAL_DLSS_DIR/nvngx_dlssd.dll" ]]; then
        dlss_symlinks+=("$LOCAL_DLSS_DIR/nvngx_dlssd.dll")
      fi
    fi
    ;;
  amd)
    # The glass prepass is left out for AMD's Windows compiler (amdxc64), which
    # RADV is not: keep it.
    export LARP_AMD_GLASS_PREPASS="${LARP_AMD_GLASS_PREPASS:-1}"
    # FSR 4 in place of FSR 3.1, when this Proton can (larp_proton_has_fsr4).
    if larp_proton_has_fsr4 "$PROTON_DIR"; then
      export PROTON_FSR4_UPGRADE="${PROTON_FSR4_UPGRADE:-1}"
    fi
    if [[ "${LARP_RADV_TRANSFER_QUEUE:-0}" == "1" ]]; then
      case ",${RADV_EXPERIMENTAL:-}," in
        *,transfer_queue,*) ;;
        ,,) export RADV_EXPERIMENTAL="transfer_queue" ;;
        *) export RADV_EXPERIMENTAL="${RADV_EXPERIMENTAL},transfer_queue" ;;
      esac
    fi
    if ! larp_use_custom_vkd3d; then
      VKD3D_PROTON_WARNING="warning: no patched vkd3d-proton in $LOCAL_VKD3D_CUSTOM_DIR. On an AMD GPU, Proton's own build leaves VKD3D_FORCE_WAVE32 without effect and character faces broken, and larp is not tested with it. Build vkd3d-proton with the patches in patches/ and put its d3d12.dll and d3d12core.dll there (see docs/linux/gpu.md)."
      printf '%s\n' "$VKD3D_PROTON_WARNING" >&2
    fi

    if [[ "$PRINT_ENV" -eq 0 && -d "$SYS32" ]]; then
      for fsr4_cand in "$LOCAL_DATA_DIR/fsr4/amdxcffx64.dll" "$LOCAL_DATA_DIR/fsr/amdxcffx64.dll"; do
        if larp_is_pe64 "$fsr4_cand"; then
          larp_install_if_changed "$fsr4_cand" "$SYS32/amdxcffx64.dll"
          break
        fi
      done
    fi
    ;;
esac

# Network isolation prevents outbound crash uploads (such as Backtrace) without blocking
# X11 or host audio. Note: umu-run rejects UID 0, so map the current user explicitly.
NETNS_CMD=()
NETNS_MODE="host"
if [[ "$NO_NETNS" == "1" ]]; then
  NETNS_MODE="host (LARP_NO_NETNS=1)"
elif command -v unshare >/dev/null 2>&1; then
  if unshare --user --map-current-user --net true 2>/dev/null; then
    NETNS_CMD=(unshare --user --map-current-user --net)
    NETNS_MODE="isolated"
  elif unshare --user --map-user="$(id -u)" --map-group="$(id -g)" --net true 2>/dev/null; then
    NETNS_CMD=(unshare --user --map-user="$(id -u)" --map-group="$(id -g)" --net)
    NETNS_MODE="isolated"
  else
    NETNS_MODE="host (unshare unavailable)"
  fi
else
  NETNS_MODE="host (unshare missing)"
fi

if [[ "$NETNS_MODE" == "isolated" ]]; then
  if [[ "${SDL_JOYSTICK_DISABLE_UDEV:-1}" != "0" ]]; then
    export SDL_JOYSTICK_DISABLE_UDEV=1
  else
    unset SDL_JOYSTICK_DISABLE_UDEV
  fi
fi

# Strip launcher-only and unrecognized LARP_* variables before invoking Wine / larp.exe.
declare -A LARP_LAUNCHER_VARS=(
  [LARP_DLSS_SOURCE_DIR]=1
  [LARP_DRM_SYSFS]=1
  [LARP_GAME_DIR]=1
  [LARP_GAME_EXE]=1
  [LARP_HOME]=1
  [LARP_IN_NIX_SHELL]=1
  [LARP_KEEP_STEAM_MESA_CACHE]=1
  [LARP_LINUX_CACHE]=1
  [LARP_LINUX_CONFIG]=1
  [LARP_LINUX_DATA]=1
  [LARP_LINUX_DLSS_DIR]=1
  [LARP_LINUX_FSR_DIR]=1
  [LARP_LINUX_GPU]=1
  [LARP_LINUX_INHIBIT_IDLE]=1
  [LARP_LINUX_LOG]=1
  [LARP_NO_NETNS]=1
  [LARP_NO_NIX_AUTO]=1
  [LARP_RADV_TRANSFER_QUEUE]=1
  [LARP_SYSTEM_COMPAT_TOOLS]=1
  [LARP_VKD3D_PROTON_DIR]=1
  [LARP_VULKAN_ICD_DIRS]=1
  [LARP_WIN11]=1
)

declare -A LARP_RUNTIME_ALLOWLIST=(
  [LARP_ADS_SENS]=1
  [LARP_AFTERMATH]=1
  [LARP_AFTERMATH_PATH]=1
  [LARP_AGILITY]=1
  [LARP_ALIAS_POOL_DUMP]=1
  [LARP_ALIAS_SHARE]=1
  [LARP_ALLOW_NO_RT]=1
  [LARP_AMD_GLASS_PREPASS]=1
  [LARP_APU_KEEP]=1
  [LARP_ASK_WHY]=1
  [LARP_AUDIO_LOCK]=1
  [LARP_BCPACK_OLD_BC7]=1
  [LARP_BORDERLESS_COMPOSED]=1
  [LARP_BORDERLESS_EXACT]=1
  [LARP_BVH_SAME_PAGE]=1
  [LARP_BVH_VEC16]=1
  [LARP_BYTE_VIEWS]=1
  [LARP_CACHE_DIR]=1
  [LARP_CACHE_GC]=1
  [LARP_CAPTURE]=1
  [LARP_CAPTURE_FRAMES]=1
  [LARP_CAPTURE_WORLD]=1
  [LARP_CAPTURE_WORLD_EVERY]=1
  [LARP_CARD_TIMES]=1
  [LARP_COLOR_CONTRAST]=1
  [LARP_COLOR_PRESET]=1
  [LARP_COLOR_SATURATION]=1
  [LARP_COLOR_TEMP]=1
  [LARP_COLOR_TINT]=1
  [LARP_CONTROLS]=1
  [LARP_CONTROLS_INI]=1
  [LARP_COPY_MEMO]=1
  [LARP_CORES]=1
  [LARP_CVV]=1
  [LARP_D3D12_DEBUG]=1
  [LARP_D3D12_DRED]=1
  [LARP_D3D12_GBV]=1
  [LARP_DARK_TITLE]=1
  [LARP_DATA_DIR]=1
  [LARP_DENORMALS]=1
  [LARP_DESCRIPTOR_STRIPES]=1
  [LARP_DISPLAY_MODE]=1
  [LARP_DISPLAY_REFRESH]=1
  [LARP_DITTOSR_PATH]=1
  [LARP_DLSS_JITTER]=1
  [LARP_DLSS_LOG]=1
  [LARP_DLSS_PATH]=1
  [LARP_DLSS_PRESET]=1
  [LARP_DSP_REVERB]=1
  [LARP_DSTORAGE_CACHE_CHECK]=1
  [LARP_DSTORAGE_CACHE_GB]=1
  [LARP_DSTORAGE_STAGING_MB]=1
  [LARP_DSTORAGE_WORKERS]=1
  [LARP_DS_HAPTICS]=1
  [LARP_DS_LIGHTBAR]=1
  [LARP_DS_TOUCHPAD]=1
  [LARP_DS_TRIGGERS]=1
  [LARP_DS_TRIGGER_RUMBLE]=1
  [LARP_DS_TRIGGER_STRENGTH]=1
  [LARP_DUALSENSE]=1
  [LARP_DUALSENSE_ICONS]=1
  [LARP_DUALSENSE_ICONS_PATH]=1
  [LARP_DUALSENSE_RUMBLE]=1
  [LARP_DUMP_DRAW_BYTES]=1
  [LARP_DUMP_TARGETS]=1
  [LARP_DXIL]=1
  [LARP_EMIT_DUMP]=1
  [LARP_EXPERIMENTAL_VIRTUAL_HUD]=1
  [LARP_EXPOSURE]=1
  [LARP_F16_NATIVE]=1
  [LARP_FAST_HEAP_TABLES]=1
  [LARP_FG_BACKEND]=1
  [LARP_FG_HUDLESS]=1
  [LARP_FG_MIDFRAME]=1
  [LARP_FG_PACE_MADE]=1
  [LARP_FIRST_PERSON]=1
  [LARP_FLIGHT_MOUSE]=1
  [LARP_FRAME_GENERATION]=1
  [LARP_FRAME_GENERATOR]=1
  [LARP_FRAME_RATE]=1
  [LARP_FSR_AUTO_EXPOSURE]=1
  [LARP_FSR_FG_VERSION]=1
  [LARP_FSR_PATH]=1
  [LARP_FSR_PRE_EXPOSURE]=1
  [LARP_GPU_TIMING]=1
  [LARP_GUARD_HOT]=1
  [LARP_HAPTICS_GAIN_DB]=1
  [LARP_HAPTICS_LOG]=1
  [LARP_HDR]=1
  [LARP_HDR_MAX_NITS]=1
  [LARP_HDR_PAPER_WHITE]=1
  [LARP_HEAP_CHECK]=1
  [LARP_HEAP_COALESCE]=1
  [LARP_HELPER_PRIORITY]=1
  [LARP_HOST_FLOAT]=1
  [LARP_HOST_MAX_WAVE]=1
  [LARP_HOST_NAME]=1
  [LARP_HOST_NVIDIA]=1
  [LARP_HOST_RAM_FLOOR_MB]=1
  [LARP_HUD_PLACEMENT]=1
  [LARP_HUD_SCALE]=1
  [LARP_IME_DETACH]=1
  [LARP_INPUT_SCRIPT]=1
  [LARP_KEEP_DRAWN_PIPELINES]=1
  [LARP_KEEP_GRAPHICS_PIPELINES]=1
  [LARP_KEEP_WORLD_LOAD]=1
  [LARP_KEPT_CHECK]=1
  [LARP_KEPT_MIPS_MB]=1
  [LARP_KEYBOARD_DRIVING]=1
  [LARP_LANGUAGE]=1
  [LARP_LEAVE_OUT]=1
  [LARP_LMB_MELEE]=1
  [LARP_LOG]=1
  [LARP_LOOP_REPORT]=1
  [LARP_MAP_DRAG_INVERT]=1
  [LARP_MAP_DRAG_SENS]=1
  [LARP_MAP_MOUSE]=1
  [LARP_MAP_WHEEL_INVERT]=1
  [LARP_MEMORY_FAST_FAULT]=1
  [LARP_MEMORY_ORPHANS]=1
  [LARP_MESH_EDGE_FLAGS]=1
  [LARP_MFG_UNLOCKER]=1
  [LARP_MFG_UNLOCKER_DLL]=1
  [LARP_MOUSE_CAMERA]=1
  [LARP_MOUSE_CAMERA_SENS]=1
  [LARP_MOUSE_INVERT_Y]=1
  [LARP_MOUSE_SENS]=1
  [LARP_MVFG_OFF]=1
  [LARP_NAME_OBJECTS]=1
  [LARP_NATIVE_OUTPUT]=1
  [LARP_NATIVE_SIZE]=1
  [LARP_NO_ADVISOR]=1
  [LARP_NO_AIM_VIGNETTE]=1
  [LARP_NO_DOF]=1
  [LARP_NO_LENS_FLARE]=1
  [LARP_NO_MODS]=1
  [LARP_NO_SCREEN_GRADIENT]=1
  [LARP_NO_SCREEN_OVERLAY]=1
  [LARP_NOTE_BUFFERS]=1
  [LARP_NO_TEARING]=1
  [LARP_NO_VIGNETTE]=1
  [LARP_NVIDIA_SHADOW_REPLACE]=1
  [LARP_NV_FAST_FLOAT]=1
  [LARP_ONE_QUEUE]=1
  [LARP_OPT_CFG_MERGE]=1
  [LARP_OPT_COPY_BATCH]=1
  [LARP_OPT_FENCE_WAIT]=1
  [LARP_OPT_LIST_REUSE]=1
  [LARP_OPT_RELEASE_HELD]=1
  [LARP_OPT_VIEW_MIRROR]=1
  [LARP_OWNERLESS_VIEWS]=1
  [LARP_PACK_COPIES]=1
  [LARP_PAD_EFFECTS_LOG]=1
  [LARP_PANEL_COLOR]=1
  [LARP_PANEL_CORNER]=1
  [LARP_PANEL_OPACITY]=1
  [LARP_PANEL_SCALE]=1
  [LARP_PANEL_SMALL_DETAIL]=1
  [LARP_PATCH_INSERTQ]=1
  [LARP_PATCH_WAITS]=1
  [LARP_PATCH_ZEN2]=1
  [LARP_PERF_OVERLAY]=1
  [LARP_PHONE_PHOTO_BACK]=1
  [LARP_PIPELINE_BLOBS]=1
  [LARP_PIPELINE_BLOBS_MEMORY_MB]=1
  [LARP_PIPELINE_CACHE_DIR]=1
  [LARP_PIPELINE_HOLD_PRIORITY]=1
  [LARP_PIPELINE_WAIT_MS]=1
  [LARP_PIX]=1
  [LARP_PIX_MARKERS]=1
  [LARP_PRELOAD]=1
  [LARP_PRELOAD_CPU]=1
  [LARP_PRELOAD_FLUSH_S]=1
  [LARP_PRELOAD_THREADS]=1
  [LARP_PROMPTS]=1
  [LARP_QUAD_PREWARM]=1
  [LARP_QUAD_VARIANT_WAIT]=1
  [LARP_RECORD]=1
  [LARP_RECORD_BACKLOG_MB]=1
  [LARP_RECORD_CHUNK_MB]=1
  [LARP_RECORD_CONSTANTS]=1
  [LARP_RECORD_COPIES]=1
  [LARP_RECORD_CROP]=1
  [LARP_RECORD_DEPTH]=1
  [LARP_RECORD_FIRST]=1
  [LARP_RECORD_FLASH]=1
  [LARP_RECORD_POOL_MB]=1
  [LARP_RECORD_RING_MB]=1
  [LARP_RECORD_TOGGLE_GB]=1
  [LARP_REFLEX]=1
  [LARP_REFLEX_SLEEP]=1
  [LARP_RESIDENCY_ALIAS_POOL]=1
  [LARP_RESIDENCY_PRIORITY]=1
  [LARP_RESOLUTION]=1
  [LARP_ROOT_CONSTANTS_FIRST]=1
  [LARP_ROOT_DENY_UNUSED]=1
  [LARP_RUMBLE_GAIN]=1
  [LARP_RT_FAST_BUILD]=1
  [LARP_RT_POSITIONS_MB]=1
  [LARP_RT_WHOLE]=1
  [LARP_SDL_PATH]=1
  [LARP_SESSION_WATCH]=1
  [LARP_SHADER_LOOP_LIMIT]=1
  [LARP_SHADER_NAMES]=1
  [LARP_SHADER_OPT]=1
  [LARP_SHADER_REPLACE]=1
  [LARP_SHADER_SAVE]=1
  [LARP_SHADER_SAVE_ONLY]=1
  [LARP_SHARPENING]=1
  [LARP_SKIP_BINK]=1
  [LARP_SKIP_INTRO]=1
  [LARP_SKIP_PIPELINES]=1
  [LARP_SLFG_NO_CAMERA]=1
  [LARP_SL_BUFFERS]=1
  [LARP_SONY_PAD]=1
  [LARP_SPEAKER]=1
  [LARP_SPEAKER_GAIN_DB]=1
  [LARP_SPEAKER_SCANNER]=1
  [LARP_STACKS]=1
  [LARP_STACKS_AT_KILL]=1
  [LARP_STALL_S]=1
  [LARP_STICK_DRAG_RANGE]=1
  [LARP_STREAMED_FINAL_CHECK]=1
  [LARP_STREAMLINE_DIR]=1
  [LARP_STREAMLINE_LOG]=1
  [LARP_STREAMLINE_VERIFY]=1
  [LARP_STRETCH]=1
  [LARP_SUBRENDER_WORKERS]=1
  [LARP_TEXTURE_AT_CACHE]=1
  [LARP_TEXTURE_DETAIL]=1
  [LARP_TITLE_MEMORY]=1
  [LARP_TITLE_PRIORITIES]=1
  [LARP_TITLE_WATCHDOG]=1
  [LARP_TRACY_FINE]=1
  [LARP_TRACY_WAIT]=1
  [LARP_TRAINER]=1
  [LARP_TRANSFER_STATS]=1
  [LARP_UPSCALER]=1
  [LARP_UPSCALER_SCALE]=1
  [LARP_VEHICLE_AUTO_CENTER]=1
  [LARP_VIEW_LIMIT]=1
  [LARP_VOICE_LOG]=1
  [LARP_WAIT_SPIN_US]=1
  [LARP_WALK_KEY]=1
  [LARP_WALK_SCALE]=1
  [LARP_WARM_MANIFEST]=1
  [LARP_WARP]=1
  [LARP_WATCH_PICKS]=1
  [LARP_WC_KEEP]=1
  [LARP_WC_KEEP_MB]=1
  [LARP_WCHEAP_FINAL_CHECK]=1
  [LARP_WEATHER_FIX]=1
  [LARP_WHEEL_RADIAL_PANELS]=1
  [LARP_WHEEL_SCROLL_INVERT]=1
  [LARP_WHEEL_SENS]=1
  [LARP_WINE_NO_SPARSE]=1
  [LARP_WORKER_STACK_MB]=1
  [LARP_WRITERS]=1
  [LARP_XMA_DUMP]=1
  [LARP_XMA_PRIORITY]=1
  [LARP_XMA_REFERENCE]=1
  [LARP_XMA_STREAMS]=1
  [LARP_XMEM_BOUNDS]=1
)

# Internal relaunch handle for lifecycle::wait_for_previous; never inherit across fresh launches.
unset LARP_RELAUNCHED_FROM

while IFS= read -r larp_var; do
  [[ -n "$larp_var" ]] || continue
  if [[ -n "${LARP_LAUNCHER_VARS[$larp_var]:-}" ]]; then
    # Kept for the launcher itself (larp_inhibit_idle_start, the Windows 11
    # setting), but not passed to Wine.
    export -n "${larp_var:?}"
  elif [[ -z "${LARP_RUNTIME_ALLOWLIST[$larp_var]:-}" ]]; then
    printf 'warning: ignoring unrecognized LARP_* variable: %s\n' "$larp_var" >&2
    unset "$larp_var"
  fi
done < <(compgen -e LARP_ || true)

PV_RW="$(larp_collect_pv_paths \
  "$REPO_ROOT" \
  "$GAME_DIR" \
  "$LOCAL_DATA_DIR" \
  "$LOCAL_CACHE_DIR" \
  "$WINEPREFIX" \
  "$LOCAL_DLSS_DIR" \
  ${dlss_symlinks[@]+"${dlss_symlinks[@]}"} \
  ${extra_pv_paths[@]+"${extra_pv_paths[@]}"})"
if [[ -n "$PV_RW" ]]; then
  export PRESSURE_VESSEL_FILESYSTEMS_RW="$PV_RW"
fi

LARP_EXE_WIN="$(larp_to_wine_path "$LARP_EXE")"
GAME_EXE_WIN="$(larp_to_wine_path "$GAME_EXE")"

STAMP="$(date +%Y%m%d-%H%M%S)"
if [[ "$LOCAL_LOG_CFG" == "$LOCAL_DATA_DIR/play.log" ]]; then
  ACTUAL_LOG="$LOCAL_DATA_DIR/logs/play-$STAMP.log"
else
  ACTUAL_LOG="$LOCAL_LOG_CFG"
fi
LOG_WIN="$(larp_to_wine_path "$ACTUAL_LOG")"

RUN_ARGS=("run" "$GAME_EXE_WIN")
if [[ "$DRY_RUN" -eq 0 ]]; then
  RUN_ARGS+=("--execute")
fi
RUN_ARGS+=("${PASS_ARGS[@]}")

if [[ "$PRINT_ENV" -eq 1 ]]; then
  cat <<EOF
GPU vendor:                   $GPU_VENDOR
NETNS_MODE:                   $NETNS_MODE
SDL_JOYSTICK_DISABLE_UDEV:    ${SDL_JOYSTICK_DISABLE_UDEV:-}
GLIBC_TUNABLES:               ${GLIBC_TUNABLES-}
DISABLE_LSFGVK:               ${DISABLE_LSFGVK-}
VKD3D_CONFIG:                 ${VKD3D_CONFIG:-}
VKD3D_FORCE_WAVE32:           ${VKD3D_FORCE_WAVE32:-}
MESA_SHADER_CACHE_DIR:        $MESA_SHADER_CACHE_DIR
MESA_SHADER_CACHE_MAX_SIZE:   ${MESA_SHADER_CACHE_MAX_SIZE-}
WINEDLLOVERRIDES:             ${WINEDLLOVERRIDES:-}
PROTONPATH:                   $PROTONPATH
WINEPREFIX:                   $WINEPREFIX
LOCAL_DATA_DIR:               $LOCAL_DATA_DIR
LOCAL_CACHE_DIR:              $LOCAL_CACHE_DIR
PRESSURE_VESSEL_FILESYSTEMS_RW=${PRESSURE_VESSEL_FILESYSTEMS_RW:-}
LARP_CACHE_DIR:               $LARP_CACHE_DIR
LARP_DATA_DIR:                $LARP_DATA_DIR
LARP_LOG:                     ${LARP_LOG-}
LARP_SHADER_REPLACE:          ${LARP_SHADER_REPLACE:-}
LARP_DLSS_PATH:               ${LARP_DLSS_PATH:-}
LARP_FSR_PATH:                ${LARP_FSR_PATH:-}
LARP_STREAMLINE_DIR:          ${LARP_STREAMLINE_DIR:-}
LARP_UPSCALER:                ${LARP_UPSCALER:-}
LARP_UPSCALER_SCALE:          ${LARP_UPSCALER_SCALE:-}
LARP_FRAME_GENERATION:        ${LARP_FRAME_GENERATION:-}
LARP_FRAME_GENERATOR:         ${LARP_FRAME_GENERATOR:-}
LARP_REFLEX:                  ${LARP_REFLEX:-}
LARP_DISPLAY_MODE:            ${LARP_DISPLAY_MODE:-}
LARP_SONY_PAD:                ${LARP_SONY_PAD:-}
LARP_SPEAKER:                 ${LARP_SPEAKER:-}
LARP_DUALSENSE_ICONS:         ${LARP_DUALSENSE_ICONS:-auto}
LARP_DUALSENSE_ICONS_PATH:    ${LARP_DUALSENSE_ICONS_PATH:-}
LARP_SDL_PATH:                ${LARP_SDL_PATH:-}
LARP_PHONE_PHOTO_BACK:        ${LARP_PHONE_PHOTO_BACK:-}
LARP_FRAME_RATE:              ${LARP_FRAME_RATE-}
LARP_PRELOAD_THREADS:         ${LARP_PRELOAD_THREADS-}
LARP_DSTORAGE_WORKERS:        ${LARP_DSTORAGE_WORKERS-}
LARP_EXE_WIN:                 $LARP_EXE_WIN
GAME_EXE_WIN:                 $GAME_EXE_WIN
LOG_WIN:                      $LOG_WIN
EOF
  exit 0
fi

mkdir -p \
  "$(dirname "$ACTUAL_LOG")" \
  "$LOCAL_DATA_DIR/logs" \
  "$LOCAL_DATA_DIR/data" \
  "$LOCAL_CACHE_DIR/gl-shader-cache"

if [[ "$LOCAL_LOG_CFG" == "$LOCAL_DATA_DIR/play.log" ]]; then
  if [[ -f "$LOCAL_DATA_DIR/play.log" && ! -L "$LOCAL_DATA_DIR/play.log" ]]; then
    mv -f "$LOCAL_DATA_DIR/play.log" "$LOCAL_DATA_DIR/logs/play-prev-$STAMP.log"
  fi
  if [[ -e "$ACTUAL_LOG" ]]; then
    ACTUAL_LOG="$(mktemp "$LOCAL_DATA_DIR/logs/play-$STAMP.XXXXXX.log")"
    LOG_WIN="$(larp_to_wine_path "$ACTUAL_LOG")"
  else
    : > "$ACTUAL_LOG"
  fi
  ln -sfn "logs/$(basename "$ACTUAL_LOG")" "$LOCAL_DATA_DIR/play.log"
else
  : > "$ACTUAL_LOG"
fi

{
  printf '[launcher] proton=%s\n' "$PROTONPATH"
  printf '[launcher] gpu=%s netns=%s sdl_disable_udev=%s\n' "$GPU_VENDOR" "$NETNS_MODE" "${SDL_JOYSTICK_DISABLE_UDEV:-unset}"
  WAVE32_SHOWN="${VKD3D_FORCE_WAVE32:-unset}"
  if [[ -n "${VKD3D_FORCE_WAVE32:-}" && "$VKD3D_PROTON_USED" != patched* ]]; then
    WAVE32_SHOWN="$VKD3D_FORCE_WAVE32 (no effect: vkd3d-proton is not the patched build)"
  fi
  printf '[launcher] vkd3d-proton=%s vkd3d_force_wave32=%s\n' "$VKD3D_PROTON_USED" "$WAVE32_SHOWN"
  if [[ -n "$VKD3D_PROTON_WARNING" ]]; then printf '[launcher] %s\n' "$VKD3D_PROTON_WARNING"; fi
  printf '[launcher] vkd3d_config=%s winedlloverrides=%s glibc_tunables=%s disable_lsfgvk=%s\n' \
    "${VKD3D_CONFIG:-unset}" "${WINEDLLOVERRIDES:-unset}" "${GLIBC_TUNABLES:-unset}" "${DISABLE_LSFGVK:-unset}"
  printf '[launcher] larp_exe=%s build=%s\n' "$LARP_EXE" "$EXE_BUILD"
  if [[ -n "$STALE_WARNING" ]]; then printf '[launcher] %s\n' "$STALE_WARNING"; fi
  printf '[launcher] game_exe=%s\n' "$GAME_EXE"
} >> "$ACTUAL_LOG"

LAUNCH_LOG_LINE="$(wc -l < "$ACTUAL_LOG")"

LARP_EXE_QUOTED="$(larp_cmd_quote "$LARP_EXE_WIN")"
LOG_WIN_QUOTED="$(larp_cmd_quote "$LOG_WIN")"
BATCH_CMD_LINE="$LARP_EXE_QUOTED"
for arg in "${RUN_ARGS[@]}"; do
  qarg="$(larp_cmd_quote "$arg")"
  BATCH_CMD_LINE+=" $qarg"
done

BATCH_FILE="$(mktemp -p "$LOCAL_CACHE_DIR" larp-launch.XXXXXX.cmd)"
BATCH_WIN="$(larp_to_wine_path "$BATCH_FILE")"

{
  printf '@echo off\n'
  printf 'setlocal disabledelayedexpansion\n'
  if [[ -n "$VKD3D_PATCHED_DIR" ]]; then
    for vkd_dll in d3d12.dll d3d12core.dll; do
      vkd_src_win="$(larp_cmd_quote "$(larp_to_wine_path "$VKD3D_PATCHED_DIR/$vkd_dll")")"
      printf 'if exist "C:\\windows\\system32\\%s" del /f /q "C:\\windows\\system32\\%s" >nul 2>&1\n' "$vkd_dll" "$vkd_dll"
      printf 'copy /y /b %s "C:\\windows\\system32\\%s" >nul 2>> %s\n' "$vkd_src_win" "$vkd_dll" "$LOG_WIN_QUOTED"
      printf 'if errorlevel 1 (\n'
      printf '  echo [launcher] error: failed to install custom %s into C:\\windows\\system32 >> %s\n' "$vkd_dll" "$LOG_WIN_QUOTED"
      printf '  exit /b 1\n'
      printf ')\n'
    done
  fi
  printf '%s >> %s 2>&1\n' "$BATCH_CMD_LINE" "$LOG_WIN_QUOTED"
  printf 'set LARP_RC=%%ERRORLEVEL%%\n'
  printf 'echo [larp exited with code %%LARP_RC%%] >> %s\n' "$LOG_WIN_QUOTED"
  printf 'exit /b %%LARP_RC%%\n'
} > "$BATCH_FILE"

TAIL_PID=""
cleanup() {
  larp_inhibit_idle_stop
  if [[ -n "$TAIL_PID" ]]; then
    kill "$TAIL_PID" 2>/dev/null || true
    wait "$TAIL_PID" 2>/dev/null || true
  fi
  rm -f "$BATCH_FILE"
}
trap cleanup EXIT

if [[ "$NO_TAIL" -eq 0 ]]; then
  tail -n +1 -f "$ACTUAL_LOG" &
  TAIL_PID=$!
fi

if [[ "$DRY_RUN" -eq 0 ]]; then
  larp_inhibit_idle_start || true
fi

# AMD's FidelityFX frame generation reads the Windows build and does not start on a Windows 10
# build, which is what a Proton prefix reports ("the context could not be made (FidelityFX 6)").
# Report Windows 11 to larp.exe only (Wine's per-program setting), once per prefix.
# LARP_WIN11=0 leaves the prefix as it is.
if [[ "$DRY_RUN" -eq 0 && "$GPU_VENDOR" == "amd" && -n "${LARP_FSR_PATH:-}" && "${LARP_WIN11:-1}" != "0" ]]     && ! larp_has_win11_appdefault "$WINEPREFIX/pfx/user.reg"; then
  printf 'Reporting Windows 11 to larp.exe for FSR frame generation (LARP_WIN11=0 skips this)...
'
  if ! umu-run reg add 'HKCU\Software\Wine\AppDefaults\larp.exe' /v Version /t REG_SZ /d win11 /f >/dev/null 2>&1; then
    printf 'warning: could not set Windows 11 for larp.exe: FSR frame generation may not start.
' >&2
  fi
fi
START_TS="$(date +%s)"
set +e
"${NETNS_CMD[@]}" umu-run cmd /c "$BATCH_WIN"
UMU_RC=$?
set -e
ELAPSED="$(( $(date +%s) - START_TS ))"

sleep 0.2
LARP_RC="$(sed -n 's/^\[larp exited with code \([0-9-]*\)\].*/\1/p' "$ACTUAL_LOG" | tail -n 1 | tr -d '\r')"

# A run that ended before its first frame (#4000): say what is known and which
# Proton to try, whatever the exit status was.
larp_no_first_frame_hint "$ACTUAL_LOG" "$PROTON_DIR"
# Verify that the batch-installed custom d3d12.dll and d3d12core.dll are present in
# system32 after the run (Proton's prefix setup copies its own before the batch runs).
if [[ -n "$VKD3D_PATCHED_DIR" && -d "$SYS32" ]]; then
  if cmp -s -- "$VKD3D_PATCHED_DIR/d3d12.dll" "$SYS32/d3d12.dll" \
      && cmp -s -- "$VKD3D_PATCHED_DIR/d3d12core.dll" "$SYS32/d3d12core.dll"; then
    printf '[launcher] vkd3d-proton in the prefix after the run: patched\n' >> "$ACTUAL_LOG"
  else
    printf '[launcher] vkd3d-proton in the prefix after the run: not the patched build (Proton replaced it)\n' >> "$ACTUAL_LOG"
    printf 'warning: Proton replaced the patched vkd3d-proton from %s in the prefix, so this run did not use it.\n' "$VKD3D_PATCHED_DIR" >&2
  fi
fi

FINAL_RC=0
if [[ "$UMU_RC" -ne 0 ]]; then
  FINAL_RC="$UMU_RC"
elif [[ -n "$LARP_RC" && "$LARP_RC" -ne 0 ]]; then
  FINAL_RC="$LARP_RC"
fi

if [[ "$FINAL_RC" -ne 0 ]]; then
  RUN_LOG="$(tail -n +"$((LAUNCH_LOG_LINE + 1))" -- "$ACTUAL_LOG" || true)"
  RUN_LINE_COUNT="$(printf '%s\n' "$RUN_LOG" | wc -l)"
  {
    printf '\n================================================================\n'
    printf 'ERROR: larp failed (umu_rc=%s, larp_rc=%s) after %ss\n' "$UMU_RC" "${LARP_RC:-unknown}" "$ELAPSED"
    printf 'Proton: %s | GPU: %s | NetNS: %s | vkd3d-proton: %s\n' "$(basename "$PROTONPATH")" "$GPU_VENDOR" "$NETNS_MODE" "$VKD3D_PROTON_USED"
    printf -- '----------------------------------------------------------------\n'
    if [[ -z "$RUN_LOG" ]]; then
      printf '(no output captured from larp.exe)\n'
    elif [[ "$RUN_LINE_COUNT" -le 20 ]]; then
      printf '%s\n' "$RUN_LOG"
    else
      ERR_LINES="$(printf '%s\n' "$RUN_LOG" | grep -E -i 'err:module:|err:seh:|err:vulkan:|err:ntdll:|err:winediag:|ERROR|FATAL|panic|status c000|not found|failed to|cannot open' | tail -n 10 || true)"
      if [[ -n "$ERR_LINES" ]]; then
        printf 'Key error lines:\n%s\n' "$ERR_LINES"
        printf -- '----------------------------------------------------------------\n'
      fi
      printf 'Last 12 lines of log:\n%s\n' "$(printf '%s\n' "$RUN_LOG" | tail -n 12)"
    fi
    if grep -qE 'c0000135|import_dll' <<< "$RUN_LOG"; then
      printf -- '----------------------------------------------------------------\n'
      printf 'Hint: Missing Windows DLL (0xc0000135). Check import_dll lines above or run linux/setup.sh.\n'
    elif grep -qE '0x80000003|-2147483645' <<< "$RUN_LOG"; then
      printf -- '----------------------------------------------------------------\n'
      printf 'Hint: Breakpoint assert (0x80000003); ensure resolution stays default in settings.ini (4K backbuffer arena).\n'
    elif grep -qE 'libvkd3d-1\.dll' <<< "$RUN_LOG"; then
      printf -- '----------------------------------------------------------------\n'
      printf 'Hint: Crash inside libvkd3d-1.dll. Ensure DXVK dxgi is active (WINEDLLOVERRIDES="dxgi=n,b;d3dcompiler_47=n,b").\n'
    elif [[ "$NETNS_MODE" == "isolated" && "$ELAPSED" -lt 10 ]] && ! grep -qE '^(larp|build)[[:space:]]' <<< "$RUN_LOG"; then
      # larp.exe prints its "larp" and "build" lines first. Without them, Wine did not get it running,
      # which the namespace can cause; a crash after that line is not the namespace's.
      printf -- '----------------------------------------------------------------\n'
      printf 'Hint: larp.exe did not start. If Wine fails inside the network namespace here, run linux/setup.sh, or retry once with --no-netns (or LARP_NO_NETNS=1) to check. That turns network isolation off, so do not keep it set.\n'
    fi
    printf 'Full log: %s\n' "$ACTUAL_LOG"
    printf '================================================================\n'
  } >&2
  exit "$FINAL_RC"
fi
