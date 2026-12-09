{
  description = "Alkshell: modular desktop shell for NixOS + Hyprland, built on Quickshell";

  inputs = {
    # Only used for `packages`, `nix run` and `checks` (FR-DIST-05).
    # The Home Manager module builds Alkshell with the consumer's pkgs.
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.05";

    # Only used by `checks` to evaluate the Home Manager module.
    home-manager = {
      url = "github:nix-community/home-manager/release-26.05";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    {
      self,
      nixpkgs,
      home-manager,
    }:
    let
      systems = [ "x86_64-linux" ];
      forAllSystems = f: nixpkgs.lib.genAttrs systems (system: f nixpkgs.legacyPackages.${system});
    in
    {
      packages = forAllSystems (pkgs: {
        default = pkgs.callPackage ./nix/package.nix { };
      });

      homeManagerModules.default = import ./nix/hm-module.nix;

      checks = forAllSystems (
        pkgs:
        import ./nix/checks.nix {
          inherit pkgs home-manager;
          alkshell = self.packages.${pkgs.stdenv.hostPlatform.system}.default;
          hmModule = self.homeManagerModules.default;
          src = ./.;
        }
      );

      formatter = forAllSystems (pkgs: pkgs.nixfmt-tree);
    };
}
