{
  pkgs ? import <nixpkgs> { },
}:
let
  unimusPackage = pkgs.callPackage ../pkgs/unimus.nix { };
  unimusCorePackage = pkgs.callPackage ../pkgs/unimus-core.nix { };
in
pkgs.testers.runNixOSTest {
  name = "unimus-jars-vm";

  nodes.machine = { ... }: {
    environment.systemPackages = [
      unimusPackage
      unimusCorePackage
    ];
  };

  testScript = ''
    machine.start()
    machine.wait_for_unit("multi-user.target")

    machine.succeed("install -d /var/lib/unimus /var/log/unimus /etc/unimus")
    machine.succeed("timeout 15s env JAVA_OPTS='-Dserver.address=127.0.0.1 -Dserver.port=18085' unimus >/tmp/unimus.out 2>&1 || test $? -eq 124")
    machine.succeed("grep -Fq 'version 2.10.0' /tmp/unimus.out")

    machine.succeed("install -d /var/lib/unimus-core /var/log/unimus-core /etc/unimus-core")
    machine.succeed("timeout 15s unimus-core >/tmp/unimus-core.out 2>&1 || true")
    machine.succeed("grep -Fq 'version 2.10.0' /tmp/unimus-core.out")
  '';
}
