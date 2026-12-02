# Unimus NixOS Flake

This flake provides:

- a NixOS module for `services.unimus.server`
- a NixOS module for `services.unimus.core`
- an optional nginx reverse proxy for the server UI
- a helper for packaging the official upstream JARs
- package outputs for `unimus` and `unimus-core`

## Upstream JARs

- Unimus `2.10.0`: `https://download.unimus.net/unimus/2.10.0/Unimus.jar`
- Unimus Core `2.10.0`: `https://download.unimus.net/unimus-core/2.10.0/Unimus-Core.jar`

Pinned hashes:

- `Unimus.jar`: `sha256-AqnOt3+TKVZlvMWX5Kk8uAi+U83WUzGEx6BRdg0vxsI=`
- `Unimus-Core.jar`: `sha256-CVUIjoD1SkWHGFfcFBKAYzMq8GtD7KNO3Sri19WPB3s=`

## Flake Usage

This flake pins `nixpkgs` to `nixos-26.11`. The consuming configuration can choose its own `nixpkgs` input, as shown below.

Per-system outputs are exposed for `aarch64-darwin`, `aarch64-linux`, and `x86_64-linux`.

```nix
{
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    unimus.url = "path:/home/basn/git/unimus";
  };

  outputs = { nixpkgs, unimus, ... }: {
    nixosConfigurations.host = nixpkgs.lib.nixosSystem {
      system = "x86_64-linux";
      modules = [
        unimus.nixosModules.default
        ./configuration.nix
      ];
    };
  };
}
```

## Package Helper

The flake also exposes:

- `packages.<system>.unimus`
- `packages.<system>.unimus-core`
- overlay `overlays.unimus`

So if you apply the overlay you can use `pkgs.unimus` and `pkgs.unimus-core` directly, in the same style as your `wazuh.nix` repo.

The helper in [pkgs/mk-unimus-package.nix](/home/basn/git/unimus/pkgs/mk-unimus-package.nix) wraps a JAR and creates a launcher equivalent to:

```sh
java $JAVA_OPTS -jar <packaged-jar> "$@"
```

Example:

```nix
{
  nixpkgs.overlays = [ unimus.overlays.default ];

  services.unimus.server.package = pkgs.unimus;
}
```

## Main Options

Shared options on both `services.unimus.server` and `services.unimus.core`:

- `enable`: start the service
- `package`: packaged JAR wrapper, required when enabled
- `user`, `group`: system user/group for the unit
- `listenAddress`, `port`, `extraPorts`: bind and firewall-related settings
- `stateDir`, `logDir`, `configDir`: runtime directories
- `properties`: literal key/value entries written into the generated properties file
- `propertiesFromFiles`: property values loaded from files at service start
- `javaProperties`: converted to `-Dkey=value` inside `JAVA_OPTS`
- `javaOpts`: extra JVM flags
- `environment`: extra service environment variables
- `args`: extra command-line args passed to the launcher
- `certificateFile`, `certificateKeyFile`: convenience Java-property file paths

Server-only options:

- `openFirewall`
- `listenAddressProperty`
- `portProperty`
- `mcp.enable`
- `reverseProxy.*`

Core-specific defaults differ mainly in paths and port handling:

- service name: `unimus-core`
- state dir: `/var/lib/unimus-core`
- log dir: `/var/log/unimus-core`
- config dir: `/etc/unimus-core`

## Model Context Protocol (MCP)

