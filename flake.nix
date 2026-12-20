{
  description = "Generals Online for the Steam version of C&C Generals - Zero Hour, on Linux (Proton)";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs = { self, nixpkgs }:
    let
      systems = [ "x86_64-linux" ];
      forAll = f: nixpkgs.lib.genAttrs systems (system: f nixpkgs.legacyPackages.${system});
    in
    {
      packages = forAll (pkgs: rec {
        generals-online = pkgs.callPackage ./package.nix { };
        default = generals-online;
      });

      overlays.default = final: _prev: {
        generals-online = final.callPackage ./package.nix { };
      };

      # programs.generals-online.enable = true;  → the command, a menu entry and dock icons
      homeManagerModules.default = import ./nix/hm-module.nix;
    };
}
