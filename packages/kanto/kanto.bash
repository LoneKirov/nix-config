usage() {
  cat <<'EOF'
usage: kanto <command> <host>... [-- <nh option>...]

  build    build the hosts' systems and diff each against what it runs
  push     build the hosts' systems and push them to the kanto cache
  test     push, then activate them without adding a boot entry
  switch   push, then activate them and make them the boot default
  boot     push, then make them the boot default without activating
  upgrade  run their nixos-upgrade now, returning them to main's system

Options after -- go to nh os for test, switch and boot. Hosts with a sudo
password get NH_ELEVATION_STRATEGY=auto, which -e after -- overrides.
EOF
}
fail() {
  echo "kanto: $1" >&2
  exit 1
}

[ -n "${DEVENV_ROOT:-}" ] || fail "run kanto from this flake's devenv shell"
if [ $# -eq 0 ]; then
  usage >&2
  exit 1
fi
cmd=$1
shift
case $cmd in
  build | push | test | switch | boot | upgrade) ;;
  -h | --help | help)
    usage
    exit 0
    ;;
  *) fail "unknown command: $cmd (see kanto help)" ;;
esac
hosts=()
while [ $# -gt 0 ] && [ "$1" != -- ]; do
  [[ $1 =~ ^[a-z0-9-]+$ && -d $DEVENV_ROOT/hosts/$1 ]] || fail "no host $1 in $DEVENV_ROOT/hosts"
  hosts+=("$1")
  shift
done
[ $# -eq 0 ] || shift
[ ${#hosts[@]} -gt 0 ] || fail "$cmd needs at least one host"
case $cmd in build | push | upgrade) [ $# -eq 0 ] || fail "$cmd takes no nh options" ;; esac

this_host=$(</proc/sys/kernel/hostname)
case $cmd in
  test | switch | boot | upgrade)
    list=$(printf '"%s" ' "${hosts[@]}")
    facts=$(nix eval --json "$DEVENV_ROOT#nixosConfigurations" --apply "cs: builtins.listToAttrs (map (h: let c = (builtins.getAttr h cs).config; in { name = h; value = { autoUpgrade = c.system.autoUpgrade.enable; password = c.user.passwordSopsFile != null; }; }) [ $list ])")
    ;;
esac
fact() { jq -e --arg h "$1" ".[\$h].$2" <<<"$facts" >/dev/null; }

if [ "$cmd" = upgrade ]; then
  for host in "${hosts[@]}"; do
    fact "$host" autoUpgrade || fail "$host doesn't auto-upgrade"
  done
  # the remote login shell may be fish, so this is one bash -c string with no
  # single quotes in it. It shows no logs: reading slowpoke's journal takes
  # over a minute.
  # shellcheck disable=SC2016
  script='sudo systemctl start nixos-upgrade.service; rc=$?; systemctl status nixos-upgrade.service --lines=0 --no-pager; exit $rc'
  for host in "${hosts[@]}"; do
    echo "kanto: upgrading $host" >&2
    if [ "$host" = "$this_host" ]; then
      bash -c "$script"
    elif fact "$host" password; then
      ssh -t "$host" "bash -c '$script'"
    else
      # sudo there authenticates with the forwarded agent (modules/nixos/pam.nix)
      ssh -t -A "$host" "bash -c '$script'"
    fi
  done
  exit 0
fi

installables=()
for host in "${hosts[@]}"; do
  installables+=("$DEVENV_ROOT#nixosConfigurations.$host.config.system.build.toplevel")
done
built=$(nix build --no-link --json "${installables[@]}")
# in the order of the installables
mapfile -t outs < <(jq -r '.[].outputs.out' <<<"$built")

if [ "$cmd" = build ]; then
  # nh os build --target-host would copy the system to the host, which rejects
  # it unpushed, so diff against a dix snapshot of what the host runs instead
  snapshots=$(mktemp -d)
  trap 'rm -rf "$snapshots"' EXIT
  for i in "${!hosts[@]}"; do
    host=${hosts[$i]}
    if [ "$host" = "$this_host" ]; then
      old=$(readlink -f /run/current-system)
    else
      old=$snapshots/$host.json
      # a bash -c string for the same reason as upgrade's script
      if ! ssh "$host" "bash -c 'dix snapshot \$(readlink -f /run/current-system)'" >"$old"; then
        echo "kanto: couldn't snapshot $host's system, so no diff for it" >&2
        continue
      fi
    fi
    echo "kanto: $host" >&2
    dix diff "$old" "${outs[$i]}"
  done
  exit 0
fi

# kirov isn't a trusted user on the hosts, so they reject unsigned paths copied
# from here. kanto signs what it serves, so once pushed, a host can substitute
# the system (nh's --use-substitutes).
attic push kanto "${outs[@]}"
[ "$cmd" != push ] || exit 0

for host in "${hosts[@]}"; do
  if fact "$host" autoUpgrade; then
    echo "kanto: $host's daily nixos-upgrade will replace this with main's system (kanto upgrade $host does it now)" >&2
  fi
  elevate=()
  if fact "$host" password; then
    elevate=(env NH_ELEVATION_STRATEGY=auto)
  fi
  remote=()
  [ "$host" = "$this_host" ] || remote=(--target-host "$host" --use-substitutes)
  "${elevate[@]}" nh os "$cmd" "$DEVENV_ROOT" "${remote[@]}" "$@"
done
