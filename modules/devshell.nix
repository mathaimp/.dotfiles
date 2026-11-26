{
  perSystem = { pkgs, ... }: {
    # nix fmt
    formatter = pkgs.nixfmt-tree;

    # nix develop
    devShells.default = pkgs.mkShell {
      packages = with pkgs; [
        nixfmt
        treefmt
        deadnix
        statix
        nil
      ];
    };
  };
}
