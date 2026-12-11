{ pkgs, ... }:
{
  # rust-overlay builds the toolchain rust-toolchain.toml names, Windows MSVC
  # target included, into the Nix store, and devenv roots it under .devenv/gc.
  # A rustup toolchain instead carries store paths that nothing roots, and its
  # linker breaks once garbage collection deletes them.
  languages.rust = {
    enable = true;
    toolchainFile = ./rust-toolchain.toml;
    # The wrapped clang this adds would shadow clang-unwrapped below, whose
    # clang-cl must not see Linux glibc headers.
    clangLinker.enable = false;
  };

  packages = [
    pkgs.stdenv.cc
    pkgs.cargo-xwin
    # Unwrapped clang avoids injecting Linux glibc headers into clang-cl while
    # keeping stdenv.cc (cc) available for host build.rs and proc-macro crates.
    pkgs.llvmPackages_latest.clang-unwrapped
    pkgs.llvmPackages_latest.lld
    pkgs.llvmPackages_latest.llvm
    pkgs.directx-shader-compiler
    pkgs.umu-launcher
    pkgs.winetricks
    pkgs.unzip
    pkgs.cabextract
    pkgs.msitools
    pkgs.util-linux
    pkgs.curl
    pkgs.shellcheck
  ];

  scripts = {
    larp-build = {
      description = "Cross-compile larp.exe and replacement DXIL shaders";
      exec = ''exec "$DEVENV_ROOT/linux/build.sh" "$@"'';
    };
    larp-setup = {
      description = "Initialize Proton prefix, native d3dcompiler_47.dll, and DLSS links";
      exec = ''exec "$DEVENV_ROOT/linux/setup.sh" "$@"'';
    };
    larp-run = {
      description = "Launch the title via larp.exe under Proton";
      exec = ''exec "$DEVENV_ROOT/linux/run.sh" "$@"'';
    };
    larp-check = {
      description = "Lint Linux scripts and print local setup status";
      exec = ''
        # bash -n reads only its first file; the rest become arguments.
        for script in "$DEVENV_ROOT"/linux/*.sh "$DEVENV_ROOT"/linux/tests/*.sh; do
          bash -n "$script" || exit 1
        done
        shellcheck -s bash "$DEVENV_ROOT"/linux/*.sh "$DEVENV_ROOT"/linux/tests/*.sh
        "$DEVENV_ROOT/linux/tests/reexec-in-nix.sh"
        "$DEVENV_ROOT/linux/tests/proton-selection.sh"
        "$DEVENV_ROOT/linux/setup.sh" --check
      '';
    };
  };
}
