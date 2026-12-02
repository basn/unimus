{
  pkgs ? import <nixpkgs> { },
}:
let
  unimusModule = import ../modules/unimus.nix;
  mkUnimusPackage = args: pkgs.callPackage ../pkgs/mk-unimus-package.nix args;
  fakeJar = pkgs.writeText "fake.jar" "not used by fake Java";

  fakeUnimusPackage = mkUnimusPackage {
    pname = "unimus";
    jar = fakeJar;
    jre_headless = pkgs.writeShellScriptBin "java" ''
      set -eu

      printf '%s\n' "$@" > "$UNIMUS_STATE_DIR/java-args"
      addr="127.0.0.1"
      port="8085"

      for opt in "$@"; do
        case "$opt" in
          -jar)
            break
            ;;
          -Dserver.address=*)
            addr="''${opt#-Dserver.address=}"
            ;;
          -Dserver.port=*)
            port="''${opt#-Dserver.port=}"
            ;;
        esac
      done

      hostname > "$UNIMUS_STATE_DIR/hostname"

      cat > "$UNIMUS_STATE_DIR/index.html" <<EOF
      fake unimus
      EOF

      exec ${pkgs.python3}/bin/python -m http.server "$port" --bind "$addr" --directory "$UNIMUS_STATE_DIR"
    '';
  };

  fakeUnimusCorePackage = mkUnimusPackage {
    pname = "unimus-core";
    jar = fakeJar;
    jre_headless = pkgs.writeShellScriptBin "java" ''
      set -eu

      mkdir -p "$UNIMUS_STATE_DIR"
      printf '%s\n' "$@" > "$UNIMUS_STATE_DIR/java-args"
      printf 'core alive\n' > "$UNIMUS_STATE_DIR/core-status"

      exec ${pkgs.bash}/bin/bash -c 'trap "exit 0" TERM INT; while true; do sleep 3600; done'
    '';
  };

  serverConfig = {
    enable = true;
    package = fakeUnimusPackage;
    port = 18085;
    listenAddress = "127.0.0.1";
    javaOpts = [ "-Dunimus.test=runtime" ];
    args = [ "application argument" ];
  };
in
(pkgs.testers.runNixOSTest {
  name = "unimus-services";

  nodes.machine = { ... }: {
    imports = [ unimusModule ];

    environment.systemPackages = [ pkgs.curl ];

    environment.etc."unimus-test-secret".text = "super-secret-password\n";

    services.unimus.server = serverConfig // {
      reverseProxy = {
        enable = true;
        hostName = "unimus.test";
        port = 8080;
      };
      propertiesFromFiles = {
        "database.password" = "/etc/unimus-test-secret";
      };
    };

    services.unimus.core = {
      enable = true;
      package = fakeUnimusCorePackage;
      stateDir = "/var/lib/unimus-core";
      logDir = "/var/log/unimus-core";
      configDir = "/etc/unimus-core";
      javaOpts = [ "-Dunimus.test=core" ];
      properties = {
        "unimus.address" = "127.0.0.1";
        "unimus.port" = 18085;
      };
    };
  };

  nodes.mcp = { ... }: {
    imports = [ unimusModule ];
    services.unimus.server = serverConfig // {
      mcp.enable = true;
    };
  };

  testScript = ''
    start_all()
    machine.wait_for_unit("unimus.service")
    machine.wait_for_unit("unimus-core.service")
    machine.wait_for_unit("nginx.service")
    machine.wait_for_open_port(18085)
    machine.wait_for_open_port(8080)

    machine.succeed("test -f /etc/unimus/unimus.properties")
    machine.succeed("test -f /etc/unimus-core/unimus-core.properties")
    machine.succeed("grep -q '^database.password=super-secret-password$' /etc/unimus/unimus.properties")
    machine.succeed("systemctl is-active unimus-core.service")
    machine.succeed("test -f /var/lib/unimus-core/core-status")
    machine.succeed("test -s /var/lib/unimus/hostname")
    machine.succeed("curl -H 'Host: unimus.test' -fsS http://127.0.0.1:8080 | grep -q 'fake unimus'")

    mcp.wait_for_unit("unimus.service")
    mcp.wait_for_open_port(18085)

    for node, enabled in ((machine, "false"), (mcp, "true")):
        assert node.succeed("cat /var/lib/unimus/java-args").splitlines() == [
            "-Dunimus.test=runtime",
            "-Dserver.address=127.0.0.1",
            "-Dserver.port=18085",
            f"-Dnetcore.mcp.server.enabled={enabled}",
            "-jar",
            "${fakeUnimusPackage}/share/unimus/unimus.jar",
            "application argument",
        ]

    assert machine.succeed("cat /var/lib/unimus-core/java-args").splitlines() == [
        "-Dunimus.test=core",
        "-jar",
        "${fakeUnimusCorePackage}/share/unimus-core/unimus-core.jar",
    ]
  '';
})
