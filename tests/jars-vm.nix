{
  pkgs ? import <nixpkgs> { },
}:
let
  unimusModule = import ../modules/unimus.nix;
  unimusPackage = pkgs.callPackage ../pkgs/unimus.nix { };
  unimusCorePackage = pkgs.callPackage ../pkgs/unimus-core.nix { };
  legacyServerPackage = pkgs.callPackage ../pkgs/mk-unimus-package.nix {
    pname = "unimus";
    version = "2.9.1";
    jar = pkgs.fetchurl {
      url = "https://download.unimus.net/unimus/2.9.1/Unimus.jar";
      hash = "sha256-j8o5Sw/GDpnd3HVOjSZ5Fwc6S8pLasSNBdvMAYVjhZE=";
    };
    jarName = "Unimus.jar";
  };
  serverNode = {
    imports = [ unimusModule ];
    environment.systemPackages = [ pkgs.curl ];
    virtualisation.memorySize = 2048;
    services.unimus.server = {
      enable = true;
      port = 18085;
    };
  };
in
pkgs.testers.runNixOSTest {
  name = "unimus-jars-vm";

  nodes.mcp = {
    imports = [ serverNode ];
    services.unimus.server = {
      package = unimusPackage;
      mcp.enable = true;
    };
    environment.systemPackages = [ unimusCorePackage ];
  };

  nodes.legacy = {
    imports = [ serverNode ];
    services.unimus.server.package = legacyServerPackage;
  };

  testScript = ''
    start_all()
    url = "http://127.0.0.1:18085"
    ui_ready = (
        f"""status=$(curl --silent --max-time 5 -o /tmp/unimus-ui -w '%{{http_code}}' {url}/)"""
        """ && test "$status" = 200 && grep -iq Unimus /tmp/unimus-ui"""
    )

    with subtest("Real server services are HTTP-ready without a systemd restart"):
        pids = []
        for node, version in ((mcp, "${unimusPackage.version}"), (legacy, "${legacyServerPackage.version}")):
            node.wait_for_unit("unimus.service")
            node.wait_until_succeeds(ui_ready, timeout=120)
            node.succeed(f"journalctl -u unimus.service --no-pager | grep -F 'version {version}'")
            node.succeed("test \"$(systemctl show -p NRestarts --value unimus.service)\" -eq 0")
            pid = int(node.succeed("systemctl show -p MainPID --value unimus.service"))
            assert pid > 0
            pids.append(pid)

        # Observe both units again after more than the module's five-second RestartSec.
        mcp.succeed("sleep 10")
        for node, pid in zip((mcp, legacy), pids):
            node.succeed(ui_ready)
            node.succeed("systemctl is-active --quiet unimus.service")
            node.succeed("test \"$(systemctl show -p NRestarts --value unimus.service)\" -eq 0")
            node.succeed(f"test \"$(systemctl show -p MainPID --value unimus.service)\" -eq {pid}")

    with subtest("The opted-in MCP endpoint requires a token"):
        status = mcp.succeed(f"curl --silent --show-error --max-time 5 -o /dev/null -w '%{{http_code}}' {url}/mcp")
        assert status.strip() == "401", status

    with subtest("The standalone Core JAR prints its version"):
        mcp.succeed("install -d /var/lib/unimus-core /var/log/unimus-core /etc/unimus-core")
        mcp.succeed("timeout --kill-after=5s 15s unimus-core >/tmp/unimus-core.out 2>&1 || true")
        mcp.succeed("grep -Fq 'version ${unimusCorePackage.version}' /tmp/unimus-core.out")
  '';
}
