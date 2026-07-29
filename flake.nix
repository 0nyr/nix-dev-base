{
  description = "Onyr's base development shell — common toolkit shared across projects";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    flake-utils.url = "github:numtide/flake-utils";
  };

  # ---------------------------------------------------------------------------
  # Single source of truth for the "classic" dev tooling AND the single pinned
  # `nixpkgs` revision shared by every project (less store bloat).
  #
  # Use directly:        nix develop base          (after registering the alias)
  #
  # Extend in a project's flake.nix:
  #   inputs.base.url = "path:/home/onyr/nix-dev-base";
  #   inputs.nixpkgs.follows = "base/nixpkgs";    # share ONE nixpkgs
  #   ...
  #   devShells.default = pkgs.mkShell {
  #     inputsFrom = [ base.devShells.${system}.default ];  # inherits packages + shellHook
  #     packages = with pkgs; [ julia-bin /* project-only stuff */ ];
  #     shellHook = '' export JULIA_PROJECT=...; '';
  #   };
  # ---------------------------------------------------------------------------

  outputs = { nixpkgs, flake-utils, ... }:
    flake-utils.lib.eachDefaultSystem (system:
      let
        pkgs = import nixpkgs {
          inherit system;
          config.allowUnfree = true; # CPLEX and friends are unfree
        };
      in
      {
        devShells.default = pkgs.mkShell {
          packages = with pkgs; [
            # --- Python toolchain (uv-driven, NixOS-native interpreter) ---
            uv
            python313

            # --- C / C++ build chain ---
            cmake
            ninja
            gcc
            gdb
            gnumake
            pkg-config
            asio
            valgrind # memory debugging / profiling
            clang-tools # clang-format, clang-tidy
            ccache # cache recompilations -> much faster rebuilds
            bear # generate compile_commands.json for clangd/LSP
            mold # very fast linker

            # --- Common native libraries ---
            zlib
            openssl
            glpk

            # --- Archives ---
            unzip
            zip

            # --- Document tooling (papers, PDFs) ---
            texlive.combined.scheme-full
            biber
            bibtex-tidy # normalize/format .bib files (see bibtex-biblio skill)
            pandoc
            poppler-utils # pdftotext / pdfinfo / pdftoppm
            mupdf          # mutool

            # --- Misc tooling ---
            # Use lean `parallel` (not `parallel-full`): the -full variant pulls a
            # Perl SQL stack (DBD-CSV) that fails its tests on this nixpkgs pin and
            # is only needed for niche features like `parallel --sql`.
            parallel
            openjdk11

            # --- Dev utilities (search/inspect; speeds up tooling & agents) ---
            ripgrep
            fd
            jq
            tree
            gh # GitHub CLI
            graphviz # visualize graphs / route networks
          ];

          shellHook = ''
            # Don't let an inherited PYTHONPATH leak into the shell.
            unset PYTHONPATH

            # Java env (for VSCode valentjn.vscode-ltex extension).
            # Set in the shellHook (not as a mkShell attr) so it propagates to
            # shells that extend this one via `inputsFrom`.
            export JAVA_HOME="${pkgs.openjdk11}"
            export JAVA_OPTS="-Xms64m -Xmx512m"

            # Force `uv` to use the nix-provided Python and never download its own.
            # A generic-Linux CPython under ~/.local/share/uv/python/ is linked
            # against /lib64/ld-linux-x86-64.so.2 and cannot run on NixOS.
            export UV_PYTHON_DOWNLOADS=never
            export UV_PYTHON_PREFERENCE=only-system

            # Make common native libs discoverable at runtime.
            export LD_LIBRARY_PATH="${pkgs.stdenv.cc.cc.lib}/lib:${pkgs.zlib}/lib:${pkgs.openssl.out}/lib:${pkgs.glpk}/lib''${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"

            # --- Machine-specific solver roots (Kenzae-Laptop) ---
            export BAPCOD_ROOT=/home/onyr/bapcod/bapcod-0.82.8
            export CPLEX_ROOT=/home/onyr/cplex1210
            export BOOST_ROOT=/home/onyr/bapcod/bapcod-0.82.8/Tools/boost_1_76_0/build
            export LD_LIBRARY_PATH="/home/onyr/cplex1210/cplex/bin/x86-64_linux:''${LD_LIBRARY_PATH}"
            # Hexaly Optimizer 15.0, installed with --noroot (no /usr/lib symlinks).
            # Its libhexaly150.so ships in bin/, NOT in a lib/ directory.
            export LD_LIBRARY_PATH="/home/onyr/hexaly150/bin:''${LD_LIBRARY_PATH}"

            # cibuildwheel is not in nixpkgs; install it as a uv-managed isolated
            # tool (like pipx) on first shell entry. Symlink lands in ~/.local/bin.
            export PATH="$HOME/.local/bin:$PATH"
            if ! command -v cibuildwheel >/dev/null 2>&1; then
              echo "Bootstrapping cibuildwheel via 'uv tool install' (first-time setup)..."
              uv tool install cibuildwheel
            fi

            echo "[nix-dev-base] base dev shell active."

            # Auto-activate a project venv if present in the current directory.
            if [ -f .venv/bin/activate ]; then
              echo "Activating ./.venv ..."
              source .venv/bin/activate
            fi
          '';
        };
      }
    );
}
