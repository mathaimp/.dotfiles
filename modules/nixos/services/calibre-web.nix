{
  flake.nixosModules.calibre-web =
    {
      config,
      ...
    }:
    {
      sops.secrets = {
        "hardcover-api" = { };
      };
      services.caddy.virtualHosts."calibre.mathai.duckdns.org".extraConfig = ''
        encode zstd gzip
        reverse_proxy localhost:8083
      '';

      # Podman doesn't create missing folders.
      systemd.tmpfiles.rules = [ "d /data/shelfmark 0750 1000 100 -" ];

      virtualisation.oci-containers.containers = {
        calibre-web-automated = {
          pull = "newer";
          image = "docker.io/crocodilestick/calibre-web-automated:latest";
          autoStart = true;
          environment = {
            PUID = "1000";
            PGID = "1000";
            TZ = "Asia/Kolkata";
            NETWORK_SHARE_MODE = "false";
          };
          environmentFiles = [ config.sops.secrets."hardcover-api".path ];
          volumes = [
            "/data/calibre/config:/config"
            "/data/calibre/ingest:/cwa-book-ingest"
            "/data/calibre/library:/calibre-library"
            "/data/calibre/plugins:/config/.config/calibre/plugins"
          ];
          ports = [ "0.0.0.0:8083:8083" ];
        };

        # The NixOS package doesn't support the Raspberry Pi. The version is pinned, so raise it here to update.
        shelfmark = {
          image = "ghcr.io/calibrain/shelfmark:v1.9.1";
          autoStart = true;
          ports = [ "127.0.0.1:8084:8084" ];
          environment = {
            PUID = "1000";
            PGID = "100";
            TZ = "Asia/Kolkata";
            BOOK_LANGUAGE = "en";
            INGEST_DIR = "/cwa-book-ingest";
            AUTH_METHOD = "cwa"; # same logins as calibre-web
            CWA_DB_PATH = "/auth/app.db";
          };
          volumes = [
            "/data/calibre/ingest:/cwa-book-ingest"
            "/data/shelfmark:/config"
            "/data/calibre/config/app.db:/auth/app.db:ro"
          ];
        };
      };
    };
}
