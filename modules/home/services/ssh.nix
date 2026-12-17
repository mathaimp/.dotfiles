{
  flake.homeModules.ssh =
    {
      config,
      lib,
      ...
    }:
    {
      programs.ssh = {
        enable = true;
        enableDefaultConfig = false;
        settings = {
          "*" = {
            ## FOR SAFETY, DO NOT OVERRIDE !! ##
            ForwardAgent = lib.mkForce false;
            HashKnownHosts = lib.mkForce true;
            # Only offer keys named by IdentityFile (or the default ~/.ssh/id_ed25519),
            # never every key in the agent — keeps id_github from leaking to other hosts.
            IdentitiesOnly = true;

            AddKeysToAgent = "yes";
            ServerAliveInterval = 60;
            ServerAliveCountMax = 10;
            Compression = false;
            UserKnownHostsFile = "~/.ssh/known_hosts";
            ControlMaster = "auto";
            ControlPath = "~/.ssh/master-%r@%n:%p";
            ControlPersist = "no";

            SetEnv = {
              TERM = "xterm-256color";
            };
          };

          "github.com" = {
            User = "git";
            HostName = "ssh.github.com";
            IdentityFile = "${config.home.homeDirectory}/.ssh/id_github";
            IdentitiesOnly = true;
            Port = 443;
          };

          "jhu" = {
            HostName = "login.arch.jhu.edu";
            User = "mkarim9";
            IdentityFile = "${config.home.homeDirectory}/.ssh/id_jhufaizal";
            ControlMaster = "auto";
            ControlPersist = "24h";
            ControlPath = "~/.ssh/cm/%C";
            ServerAliveInterval = 60;
          };

          "blazer" = {
            User = "mathai.mathew";
            HostName = "10.2.36.177";
            IdentityFile = "${config.home.homeDirectory}/.ssh/id_ed25519";
            IdentitiesOnly = true;
          };

          "neon" = {
            User = "mathai.mathew";
            HostName = "10.1.69.89";
            IdentityFile = "${config.home.homeDirectory}/.ssh/id_ed25519";
            IdentitiesOnly = true;
          };

          "ada" = {
            User = "mathai.mathew";
            HostName = "10.4.24.24";
            IdentityFile = "${config.home.homeDirectory}/.ssh/id_ed25519";
            IdentitiesOnly = true;
          };

          "void" = {
            User = "mathai.mathew";
            HostName = "10.1.69.56";
            IdentityFile = "${config.home.homeDirectory}/.ssh/id_ed25519";
            IdentitiesOnly = true;
          };

          "agni" = {
            User = "mathai.mathew";
            HostName = "10.1.69.59";
            IdentityFile = "${config.home.homeDirectory}/.ssh/id_ed25519";
            IdentitiesOnly = true;
          };

          "turing" = {
            User = "mathai.mathew";
            HostName = "10.8.0.80";
            IdentityFile = "${config.home.homeDirectory}/.ssh/id_ed25519";
            IdentitiesOnly = true;
          };

          "hermes" = {
            User = "mathai";
            HostName = "100.119.255.54";
            IdentityFile = "${config.home.homeDirectory}/.ssh/id_ed25519";
            IdentitiesOnly = true;
          };
        };
      };
      services.ssh-agent.enable = true;
    };
}