[Unimus 2.10.0 enables its built-in MCP server by default upstream](https://blog.unimus.net/unimus-mcp-and-ai-agents/).
This module instead defaults `services.unimus.server.mcp.enable` to `false` and passes
`-Dnetcore.mcp.server.enabled=false` to Java when running with MCP disabled.

**Unimus server 2.10.0 cannot start with MCP disabled.** The upstream JAR still
loads its MCP web configuration when the published JVM flag disables the bean
that configuration requires. With a server package reporting version `2.10.0`,
NixOS rejects the enabled service at evaluation time unless you opt in to MCP.
The module never enables it automatically.

If you must keep MCP off, stay on a known-good server release such as `2.9.1`
(which predates MCP), or move to an upstream release confirmed to fix startup
with MCP off. `2.9.1` does not include the [security fixes in 2.10.0](https://blog.unimus.net/release-overview-unimus-2-10-0/).
The pinned `pkgs.unimus` in this flake is `2.10.0`; for `2.9.1`,
use a previously pinned package or wrap the official `2.9.1` JAR as shown in
[`tests/jars-vm.nix`](tests/jars-vm.nix). If you have already upgraded an existing
installation, do not start an older server against an upgraded database; follow
upstream rollback guidance and restore a matching pre-upgrade backup if needed.

If enabling MCP is acceptable, opt in explicitly:

```nix
{
  services.unimus.server.mcp.enable = true;
}
```

Use this option instead of setting `netcore.mcp.server.enabled` manually in JVM
options. Custom server launchers must forward `JAVA_OPTS` to Java before `-jar`.
This setting only affects the Unimus server; it does not change Core, firewall
rules, or reverse proxy configuration.

Create MCP access tokens in the Unimus UI, outside Nix. Grant each token only
the permissions it needs, and keep tokens out of Nix configuration and the Nix
store. Read-only MCP access can still expose sensitive network data.

## Secrets From Files

`propertiesFromFiles` is intended for secrets managed by `sops-nix` or any other mechanism that exposes decrypted values as files.

Example with `sops-nix`:

```nix
{
  sops.secrets."unimus/database-password" = { };

  services.unimus.server = {
    enable = true;
    package = pkgs.unimus;

    properties = {
      "database.type" = "POSTGRESQL";
      "database.host" = "127.0.0.1";
      "database.port" = 5432;
      "database.name" = "unimus";
      "database.user" = "unimus";
    };

    propertiesFromFiles = {
      "database.password" = config.sops.secrets."unimus/database-password".path;
    };
  };
}
```

The file contents are read during `preStart` and appended into the generated properties file. Use this only for properties whose value is the secret itself, such as `database.password`; do not use it for properties that expect a file path.

## Offline Licensing

Offline licensing uses a Spring profile. Pass it as an application argument so it is supplied after the JAR path:

```nix
{
  services.unimus.server.args = [
    "--spring.profiles.active=offline-licensing"
  ];
}
```

`license.key` expects the path to a license file. Stage a SOPS-managed license at a stable path, then set the property to that path:

```nix
{ config, lib, ... }:
{
  services.unimus.server.properties."license.key" =
    "/etc/unimus/license.key";

  systemd.services.unimus.preStart = lib.mkAfter ''
    install -m0640 -o unimus -g unimus \
      ${config.sops.secrets.UNIMUS_LICENSE_KEY.path} \
      /etc/unimus/license.key
  '';
}
```

The offline license must be issued for Offline Mode by Unimus. If replacing an existing license, preserve its previous path where possible and confirm the key change in the Unimus UI.

## Examples

### Server

This example uses the packaged `2.10.0` server and explicitly enables MCP.
For an MCP-off deployment, choose a compatible server package as described above.

```nix
{
  services.unimus.server = {
    enable = true;
    package = pkgs.unimus;
    mcp.enable = true;

    port = 8085;
    openFirewall = true;

    properties = {
      "database.type" = "POSTGRESQL";
      "database.host" = "127.0.0.1";
      "database.port" = 5432;
      "database.name" = "unimus";
      "database.user" = "unimus";
    };

    javaOpts = [
      "-Xms256m"
      "-Xmx1024m"
    ];
  };
}
```

### Core

```nix
{
  services.unimus.core = {
    enable = true;
    package = pkgs.unimus-core;

    properties = {
      "unimus.address" = "10.10.10.10";
      "unimus.port" = 5509;
      "unimus.access.key" = "replace-with-core-key";
    };
  };
}
```

### Server With Nginx

With the packaged `2.10.0` server, enabling MCP also exposes its endpoint through
the default catch-all reverse proxy. Use this example only if that is acceptable.

```nix
{
  services.unimus.server = {
    enable = true;
    package = pkgs.unimus;
    mcp.enable = true;

    listenAddress = "127.0.0.1";
    port = 8085;

    reverseProxy = {
      enable = true;
      hostName = "unimus.example.com";
      forceSSL = true;

      # Choose one certificate source:

      # ACME managed on this host
      enableACME = true;

      # Or reuse another ACME host
      # useACMEHost = "example.com";

      # Or use your own certificate files
      # sslCertificate = "/var/lib/acme/unimus.example.com/fullchain.pem";
      # sslCertificateKey = "/var/lib/acme/unimus.example.com/key.pem";

      # Optional extra nginx config
      # extraConfig = ''
      #   client_max_body_size 64m;
      # '';
    };
  };
}
```

## Tests

Run the flake checks with `nix flake check --keep-going -L`.

Available test coverage:

- [tests/nixos.nix](/home/basn/git/unimus/tests/nixos.nix)
  Covers the NixOS module with fake server/core services and nginx, including `propertiesFromFiles`.
  Uses the packaged launcher with fake Java to verify JVM and application argument order, explicit
  MCP default-off and opt-in flags, and the absence of an MCP flag on Core.
  At evaluation time it also checks the `2.10.0` startup diagnostic with default or explicit MCP
  off and verifies that opt-in, other server versions, Core, and disabled services are unaffected.
- [tests/jars-vm.nix](/home/basn/git/unimus/tests/jars-vm.nix)
  Boots the real upstream server JARs through the module with `2.10.0` and MCP explicitly on,
  and `2.9.1` with the default off. Checks that both serve the web UI and keep running without
  systemd restarts, that the enabled MCP endpoint rejects unauthenticated requests, and that the
  standalone Core JAR still prints its version banner.
