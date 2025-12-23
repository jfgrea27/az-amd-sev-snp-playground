{
  description = "A flake for playing with enclaves.";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-25.05";
    flake-utils.url = "github:numtide/flake-utils";
  };

  outputs =
    {
      self,
      nixpkgs,
      flake-utils,
      ...
    }:
    flake-utils.lib.eachDefaultSystem (
      system:
      let
        pkgs = import nixpkgs {
          inherit system;
          config = {
            allowUnsupportedSystem = true;
            allowUnfree = true;
          };
        };
      in
      {
        devShell = pkgs.mkShell {
          packages = [
            pkgs.azure-cli
            pkgs.terraform
            pkgs.python312
            pkgs.just
          ];
        };
      }
    );
}