<h1 align="center">🗺️ kanto</h1>

<p align="center">
  <em>One flake for every machine in the region.</em>
</p>

<p align="center">
  <a href="https://github.com/LoneKirov/nix-config/actions/workflows/nix-ci.yml"><img alt="Nix CI" src="https://github.com/LoneKirov/nix-config/actions/workflows/nix-ci.yml/badge.svg"></a>
  <a href="https://nixos.org"><img alt="NixOS unstable" src="https://img.shields.io/badge/NixOS-unstable-5277C3?logo=nixos&logoColor=white"></a>
  <a href="https://flake.parts"><img alt="flake-parts" src="https://img.shields.io/badge/built%20with-flake--parts-7EBAE4"></a>
  <a href="https://github.com/jj-vcs/jj"><img alt="Jujutsu" src="https://img.shields.io/badge/vcs-jujutsu-8A2BE2"></a>
</p>

---

| | Host | Role |
|---|---|---|
| ❄️ | **articuno** | Workstation: NVIDIA, niri + Dux Shell |
| 🪟 | **articuno-wsl** | NixOS on WSL |
| 🧬 | **mew** | Framework laptop: niri + Dux Shell |
| 🔥 | **moltres** | Home server: media, SSO, binary cache, backups |
| ⛰️ | **sandshrew** | VPS: public entry to moltres's services |
| 💤 | **slowpoke** | Raspberry Pi 3: Tailscale exit node |

Hosts and their roles are declared in [`hosts/default.nix`](hosts/default.nix); the shared modules in [`modules/`](modules) turn those roles into config. Kinds of machine, like a Raspberry Pi model, live in [`profiles/`](profiles) for host directories to import.

```mermaid
flowchart LR
  main[(GitHub main)] --> ci[Nix CI]
  ci -- "push builds" --> moltres[🔥 moltres]
  ci -- "push packages" --> cachix[(lonekirov.cachix.org)]
  moltres -- "cache.kanto.casa" --> slowpoke[💤 slowpoke] & sandshrew[⛰️ sandshrew] & articuno[❄️ articuno] & mew[🧬 mew]
  main -. "daily auto-upgrade" .-> moltres & slowpoke & sandshrew
  internet((internet)) -- "immich, pocket-id, seerr" --> sandshrew -- "tailnet" --> moltres
  articuno & mew -- "btrbk" --> moltres
```

## 🚀 Deploying

```sh
nh os switch                                               # this machine
nh os switch --target-host moltres --build-host moltres    # a server
```

- Remote deploys build on the target, since only CI may push unsigned paths into another host's store.
- On a headless host, sudo authenticates with the ssh agent nh forwards, so nh asks for no password (`NH_ELEVATION_STRATEGY=empty-password`). To deploy to a host with a sudo password, such as articuno, add `-e auto`.
- To build here instead, `kanto switch <host>...` builds the systems, pushes them to the cache, and runs `nh os switch --target-host <host> --use-substitutes` for each, so the host substitutes what was built here. `kanto push`, `kanto test` and `kanto boot` work the same way, and `kanto build` builds without pushing and shows each host's diff against the system it runs. kanto sets `-e auto` itself for hosts whose sudo takes no forwarded agent, and options after `--` go to nh. Pushing needs kanto's push token, which mew has.
- A host that auto-upgrades returns to `main`'s system at its next upgrade, so kanto warns when it deploys one. `kanto upgrade <host>...` runs that upgrade now.
- Hosts with `upgrade.fromCI`, such as slowpoke, don't evaluate the flake. CI records their systems on each commit to `main` once they're in the cache, and each upgrades to the one on `main`'s newest commit. After CI finishes on `main`, let it upgrade on its own or run `kanto upgrade <host>`.

### Reinstalling a host

Each host decrypts its sops secrets with a post-quantum age identity, kept in `hosts/<host>/age-key.sops.yaml` and encrypted to kirov alone. Its SSH host key, pinned in `keys/<host>.pub`, is kept in `hosts/<host>/ssh_host_ed25519_key.sops.yaml`. A reinstall restores both:

```fish
set tmp (mktemp -d)
sops decrypt --output-type binary hosts/<host>/ssh_host_ed25519_key.sops.yaml \
    | install -D -m 600 /dev/stdin $tmp/persistent/etc/ssh/ssh_host_ed25519_key
sops decrypt --output-type binary hosts/<host>/age-key.sops.yaml \
    | install -D -m 600 /dev/stdin $tmp/persistent/var/lib/sops-nix/key.txt
nix run nixpkgs#nixos-anywhere -- --extra-files $tmp --flake .#<host> root@<installer>
rm -r $tmp
```

A new host gets its keys before its first install, so its secrets can be encrypted to it from the start:

```fish
set tmp (mktemp -d)
ssh-keygen -q -t ed25519 -N '' -C <host> -f $tmp/key
mv $tmp/key.pub keys/<host>.pub
nix shell nixpkgs#age -c age-keygen -o $tmp/age-key
```

Add the `age1pq1` public key `age-keygen` printed to `.sops.yaml` as the host's recipient, with a rule for `<host>/` and the host in the catch-all rule, and run `sops updatekeys` on the files the catch-all covers. Then store both keys:

```fish
sops encrypt --filename-override hosts/<host>/ssh_host_ed25519_key.sops.yaml \
    --input-type binary --output-type yaml $tmp/key > hosts/<host>/ssh_host_ed25519_key.sops.yaml
sops encrypt --filename-override hosts/<host>/age-key.sops.yaml \
    --input-type binary --output-type yaml $tmp/age-key > hosts/<host>/age-key.sops.yaml
rm -r $tmp
```

## 📦 Packages

CI pushes the flake's packages to a public cache, so flakes building on this one can use them without access to cache.kanto.casa:

```sh
cachix use lonekirov
```
