# sudo on a headless host takes a key from the forwarded ssh agent
# (modules/nixos/pam.nix), which is how deploys get root there, and only a key
# authorized for the user. Hosts with no user password, such as sandshrew,
# rely on it alone.
{hostPkgs, ...}: let
  sshKeys = import "${hostPkgs.path}/nixos/tests/ssh-keys.nix" hostPkgs;
in {
  name = "remote-sudo";

  nodes = {
    server = {
      imports = [./host.nix];
      user.sshKey = sshKeys.snakeOilPublicKey;
    };
    passwordless = {
      imports = [./host.nix];
      user = {
        sshKey = sshKeys.snakeOilPublicKey;
        passwordSopsFile = null;
      };
    };
    client = {};
  };

  testScript = ''
    start_all()
    server.wait_for_unit("sshd.service")
    passwordless.wait_for_unit("sshd.service")
    # logins authenticate through the first agent, holding the user's key
    client.succeed(
        "install -m600 ${sshKeys.snakeOilPrivateKey} /tmp/user-key",
        "ssh-agent -a /tmp/agent",
        "SSH_AUTH_SOCK=/tmp/agent ssh-add /tmp/user-key",
        "ssh-agent -a /tmp/unauthorized",
        "ssh-keygen -q -t ed25519 -N ''' -f /tmp/unauthorized-key",
        "SSH_AUTH_SOCK=/tmp/unauthorized ssh-add /tmp/unauthorized-key",
    )
    # sudo-rs's -n refuses before PAM runs; without a terminal, a password
    # prompt fails instead
    sudo = "'sudo true </dev/null || echo refused'"

    for host in ["server", "passwordless"]:
        # -n keeps ssh off the stdin of the driver's shell
        ssh = f"SSH_AUTH_SOCK=/tmp/agent ssh -n -o BatchMode=yes -o StrictHostKeyChecking=accept-new kirov@{host}"

        with subtest(f"{host}: sudo takes the user's key from the forwarded agent"):
            assert client.succeed(f"{ssh} -A {sudo}") == ""

        with subtest(f"{host}: sudo needs the agent forwarded"):
            assert client.succeed(f"{ssh} {sudo}").strip() == "refused"

        with subtest(f"{host}: sudo ignores agent keys not authorized for the user"):
            assert client.succeed(f"{ssh} -o ForwardAgent=/tmp/unauthorized {sudo}").strip() == "refused"
  '';
}
