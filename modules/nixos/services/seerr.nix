{
  flake.nixosModules.seerr = {
    services.seerr = {
      enable = true;
      stateRevision = 1; # keeps its data in /var/lib/seerr
    };

    systemd.services = {
      seerr.environment.HOST = "127.0.0.1";

      # Takes over the data of the old Jellyseerr container, which Seerr converts on its first start. Without this, it
      # would start empty and let the first visitor set it up. Can be removed once hermes has run it.
      seerr-migrate = {
        description = "Copy the Jellyseerr data to Seerr";
        requiredBy = [ "seerr.service" ];
        before = [ "seerr.service" ];
        unitConfig.ConditionPathExists = [
          "/data/jellyseerr/config/settings.json"
          "!/var/lib/private/seerr"
        ];
        serviceConfig.Type = "oneshot";
        script = ''
          mkdir -p -m 700 /var/lib/private
          rm -rf /var/lib/private/seerr.new
          cp -a /data/jellyseerr/config /var/lib/private/seerr.new
          mv /var/lib/private/seerr.new /var/lib/private/seerr
        '';
      };
    };

    services.caddy.virtualHosts."seerr.mathai.duckdns.org" = {
      serverAliases = [ "jellyseerr.mathai.duckdns.org" ];
      extraConfig = ''
        encode zstd gzip
        reverse_proxy localhost:5055
        request_body {
          max_size 500MB
        }
      '';
    };
  };
}
