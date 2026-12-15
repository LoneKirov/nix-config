# CLAUDE.md

NixOS and home-manager flake for the hosts listed in the [README](README.md), which also covers deploying.

## Version control

- This is a colocated jj repo, so git's HEAD is always detached. Use `jj` (`jj commit -m`, `jj describe`), not `git commit`, `git checkout` or git branches.
- Changes reach `main` through squash-merged PRs. Push or open PRs only when asked.

## Commit messages

- Subject: lowercase, imperative, says what the change does, about 70 characters at most, no trailing period. For example: `limit nixremote to CI cache uploads on moltres`.
- Put the reason in the body, as bullets when the change has several parts.

## Code comments

- Write for someone reading the file cold, without this conversation, the PR or the history. A comment explains why the code is this way when the code can't show it: an upstream bug, an interaction with another module, a constraint that isn't visible here.
- Don't describe the change itself ("now uses", "instead of", "moved from", "as discussed", "fixed"). That goes in the commit message. If a comment would stop making sense once the change is merged, leave it out.
- Don't restate what the code does. Most lines need no comment.
- Link the upstream issue for a workaround, so it's clear when the workaround can go.

## Checking changes

- `nix fmt .` formats with alejandra. Plain `nix fmt` passes no paths, so alejandra reads stdin and fails.
- `devenv test` runs `nix flake check --build-all`, the same as CI.
- Build a single check from the git flake, as in `nix build .#checks.x86_64-linux.lint`. A `path:.` flake also copies in the gitignored `.devenv/`, and the lint check then fails on devenv's own Nix files.
- The NixOS VM tests in `tests/` are `vm-*` checks on x86_64-linux only, since CI's aarch64 runner has no KVM. `tests/host.nix` makes a node a headless host from `modules/nixos`, with placeholder secrets. For a shell in a test's VMs, build `.#checks.x86_64-linux.vm-boot.driverInteractive` and run `result/bin/nixos-test-driver`.
- Add or extend a test with a change when a mistake in it would go unnoticed until it broke a host or exposed something: access control, what a host forwards or serves publicly, sudo and ssh, backups, upgrades and boot. Extend an existing test when it covers the same path, and register a new one in `tests/default.nix`. A test imports the module it checks rather than copying its config, with stand-ins only for what can't run offline, such as a container image or the tailnet. Skip a test for a one-line setting that evaluation or the service's own startup already checks. Say which tests you added, or why none were worth it.
- To confirm a refactor changes no host, compare every host's system derivation against the parent revision:

  ```sh
  base="git+file://$PWD?rev=$(jj log -r @- --no-graph -T commit_id)"
  drv() { nix eval --raw "$1#nixosConfigurations.$2.config.system.build.toplevel.drvPath"; }
  for h in $(nix eval --raw path:.#nixosConfigurations --apply 'c: toString (builtins.attrNames c)'); do
    [ "$(drv "$base" "$h")" = "$(drv path:. "$h")" ] && echo "$h: same" || echo "$h: CHANGED"
  done
  ```

## Conventions

- `hosts/default.nix` is the host inventory. NixOS modules read this host's flags from `config.host` and every host from `config.hosts`; each host directory is a plain NixOS module.
- Every host imports `modules/nixos`, so config there is for all hosts, gated by inventory flags when it applies to some. A flag is for something other hosts or home-manager react to. `profiles/` holds kinds of machine, such as a board or an appliance; only the host directories that import a profile get it.
- home-manager modules run inside NixOS (`user.hm`) and standalone through `lib.homeManagerConfiguration`, where there's no `osConfig`. Gate them on `config.host.*`, and read anything else from `osConfig` with an `or` fallback. The `standalone-home-manager-*` checks build the standalone case.
- Set values hosts may want to change with `lib.mkDefault`, so they don't need `mkForce`. Put a custom option's default in the option itself.
- Every non-WSL host boots with a tmpfs root. A module that keeps state outside `/nix` and `/home` must add it to `persist.directories` or `persist.files` itself.
- A host's secrets live in its own directory, in `*.sops.*` files encrypted to it alone. A value several hosts need goes once in `secrets/`, in a file named for what it's for and encrypted to the hosts that read it, with its `.sops.yaml` rule above the per-host ones. `checks.secrets-recipients` checks those recipients.
