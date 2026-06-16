# nix-dev-base

Onyr's **base development shell** — the common toolkit shared across projects,
and the **single pinned `nixpkgs` revision** every project tracks.

Goals:
- One place for the "classic" tools (Python/uv, C/C++ chain, TeX, doc tooling,
  dev utils, machine-specific solver env: CPLEX/BAPCOD/BOOST).
- **One** `nixpkgs` revision shared by all projects → fewer distinct closures in
  `/nix/store`, slower store growth, less frequent garbage collection.
- Per-project flakes stay tiny: they `inputsFrom` this shell and add only their
  own packages/env.

## Usage

```bash
# Direct (after the `base` registry alias is active — see below):
nix develop base

# Or by path (always works, reads raw files):
nix develop path:/home/onyr/nix-dev-base
```

### The `base` alias

Declared **declaratively** in NixOS config at
`~/nixos-config/modules/nixconf.nix`:

```nix
nix.registry.base.to = {
  type = "path";
  path = "/home/onyr/nix-dev-base";
};
```

Activate with `sudo nixos-rebuild switch`. (Imperative equivalent for quick use:
`nix registry add base path:/home/onyr/nix-dev-base`.)

It uses the `path:` fetcher on purpose, so **uncommitted edits to this repo are
picked up live** when you `nix develop base` directly.

## Extending in a project

```nix
{
  inputs = {
    base.url = "path:/home/onyr/nix-dev-base";
    nixpkgs.follows = "base/nixpkgs";   # share ONE nixpkgs
    flake-utils.url = "github:numtide/flake-utils";
  };

  outputs = { base, nixpkgs, flake-utils, ... }:
    flake-utils.lib.eachDefaultSystem (system:
      let pkgs = import nixpkgs { inherit system; config.allowUnfree = true; };
      in {
        devShells.default = pkgs.mkShell {
          inputsFrom = [ base.devShells.${system}.default ];  # packages + shellHook
          packages = with pkgs; [ /* project-only packages */ ];
          shellHook = '' export PROJECT_THING=...; '';
        };
      });
}
```

Reference consumer: `~/code/phd/VRPTW-benchmarks/nix-dev/flake.nix`.

### `inputsFrom` gotcha — env vars

`mkShell`'s `inputsFrom` merges `packages` and **concatenates `shellHook`s**, but
it does **NOT** propagate custom env-var *attributes* (e.g. `JAVA_HOME = "...";`).
So any env var meant to reach extending shells must be `export`ed **inside the
`shellHook`**, not set as a `mkShell` attribute. That's why `JAVA_HOME`/`JAVA_OPTS`
live in the shellHook here.

shellHook order: the **base** hook runs first, then the project's — so the project
can rely on base's env (e.g. `CPLEX_ROOT`, activated `./.venv`) already being set.

## ⚠️ Editing base does NOT auto-propagate to projects

A `path:` input is **locked like any other input**. Consequences:

| Scenario | Sees your base edits? |
|---|---|
| `nix develop base` (direct) | ✅ live (path: read raw) |
| `nix develop .` / `nix eval .#…` inside this repo (git auto-detected) | ❌ only **committed** files |
| A project that has `base` as an input | ❌ pinned by the project's `flake.lock` |

**To push a base change into a project**, run in that project:

```bash
nix flake update base --flake path:./nix-dev   # bump only the `base` input
```

then commit the project's updated `flake.lock`. This is intentional: projects
don't silently shift when you tinker with base — you opt in per project, and each
project's lock records exactly which base it uses.

## Bumping nixpkgs

`nix flake update` here re-pins `nixpkgs`; all consuming projects move together the
next time you `nix flake update base` in them. Occasionally a package breaks on a
new revision (e.g. `parallel-full` pulled a `DBD-CSV` Perl module that failed its
tests — replaced with lean `parallel`). Fix it once here; every project benefits.
