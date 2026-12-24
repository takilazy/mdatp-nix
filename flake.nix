{
  description = "Microsoft Defender for Endpoint on NixOS";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";
  };

  outputs =
    { self, nixpkgs }:
    let
      system = "x86_64-linux";

      pkgs = import nixpkgs {
        inherit system;
        config.allowUnfree = true;
        overlays = [ self.overlays.default ];
      };
    in
    {
      overlays.default = final: prev: {
        mdatp = final.callPackage ./package.nix { };
      };

      packages.${system} = {
        inherit (pkgs) mdatp;
        default = pkgs.mdatp;
      };

      nixosModules.default = import ./module.nix;
      nixosModules.microsoft-defender = self.nixosModules.default;

      checks.${system} = {
        inherit (pkgs) mdatp;
      };

      devShells.${system}.updater = pkgs.mkShellNoCC {
        packages = with pkgs; [
          shellcheck
          curl
          gnupg
          jq
          gzip
          dpkg
          xxd
        ];
      };

      formatter.${system} = pkgs.nixfmt;
    };
}
