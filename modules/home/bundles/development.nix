{ inputs, self, ... }:
{
  flake.homeModules.development-bundle =
    {
      pkgs,
      ...
    }:
    let
      llmAgents = inputs.llm-agents.packages.${pkgs.stdenv.hostPlatform.system};
      t3code = llmAgents.t3code.override {
        providerPackages = [ pkgs.cloudflared ];
      };
    in
    {
      imports = [
        self.homeModules.direnv
        self.homeModules.neon-watch
        self.homeModules.pi
        self.homeModules.workmux
      ];

      home.packages = with pkgs; [
        caligula
        nvitop
        gh

        llmAgents.claude-code
        llmAgents.antigravity-cli
        t3code
        t3code.desktop

        # python
        uv

        # Notes
        inputs.nixpkgs-zotero.legacyPackages.${pkgs.stdenv.hostPlatform.system}.zotero # pinned, see flake.nix

        # robotics
        arduino-cli
        minicom
      ];

    };
}
