{
  description = "NixOS flake for native Unimus and Unimus Core services";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";

  outputs =
    {
      self,
      nixpkgs,
    }:
    let
      systems = [
        "aarch64-darwin"
        "aarch64-linux"
        "x86_64-linux"
      ];
      forAllSystems = f: nixpkgs.lib.genAttrs systems (system: f nixpkgs.legacyPackages.${system});
    in
    {
      overlays = {
        unimus = final: prev: {
          mkUnimusPackage = final.callPackage ./pkgs/mk-unimus-package.nix { };
          unimus = final.callPackage ./pkgs/unimus.nix { };
          unimus-core = final.callPackage ./pkgs/unimus-core.nix { };
        };

        default = self.overlays.unimus;
      };

      nixosModules = {
        unimus = import ./modules/unimus.nix;
        default = self.nixosModules.unimus;
      };

      formatter = forAllSystems (pkgs: pkgs.alejandra);

      packages = forAllSystems (pkgs: {
        unimus = pkgs.callPackage ./pkgs/unimus.nix { };
        unimus-core = pkgs.callPackage ./pkgs/unimus-core.nix { };
        default = pkgs.callPackage ./pkgs/unimus.nix { };
      });

      checks = forAllSystems (pkgs: {
        nixos = import ./tests/nixos.nix { inherit pkgs; };
        jars-vm = import ./tests/jars-vm.nix { inherit pkgs; };
      });
    };
}
