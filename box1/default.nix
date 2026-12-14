{ config, lib, pkgs, ... }:
let
  domain = "box1.davidfrancoeur.com";

  group_gcp_lmah = "gcp-lmah";

  # LMAH instances. Each gets its own user, /opt/<name>, systemd unit,
  # litestream database (+ replica), env secret, domain and release
  # (version/hash pinned in modules/apps/<name>.json).
  lmahInstances = {
    lmah = {
      domain = "app.lamarieealhonneur.com";
      port = 3000;
      replica = "gs://lmah-db-replica/lmah/v2";
      envSecret = ../secrets/lmah-env.age;
    };
    lmah-qa = {
      domain = "app-qa.lamarieealhonneur.com";
      port = 3001;
      replica = "gs://lmah-db-replica/lmah-qa/v3";
      envSecret = ../secrets/lmah-qa-env.age;
    };
  };

  mkLmahApp = name: inst:
    let
      db = config.services.myLitestream.databases.${name};
      package = config.services.lmah.releases.${name}.package;
    in
    {
      litestream = true;
      extraGroups = [
        group_gcp_lmah # ensure both can read the secret # TODO use different secret keys
        db.group # ensure both can access the db
      ];

      # Apply pending schema migrations (embedded in the cli) before starting.
      # The db file always exists here: litestream's pre-start restores or creates it.
      extraPreStart = ''
        ${package}/bin/lmah-cli migrate --db-url sqlite://${db.path}
      '';

      binary = "${pkgs.direnv}/bin/direnv exec . ${package}/bin/lmah-server --db-url sqlite://${db.path} --port ${toString inst.port} --lmah-static-dir ${package}/static";
      restartTriggers = [
        inst.envSecret
        ../secrets/lmah-calendar-gcp-sa-key-json.age
      ];
      secrets = [
        {
          description = "Application environment variables";
          source = config.age.secrets."${name}-env".path;
          target = ".env";
        }

        {
          description = "Google Service Account keys";
          source = config.age.secrets.lmah-calendar-gcp-sa-key-json.path;
          target = ".gcp_lmah-calendar_sa_key.json";
        }
      ];
    };
in
{
  imports = [
    ../modules/nginx.nix
    ../modules/acme.nix
    ../modules/app.nix
    ../modules/apps/lmah.nix
    ../modules/litestream.nix
  ];

  # SSL renewal service
  services.myAcme = {
    enable = true;
    email = "info@davidfrancoeur.com";
    nginxGroup = "box1";
    domains = [ domain ] ++ lib.mapAttrsToList (_: inst: inst.domain) lmahInstances;
  };

  # Nginx for SSL termination (and ACME challenges)
  services.myNginx = {
    enable = true;
    user = "box1";
    group = "box1";
    virtualHosts = {
      ${domain} = {
        useACMEHost = domain;
        forceSSL = true;
        locations."/" = {
          extraConfig = ''
            return 200 "<p>it works</p>";
            add_header Content-Type text/html;
          '';
        };
      };
    } // lib.mapAttrs' (_: inst: lib.nameValuePair inst.domain {
      useACMEHost = inst.domain;
      forceSSL = true;
      locations."/" = {
        proxyPass = "http://localhost:${toString inst.port}";
      };
    }) lmahInstances;
  };

  # Secrets decryption through agenix
  # <name>-env: only that LMAH instance can read
  age.secrets = lib.mapAttrs' (name: inst: lib.nameValuePair "${name}-env" {
    file = inst.envSecret;
    mode = "400";
    owner = name;
  }) lmahInstances // {
    lmah-calendar-gcp-sa-key-json = {
      file = ../secrets/lmah-calendar-gcp-sa-key-json.age;
      mode = "440";
      # litestream and all LMAH instances can read
      group = group_gcp_lmah;
    };
  };

  # Group that can be used for litestream and the app to have access to the GCP
  # service account credentials
  users.groups.${group_gcp_lmah} = {};

  # SQLite database replication
  # Ideally, we'd have two service keys: 1 for the app, one for the litestream replication
  services.myLitestream = {
    enable = true;
    extraGroups = [ group_gcp_lmah ];
    environmentFile = pkgs.writeText "litestream-env" ''
      GOOGLE_APPLICATION_CREDENTIALS=${config.age.secrets.lmah-calendar-gcp-sa-key-json.path}
    '';
    databases = lib.mapAttrs (_: inst: {
      createGroup = true;
      settings = { replicas = [{ url = inst.replica; }]; };
    }) lmahInstances;
  };

  # LMAH releases (version/hash pinned in modules/apps/<name>.json)
  services.lmah.releases = lib.mapAttrs (_: _: {}) lmahInstances;

  # LMAH inventory app instances
  services.myApp = lib.mapAttrs mkLmahApp lmahInstances;
}
