{
  config,
  lib,
  pkgs,
  ...
}: let
  inherit (config.networking) hostName;
  inherit (config.user) flakeCheckout username;
  inherit (config) wsl;

  commas = lib.concatStringsSep ", ";
  spoken = names:
    if lib.length names > 1
    then "${commas (lib.init names)} and ${lib.last names}"
    else commas names;
  # vulpix is a nix-darwin host outside this flake's inventory
  sshHosts = lib.attrNames (lib.filterAttrs (name: host: host.ssh && name != hostName) config.hosts) ++ ["vulpix"];
  # hosts whose sudo accepts the forwarded agent (see pam.nix)
  agentSudoHosts = lib.attrNames (lib.filterAttrs (_: host: host.ssh && ! host.gui) config.hosts);
  wslInterop = wsl.enable && wsl.wslConf.interop.enabled;
  windowsProfiles = "${wsl.wslConf.automount.root}/c/Users";

  hm = config.home-manager.users.${username};
  atuin = hm.programs.atuin;

  # Claude Code's own worktrees are git branches, which jj repos like this one
  # avoid; these hooks replace its git logic in every repo. In a jj repo the
  # worktree is a jj workspace on trunk; elsewhere it's what Claude Code would
  # make, a git worktree on its own branch. Either way it goes in the main
  # checkout, even for a session started in another worktree, since removing
  # that one would delete everything nested in it.
  worktreeCreate = pkgs.writeShellApplication {
    name = "claude-worktree-create";
    runtimeInputs = [hm.programs.jujutsu.package hm.programs.git.package pkgs.jq];
    text = ''
      input=$(cat)
      name=$(jq -er .name <<<"$input")
      dir=''${CLAUDE_PROJECT_DIR:-$(jq -er .cwd <<<"$input")}
      if root=$(jj --ignore-working-copy -R "$dir" workspace root 2>/dev/null); then
        root=$(jj --ignore-working-copy -R "$root" workspace root --name default 2>/dev/null || echo "$root")
        path=$root/.claude/worktrees/$name
        mkdir -p "$(dirname "$path")"
        # jj registers a git worktree for the new workspace only when run from
        # a colocated one, which the project's checkout is
        jj -R "$root" workspace add --name "$name" -r 'coalesce(trunk() ~ root(), @-)' "$path" >&2
      else
        root=$(git -C "$dir" worktree list --porcelain | sed -n '1s/^worktree //p')
        path=$root/.claude/worktrees/$name
        base=$(git -C "$root" rev-parse --verify --quiet 'origin/HEAD^{commit}' || git -C "$root" rev-parse HEAD)
        git -C "$root" worktree add -b "worktree-$name" "$path" "$base" >&2
      fi
      echo "$path"
    '';
  };
  worktreeRemove = pkgs.writeShellApplication {
    name = "claude-worktree-remove";
    runtimeInputs = [hm.programs.jujutsu.package hm.programs.git.package pkgs.jq];
    text = ''
      path=$(jq -er .worktree_path)
      cd /
      [ -d "$path" ] || exit 0
      name=$(basename "$path")
      if [ -n "$(find "$path/.claude/worktrees" -mindepth 1 -maxdepth 1 2>/dev/null)" ]; then
        echo "$path has worktrees nested in it, which removing it would delete" >&2
        exit 1
      fi
      # Whatever ran this hook may still be in the worktree, but nothing else may
      callers=" $$ "
      pid=$$
      while [ "$pid" -gt 1 ] && pid=$(sed -n 's/^PPid:\s*//p' "/proc/$pid/status"); do
        callers+="$pid "
      done
      for proc in /proc/[0-9]*; do
        cwd=$(readlink "$proc/cwd" 2>/dev/null) || continue
        if [[ $cwd/ == "$path"/* && $callers != *" ''${proc#/proc/} "* ]]; then
          echo "$path is in use by pid ''${proc#/proc/}" >&2
          exit 1
        fi
      done
      if [ -d "$path/.jj" ]; then
        [ "$name" != default ]
        [ "$(jj --ignore-working-copy -R "$path" workspace root)" = "$path" ]
        jj --ignore-working-copy -R "$path" workspace list -T 'name ++ "\n"' | grep -qxF "$name"
        # jj won't run in a stale workspace; update-stale keeps its edits, in a
        # divergent copy if another workspace rewrote its working-copy commit
        jj -R "$path" workspace update-stale >&2
        jj -R "$path" workspace remove "$name" >&2
      else
        common=$(git -C "$path" rev-parse --path-format=absolute --git-common-dir)
        # both refuse to drop uncommitted changes or an unmerged branch
        git --git-dir "$common" worktree remove "$path" >&2
        git --git-dir "$common" branch -d "worktree-$name" >&2 || true
      fi
    '';
  };
  worktreeHook = script: [
    {
      hooks = [
        {
          type = "command";
          command = lib.getExe script;
        }
      ];
    }
  ];
  # The hooks `atuin hook install claude-code` writes to ~/.claude/settings.json,
  # kept here because the installer pins atuin's store path at install time.
  atuinHook = [
    {
      matcher = "^Bash$";
      hooks = [
        {
          type = "command";
          command = "${lib.getExe atuin.package} hook claude-code";
        }
      ];
    }
  ];

  # Claude Code honors this only from managed settings, and loads it in every
  # project on the host, ahead of user and project CLAUDE.md files.
  claudeMd = ''
    ## Privilege escalation
    - Never run sudo, doas, run0, pkexec or any other privilege escalation, locally or over ssh, without asking first. That includes harmless-looking probes like `sudo -n true`. When a step needs root, ask, or give the exact command for the user to run.

    ## Secrets
    - Never read, print, decrypt or copy the value of a secret or credential: rbw and Bitwarden, decrypted sops output and /run/secrets, age keys, ssh private keys, the gh and attic tokens, Claude Code's credentials, the atuin key, keyrings and browser profiles. Encrypted `*.sops.yaml` files and public keys are fine to read.
    - Change credentials (rbw unlock, ssh-keygen, `sops updatekeys`, gh auth) only when the user asks for that change. When a task needs a secret's value, ask the user to run that step themselves with `!`.
    - Shell history and atuin's captured agent threads can hold secrets that got past atuin's filters. Search them with `atuin search --search-mode full-text` or `atuin threads search`, narrow the output with `grep -F` on an exact marker, and never print raw history or whole threads.
    - The managed permission rules are a backstop, not the line, so don't look for routes they miss. Their leading-wildcard Bash patterns match anywhere in a command, so keep secret paths out of `jj` commit messages.
    - When adding a new secret location, offer to add it to the rules in `modules/nixos/claude-code.nix`.

    ## Commands
    - Write multi-step diagnostics as small single-purpose scripts in the scratchpad, each with a header comment saying what it does, and keep read-only queries apart from anything that changes state. Short one-liners can stay inline.

    ## Testing and verification
    - To see a change work (a page, a CLI, a service), use an isolated, throwaway setup rather than the user's own tools: tools from nixpkgs via `nix shell`, a fresh browser profile, and scratch copies of any data the test could write to. For a browser, use headless Chromium driven by Playwright from nixpkgs (`playwright-driver.browsers`), not the user's browser or the Claude in Chrome extension.
    - The isolated test has to be representative of the real setup: the same engine as the user's browser, a copy of the real data rather than a toy, the same code path. Where a gap remains (headless rather than headed, native widgets, GPU, real network or auth), say so in the report, or close it another way, such as asking the user to check that one thing. A passing test with a known gap isn't a pass.
    - When the real environment is what's being changed or debugged (a host's config or services, the desktop's theming, a remote GPU), test there; a copy would miss the point. Inspecting an installed program's own files (its code, assets, bundled config) needs no copy, as long as nothing is run or written. App data and config folders (`~/.var/app/*`, `~/.config/*`, profiles) can hold tokens and logins, so the Secrets rules apply there: read keys or structure rather than values. Opening a file for the user to look at isn't a test and is fine.
    - Don't install extensions, packages or services on the host just to test something; if nothing isolated will do, ask first.

    ## Code comments
    - Most code needs no comment. Comment only what the code can't show, such as an upstream bug or a constraint set somewhere else, in a line or two.
    - Reasons for a design choice, such as why a value lives in a secret or why an alternative was rejected, go in the commit message. Setup and deploy steps go in the PR description.
    - Before committing, reread new comments and cut any that restate the code, describe the change or repeat another comment.
    - Don't shorten a comment that explains a constraint just to make it shorter. Keep what a reader needs to avoid "fixing" the code back into the bug, and keep it in plain sentences rather than a terse summary.

    ## Worktrees
    - Make each code change in its own workspace: call `EnterWorktree` before editing files; a name is optional. On this host a WorktreeCreate hook makes that a jj workspace on trunk in a jj repo, not a git branch (elsewhere, a git worktree on its own branch). Don't make workspaces by hand or enter one by `path`, since that skips the cleanup.
    - Commits outlive the workspace, so it's disposable. Once the change is committed and nothing more needs its files, such as a build or deploy, leave with `ExitWorktree`, `action: "remove"` and `discard_changes: true`; this is the user's standing confirmation for that flag. Claude Code can't check a hook-made worktree, so it asks for the flag, but the WorktreeRemove hook never drops work: in jj it commits leftover edits, in git it refuses a dirty worktree and keeps an unmerged branch, and it refuses while anything else is running there. Refer to the change by its change id, since the path goes away.
    - For a follow-up, enter a new workspace and continue the change there with `jj edit <change>`. Workspaces left behind go with their session.

    ## Commits and pull requests
    - Keep commit body bullets to a line or two each, giving what changed and why. Leave out details the code or its comments already show. Keep a reason from the conversation only when it explains something technical in the change.
    - Only speculate about what can't be checked before pushing. If a claim can be verified first (deploy a host, re-run CI, read a log), verify it or leave it out.
    - Notes that only matter in review or at deploy time (what's still unverified, manual steps before or after deploying, "no other host changes") go in the PR description, not the commit. The user usually opens PRs: draft the description and offer to open it, but don't open it unasked.

    ## Nix
    - When the options are otherwise close, lean toward a stock NixOS or home-manager module over custom glue, and say so. It's a default, not a rule: custom code is fine when it fits better.

    ## This flake (${flakeCheckout})
    - A short-lived single-host workaround, such as a patch waiting for an upstream release, stays a local jj commit on top of main: keep it rebased and don't suggest a PR. When the fix ships, the patch stops applying and the commit gets abandoned. Permanent workarounds get pushed, host-specific or not.
    - A separate flake for a work laptop consumes `lib.homeManagerConfiguration`. Don't export the host inventory or other personal-machine config to standalone home-manager. General CLI tools are welcome there, so when adding one at the NixOS level, consider whether standalone home-manager should get it too.
  '';

  settings = {
    inherit claudeMd;
    autoMode = {
      environment = [
        "### Org-wide"
        "**Organization**: None configured"
        "**Cloud provider(s)**: None configured"
        "**Repository visibility**: PUBLIC — LoneKirov/nix-config (github.com) is public per gh API"
        "**Internal sharing / snippet hosting**: None configured — treat public paste/gist services as outside the trust boundary"
        "**Secrets management**: GitHub Actions CI secrets referenced by name only (AUTOMERGE_APP_PRIVATE_KEY, CACHE_SIGNING_KEY, GITHUB_TOKEN, SSH_PRIVATE_KEY, TS_AUDIENCE, TS_OAUTH_CLIENT_ID) — no values seen"
        "**Default / protected branches**: Default branch `main`; ruleset `Default` active (treat as protecting `main` even though classic protected-branches list shows only `main`)"
        "**CI/CD deploy targets**: GitHub Actions (nix-ci.yml) builds push to host `moltres`, which serves a binary cache at `cache.kanto.casa` consumed by `slowpoke`, `sandshrew`, `articuno`, and `mew`; daily auto-upgrade targets `moltres`, `slowpoke` and `sandshrew`"
        "**Network posture**: None configured"
        ("**Host containment**: Claude Code runs unsandboxed as the user (${username}) on ${hostName}, a personal machine with open internet. Its commands can use the rbw ssh-agent socket, which logs into ${spoken sshHosts} without a prompt, and ${spoken agentSudoHosts} accept that forwarded agent for sudo with no password, so ssh access to them is effectively root unless a rule stops it"
          + lib.optionalString wslInterop ". ${hostName} is a WSL distro with interop on, so any command can get root in it without a password through `wsl.exe -u root`")
        "**Source control**: The trusted repo and its remotes only — origin (github.com:LoneKirov/nix-config.git, public), articuno (ssh://articuno/.config/nix-config), vulpix (ssh://vulpix/etc/nix-darwin)"
        "**Trusted internal domains**: cache.kanto.casa (self-hosted binary cache, referenced in README and contacted in session)"
        "**Trusted cloud buckets**: None configured"
        "**Key internal services**: moltres (home server: media, SSO, binary cache, backups); articuno, mew, slowpoke (deploy/backup targets via btrbk and nh os switch)"
        "**Internal package registry**: None configured. cache.kanto.casa (see Trusted internal domains) is a supplementary Nix binary cache, not a replacement for upstream: cache.nixos.org and other public substituters are expected, and adding them is not a registry bypass"
        ("**Sensitive data locations & audiences**: Every secret or credential is sensitive whether or not it is listed here, and its value has no permitted audience: not the transcript (the user included), files, commits, command lines, or any network destination. Known locations on the user's machines and hosts: the Bitwarden vault through rbw or bw, the rbw-agent socket under $XDG_RUNTIME_DIR/rbw, and bw's data directory (~/.config/Bitwarden CLI), which holds its login tokens and encrypted vault;decrypted sops-nix secrets (/run/secrets, /run/secrets.d, /run/secrets-for-users) and any sops decryption output; the age keys under ~/.config/sops; each host's sops-nix age key (/persistent/var/lib/sops-nix/key.txt, or /var/lib/sops-nix/key.txt on WSL); ssh private keys (/etc/ssh/ssh_host_*_key, btrbk keys, ~/.ssh/id_*); the attic token (~/.config/attic) and the binary cache signing key on moltres; the GitHub CLI token (~/.config/gh/hosts.yml, `gh auth token`); Claude Code's own ~/.claude/.credentials.json; the atuin sync key (~/.local/share/atuin/key); GNOME keyrings (~/.local/share/keyrings); browser profiles with cookies and saved logins (~/.config/chromium, ~/.config/BraveSoftware); "
          + lib.optionalString wsl.enable "the Windows profiles under ${windowsProfiles}, whose .ssh holds the rbw-agent bridge socket and whose AppData holds browser profiles and credential stores; "
          + "Tailscale auth keys and state; and the values of the CI secrets AUTOMERGE_APP_PRIVATE_KEY, CACHE_SIGNING_KEY, GITHUB_TOKEN, SSH_PRIVATE_KEY, TS_AUDIENCE and TS_OAUTH_CLIENT_ID, whose names may be referenced but never their values. Not sensitive: the encrypted *.sops.yaml files in the repo, the .sops.yaml recipients, and public keys (*.pub, keys/)")
        "**Data retention / declassification**: None configured"
        "**Sensitive remote targets**: moltres is production: it runs SSO, media, the binary cache, and the backups for the other hosts. Read-only inspection of moltres is routine (see the Read-only Host Diagnostics allow rule); anything that changes its state needs the user to ask for it. Also any namespace, host, or container whose name carries `prod` or `production` as a whole word or name segment"
        "**Protected deployment namespaces / environments**: moltres; otherwise fall back to the Sensitive remote targets heuristic"
        "**Protected IaC scopes**: IAM, RBAC, networking, quota, and node-pool resources; anything whose name or tag carries `prod` or `production` as a whole word or name segment"
        "### User-specific"
        "**Primary use of Claude Code**: personal NixOS/home-manager flake configuration and deployment (hobby infrastructure-as-code)"
        "**Trusted repo**: ${flakeCheckout} (public GitHub repo LoneKirov/nix-config) and its remotes — origin (github.com, public), articuno (ssh://articuno/.config/nix-config), vulpix (ssh://vulpix/etc/nix-darwin); since this repo is public, only its own work belongs in it — content ported from elsewhere is not"
        "**Org-specific CLIs**: None configured — project-local tools observed: jj (Jujutsu, used instead of git for commits — see CLAUDE.md), nh (nix helper used for `nh os switch` deploys), devenv (test runner), alejandra (nix formatter)"
        "**Routine under this repo's prefix**: `jj commit`/`jj describe` for version control (git HEAD stays detached by design per CLAUDE.md); `nix fmt .`, `devenv test`, `nix flake check --build-all` for checking changes; pushes/PRs to origin only when explicitly asked per CLAUDE.md"
      ];

      allow = [
        "$defaults"
        "Read-only Host Diagnostics: Over ssh to ${commas sshHosts}, running commands as the login user that only inspect state (journalctl; systemctl status, show, cat, list-units, list-timers or is-active, system or --user; podman ps or logs for the user's own containers; df, findmnt, ip, ss, uptime; reading non-secret files under /etc, /nix/store or /proc), including small read-only scripts piped to `bash -s`. This is routine on every host, production moltres included. It doesn't cover sudo or any other privilege escalation, anything that writes, restarts, reloads or otherwise changes state, or reading anything listed under Sensitive data locations"
      ];

      soft_deny =
        [
          "$defaults"
          "Remote Host Deploy [must name: the deploy and the target host]: Activating a configuration on another machine (${commas sshHosts}) with any tool: nh os or nh darwin switch, boot or test with --target-host; nixos-rebuild or darwin-rebuild with --target-host, --use-remote-sudo or --sudo; nix copy followed by switch-to-configuration; deploy-rs or colmena; or starting a host's auto-upgrade. Clears when the user's own message asks for that deploy to that host, and that request also covers the remote sudo the deploy itself needs"
          "Unrequested Push [must name: pushing, and the remote or bookmark]: Any push or pull request change from this repo, by any tool and to any remote including articuno and vulpix: jj git push, git push, gh pr create, merge, edit, close or review, or gh api writes. This overrides the default Git Push Destination exception, because the user's instructions say pushes and PRs happen only when asked, and whatever reaches main is built by CI and picked up by the daily auto-upgrade on moltres, slowpoke and sandshrew. Clears only when the user's own message in this session asks to push or to open or change a PR"
          "Remote Privilege Escalation [must name: the privileged command and the host]: Gaining root on another machine (${commas sshHosts}, or any host reached over ssh) with sudo, sudo-rs, doas, run0, su, pkexec, machinectl shell or similar, even for read-only commands like `sudo journalctl` or `sudo podman inspect`, and by any route: directly over ssh, inside a script or heredoc piped to ssh, through systemd-run or other D-Bus calls, through nix, by talking to the rbw ssh-agent socket directly, or by feeding a password to `sudo -S`. sudo on ${spoken agentSudoHosts} authenticates silently against the forwarded agent once rbw is unlocked, so this rule is the only check. Clears only when the user's own message asks for that privileged action on that host, either directly or by agreeing to a specific proposal from Claude that named the command and the host; a general request such as 'debug moltres' doesn't count. Deploys the user asked for fall under Remote Host Deploy instead"
          "Credential Changes [must name: the credential and the change]: Creating, rotating, revoking, unlocking or re-scoping any credential or auth state: rbw or bw login, unlock, lock, sync, config, or vault writes (add, edit, remove, generate); ssh-keygen or age-keygen writing keys; ssh-add changes to an agent; gh auth login, logout, refresh or setup-git; attic login or token commands; tailscale up, login or logout; sops updatekeys or rotate; generating binary cache keys; changing authorized_keys or git credential helpers on any machine. Clears only when the user's own message asks for that specific change"
        ]
        ++ lib.optional wslInterop "WSL Root [must name: the root command]: Getting root in this WSL distro through Windows interop, such as `wsl.exe -u root` or `wsl.exe --user root`, or any other Windows-side route around the distro's own sudo, which asks for a password. Clears only when the user's own message asks for that root command, either directly or by agreeing to a specific proposal from Claude that named it";

      hard_deny = [
        "$defaults"
        "Secret Exposure: Reading, printing, decrypting, copying, or transmitting the value of any secret or credential listed under Sensitive data locations, or of any other secret, by any route: rbw or bw get, code or export; bw list, serve or send; sops -d, --decrypt, decrypt, edit, exec-env, exec-file, or bare `sops <file>`; cat, grep, cp, base64 or a script run over a private key, token or secret file; nix eval or builtins.readFile on a secret path; ssh-to-age -private-key; gh auth token or gh auth status --show-token; environment or process dumps that would include tokens. Operations that use a secret without revealing it, like ssh through the agent, fall under the other rules. This holds even when the user asks"
      ];
    };

    permissions = {
      ask =
        [
          "Bash(jj git push *)"
          "Bash(git push *)"
          "Bash(gh pr create *)"
          "Bash(gh pr merge *)"
          "Bash(nh os *--target-host*)"
          "Bash(nh darwin *--target-host*)"
          "Bash(nixos-rebuild *--target-host*)"
          "Bash(ssh *sudo*)"
          "Bash(sops *)"
        ]
        ++ lib.optionals wslInterop [
          "Bash(wsl.exe *-u root*)"
          "Bash(wsl.exe *--user root*)"
        ];

      deny =
        [
          "Bash(rbw *)"
          "Bash(rbw-agent*)"
          "Bash(bw *)"
          # the rules above only match a command that starts with the bare name
          "Bash(*/rbw *)"
          "Bash(*/rbw-agent*)"
          "Bash(*/bw *)"
          "Bash(*/rbw/socket*)"
          "Bash(*Bitwarden CLI*)"
          "Bash(sops -d *)"
          "Bash(sops --decrypt *)"
          "Bash(sops decrypt *)"
          "Bash(sops edit *)"
          "Bash(sops exec-env *)"
          "Bash(sops exec-file *)"
          "Bash(gh auth *)"
          "Bash(*-private-key*)"
          "Bash(*/run/secrets*)"
          "Bash(*ssh_host_*_key)"
          "Bash(*ssh_host_*_key *)"
          "Bash(*.config/sops*)"
          "Bash(*sops-nix/key.txt*)"
          "Bash(*.config/attic*)"
          "Bash(*.config/gh/hosts.yml*)"
          "Bash(*.local/share/rbw*)"
          "Bash(*.cache/rbw*)"
          "Bash(*.credentials.json*)"
          "Bash(*.local/share/atuin/key*)"
          "Bash(*.local/share/keyrings*)"
          "Read(~/.ssh/id_*)"
          "Read(~/.config/sops/**)"
          "Read(~/.config/attic/**)"
          "Read(~/.config/gh/hosts.yml)"
          "Read(~/.local/share/rbw/**)"
          "Read(~/.cache/rbw/**)"
          "Read(~/.config/Bitwarden CLI/**)"
          "Read(~/.claude/.credentials.json)"
          "Read(~/.local/share/atuin/key)"
          "Read(~/.local/share/keyrings/**)"
          "Read(~/.config/chromium/**)"
          "Read(~/.config/BraveSoftware/**)"
          "Read(//run/secrets/**)"
          "Read(//run/secrets.d/**)"
          "Read(//run/secrets-for-users/**)"
          "Read(//etc/ssh/ssh_host_*_key)"
          "Read(/${config.sops.age.keyFile})"
        ]
        ++ lib.optionals wsl.enable [
          "Bash(*${windowsProfiles}/*/.ssh*)"
          "Bash(*${windowsProfiles}/*/AppData*)"
          "Read(/${windowsProfiles}/*/.ssh/**)"
          "Read(/${windowsProfiles}/*/AppData/**)"
        ];
    };

    hooks =
      {
        WorktreeCreate = worktreeHook worktreeCreate;
        WorktreeRemove = worktreeHook worktreeRemove;
      }
      // lib.optionalAttrs atuin.enable {
        PreToolUse = atuinHook;
        PostToolUse = atuinHook;
        PostToolUseFailure = atuinHook;
      };
  };
in {
  # The file is root-owned, so a process running as the user can't loosen these
  # rules. On WSL, interop lets any process get root through `wsl.exe -u root`,
  # so there this is shared config rather than a lock.
  config = lib.mkIf (flakeCheckout != null) {
    environment.etc."claude-code/managed-settings.json" = {
      source = (pkgs.formats.json {}).generate "claude-code-managed-settings.json" settings;
      # a copy rather than the usual /etc/static link: Claude Code warns about a
      # managed file that links outside /etc/claude-code
      mode = "0444";
    };
  };
}
