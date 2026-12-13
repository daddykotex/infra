{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.services.myApp;

  appSubmodule = { name, ... }: {
    options = {
      enable = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "Whether to enable this app instance.";
      };

      name = lib.mkOption {
        type = lib.types.str;
        default = name;
        description = "Application name, used as user/group, systemd unit and working directory name. Defaults to the attribute name.";
      };

      binary = lib.mkOption {
        type = lib.types.str;
        description = "Path to the application binary (or command) to run.";
      };

      secrets = lib.mkOption {
        type = lib.types.listOf (lib.types.submodule {
          options = {
            description = lib.mkOption {
              type = lib.types.str;
              default = "";
              description = "Human-readable description of the secret.";
            };
            source = lib.mkOption {
              type = lib.types.path;
              description = "Path to the decrypted secret (e.g. config.age.secrets.my-secret.path).";
            };
            target = lib.mkOption {
              type = lib.types.str;
              description = "Relative path inside the working directory where the secret is symlinked (e.g. \".env\").";
            };
          };
        });
        default = [];
        description = "Secrets to symlink into the working directory at service start.";
      };

      extraGroups = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [];
        description = "Additional groups to add the service user to.";
      };

      extraPackages = lib.mkOption {
        type = lib.types.listOf lib.types.package;
        default = [];
        description = "Additional packages to add to the service's PATH.";
      };

      extraPreStart = lib.mkOption {
        type = lib.types.lines;
        default = "";
        description = "Shell script to append to ExecStartPre before the service starts.";
      };

      restartTriggers = lib.mkOption {
        type = lib.types.listOf lib.types.path;
        default = [];
        description = "Paths whose content hash should trigger a restart on rebuild. Typically the encrypted .age files for this app's secrets.";
      };

      litestream = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = "Whether is app depends on litestream, or not.";
      };

      direnv = {
        enable = lib.mkOption {
          type = lib.types.bool;
          default = true;
          description = "Whether to enable direnv integration.";
        };

        envrcContent = lib.mkOption {
          type = lib.types.str;
          default = "dotenv";
          description = "Content to write to the .envrc file.";
        };
      };
    };
  };

  enabledApps = lib.filter (app: app.enable) (lib.attrValues cfg);
in
{
  options.services.myApp = lib.mkOption {
    type = lib.types.attrsOf (lib.types.submodule appSubmodule);
    default = {};
    description = "Application instances, keyed by name.";
  };

  config = lib.mkIf (enabledApps != []) {
    users.users = lib.listToAttrs (map (app: lib.nameValuePair app.name {
      isSystemUser = true;
      group = app.name;
      extraGroups = app.extraGroups;
      home = "/opt/${app.name}";
      createHome = false;
    }) enabledApps);

    users.groups = lib.listToAttrs (map (app: lib.nameValuePair app.name {}) enabledApps);

    systemd.tmpfiles.rules = map (app:
      "d /opt/${app.name} 0750 ${app.name} ${app.name} -"
    ) enabledApps;

    systemd.services = lib.listToAttrs (map (app: lib.nameValuePair app.name {
      description = "${app.name} application service";
      wantedBy = [ "multi-user.target" ];
      restartTriggers = app.restartTriggers;
      after = [ "network.target" ] ++ lib.optional app.litestream "litestream.service";
      requires = lib.optional app.litestream "litestream.service";

      path = (lib.optional app.direnv.enable pkgs.direnv) ++ app.extraPackages;

      serviceConfig = {
        User = app.name;
        Group = app.name;
        WorkingDirectory = "/opt/${app.name}";
        ExecStartPre = pkgs.writeShellScript "${app.name}-start-pre" ''
          ${lib.concatMapStrings (secret: ''
          ln -sf ${secret.source} /opt/${app.name}/${secret.target}
          '') app.secrets}

          ${lib.optionalString app.direnv.enable ''
          # enable direnv
          echo "${app.direnv.envrcContent}" > /opt/${app.name}/.envrc

          # allow the .envrc through direnv
          ${pkgs.direnv}/bin/direnv allow /opt/${app.name}
          ''}

          ${app.extraPreStart}
        '';
        ExecStart = app.binary;
        Restart = "on-failure";
      };
    }) enabledApps);
  };
}
