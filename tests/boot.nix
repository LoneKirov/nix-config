# A headless host's boot: sops decrypting with the persisted host key during
# activation in the initrd, and the state preservation keeps across a switch
# and a reboot
{
  name = "boot";

  nodes.machine = {pkgs, ...}: {
    imports = [./host.nix];

    # state owned by a service user, as most persisted state is
    users = {
      users.persisted = {
        isSystemUser = true;
        group = "persisted";
      };
      groups.persisted = {};
    };
    systemd.services.persisted = {
      wantedBy = ["multi-user.target"];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        User = "persisted";
        StateDirectory = "persisted";
        StateDirectoryMode = "0700";
        ExecStart = "${pkgs.coreutils}/bin/true";
      };
    };
    persist.directories = ["/var/lib/persisted"];
  };

  testScript = {nodes, ...}: let
    persistent = nodes.machine.persist.mountpoint;
  in ''
    def boot():
        machine.wait_for_unit("multi-user.target")
        failed = machine.succeed("systemctl --failed --no-legend --plain")
        assert failed == "", f"failed units:\n{failed}"

    def owners():
        return machine.succeed("stat -c '%n %U %a' /var/lib/persisted /etc/NetworkManager/system-connections")

    expected_owners = "/var/lib/persisted persisted 700\n/etc/NetworkManager/system-connections root 700\n"

    machine.start()
    boot()

    with subtest("sops decrypts the user's password with the persisted host key"):
        shadow = machine.succeed("getent shadow kirov | cut -d: -f2").strip()
        assert shadow == r"${nodes.machine.vmTest.secrets.user_hashed_password}", shadow

    with subtest("persisted state keeps its owner and mode across a switch"):
        assert owners() == expected_owners, owners()
        machine.succeed("/run/current-system/bin/switch-to-configuration test")
        assert owners() == expected_owners, owners()

    machine.succeed("cmp /etc/machine-id ${persistent}/etc/machine-id")
    machine_id = machine.succeed("cat /etc/machine-id")
    host_keys = machine.succeed("cat ${persistent}/etc/ssh/*.pub")

    machine.shutdown()
    machine.start()
    boot()

    with subtest("machine-id, host keys and owners survive a reboot"):
        assert machine.succeed("cat /etc/machine-id") == machine_id
        assert machine.succeed("cat ${persistent}/etc/ssh/*.pub") == host_keys
        assert owners() == expected_owners, owners()

    with subtest("the previous boot unmounted everything at shutdown"):
        journal = machine.succeed("journalctl -b -1 -o cat --no-pager")
        assert "Reached target System Shutdown" in journal or "Stopped target" in journal, "shutdown isn't in the journal"
        unmount_failures = [line for line in journal.splitlines() if "Failed unmounting" in line or "target is busy" in line]
        assert unmount_failures == [], "\n".join(unmount_failures)
  '';
}
