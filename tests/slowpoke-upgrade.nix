# slowpoke upgrades to the system CI records on main's newest commit
# (hosts/slowpoke/upgrade.nix), unless a btrfs scrub is running
# (modules/nixos/btrfs.nix). nixos-rebuild changes have broken the upgrade
# before, so it runs here against a stand-in for GitHub's API, on x86_64 since
# CI has no KVM for aarch64
{hostPkgs, ...}: let
  tls = hostPkgs.runCommand "api-github-com-tls" {nativeBuildInputs = [hostPkgs.openssl];} ''
    mkdir $out
    openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes -days 36500 \
      -subj /CN=api.github.com -addext subjectAltName=DNS:api.github.com \
      -keyout $out/key.pem -out $out/cert.pem
  '';
in {
  name = "slowpoke-upgrade";

  nodes.slowpoke = {lib, ...}: {
    imports = [
      ./host.nix
      ../hosts/slowpoke/nix.nix
      ../hosts/slowpoke/upgrade.nix
    ];

    # the test starts the upgrade itself
    systemd.timers.nixos-upgrade.wantedBy = lib.mkForce [];

    networking.hosts."127.0.0.1" = ["api.github.com"];
    security.pki.certificateFiles = ["${tls}/cert.pem"];
    services.nginx = {
      enable = true;
      virtualHosts."api.github.com" = {
        onlySSL = true;
        sslCertificate = "${tls}/cert.pem";
        sslCertificateKey = "${tls}/key.pem";
        root = "/srv/github";
      };
    };

    # systems for CI to record: one that only switches, one that needs a reboot
    specialisation = {
      switch.configuration.environment.etc.vm-test-specialisation.text = "switch";
      reboot.configuration.boot.initrd.systemd.contents."/etc/vm-test-specialisation".text = "reboot";
    };
  };

  testScript = {nodes, ...}: let
    persistent = nodes.slowpoke.persist.mountpoint;
  in ''
    import json

    def record(path):
        statuses = [] if path is None else [{"context": "system/slowpoke", "description": path}]
        slowpoke.succeed(
            "mkdir -p /srv/github/repos/LoneKirov/nix-config/commits/main",
            f"echo '{json.dumps(statuses)}' > /srv/github/repos/LoneKirov/nix-config/commits/main/statuses",
        )

    def systems():
        return slowpoke.succeed("readlink -f /run/current-system /nix/var/nix/profiles/system").split()

    def reboot_scheduled():
        return slowpoke.execute("test -e /run/systemd/shutdown/scheduled")[0] == 0

    upgrade = "systemctl start nixos-upgrade.service"

    slowpoke.wait_for_unit("multi-user.target")
    slowpoke.wait_for_unit("nginx.service")
    booted = slowpoke.succeed("readlink -f /run/current-system").strip()
    switch = slowpoke.succeed("readlink -f /run/current-system/specialisation/switch").strip()
    reboot = slowpoke.succeed("readlink -f /run/current-system/specialisation/reboot").strip()
    # an installed host has its system profile, which a test VM lacks
    slowpoke.succeed(f"nix-env -p /nix/var/nix/profiles/system --set {booted}")

    with subtest("waits while CI hasn't recorded a system"):
        record(None)
        slowpoke.succeed(upgrade)
        assert systems() == [booted, booted], systems()

    with subtest("refuses a path that isn't a slowpoke system"):
        record("/nix/store/" + "0" * 32 + "-nixos-system-mew-26.11")
        slowpoke.fail(upgrade)
        assert systems() == [booted, booted], systems()

    with subtest("does nothing when already on the recorded system"):
        record(booted)
        slowpoke.succeed(upgrade)
        assert systems() == [booted, booted], systems()

    with subtest("switches to a system with the same kernel and initrd"):
        record(switch)
        slowpoke.succeed(upgrade)
        assert systems() == [switch, switch], systems()
        assert not reboot_scheduled()

    with subtest("skips the upgrade while a btrfs scrub runs"):
        record(reboot)
        # the scrub has to outlast the upgrade's check, and btrfs scrub limit
        # doesn't slow it in these VMs, so the disk's reads are throttled
        drive = next(
            line.split()[0]
            for line in slowpoke.send_monitor_command("info block").splitlines()
            if "empty0.qcow2" in line
        )
        slowpoke.succeed("dd if=/dev/urandom of=${persistent}/scrub-data bs=1M count=32", "sync")
        slowpoke.send_monitor_command(f"block_set_io_throttle {drive} 0 1048576 0 0 0 0")
        # the scrub's background process would otherwise hold the driver's output open
        slowpoke.succeed("btrfs scrub start ${persistent} >/dev/null")
        # until the scrub reports progress, its status has no Status line
        slowpoke.wait_until_succeeds("btrfs scrub status ${persistent} | grep -q 'Bytes scrubbed: *[1-9]'")
        slowpoke.succeed(upgrade)
        assert systems() == [switch, switch], systems()
        slowpoke.succeed("journalctl -b -u nixos-upgrade.service --grep 'btrfs scrub running'")
        slowpoke.succeed("btrfs scrub cancel ${persistent}")
        slowpoke.send_monitor_command(f"block_set_io_throttle {drive} 0 0 0 0 0 0")

    with subtest("boots a system with a new initrd and schedules a reboot"):
        record(reboot)
        slowpoke.succeed(upgrade)
        assert systems() == [switch, reboot], systems()
        assert reboot_scheduled()
        slowpoke.succeed("shutdown -c")
  '';
}
