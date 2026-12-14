{
  config,
  lib,
  pkgs,
  ...
}:
let
  systemToTarget = {
    "x86_64-linux" = "linux-x86_64";
  };
  targetArch = systemToTarget.${pkgs.stdenv.hostPlatform.system};

  mkLmahBinary = { version, hash }:
    pkgs.stdenv.mkDerivation {
      pname = "lmah-server";
      inherit version;

      src = pkgs.fetchurl {
        url = "https://github.com/daddykotex/lmah-inventory-rs/releases/download/v${version}/lmah-inventory-rs-${targetArch}.tar.gz";
        inherit hash;
      };

      nativeBuildInputs = [ pkgs.autoPatchelfHook ];
      buildInputs = [ pkgs.stdenv.cc.cc.lib ];

      dontBuild = true;

      installPhase = ''
        install -Dm755 server $out/bin/lmah-server
        install -Dm755 cli $out/bin/lmah-cli
        cp -r static $out/static
      '';

      meta = {
        description = "lmah inventory server";
        platforms = builtins.attrNames systemToTarget;
      };
    };
  releaseSubmodule = { name, config, ... }: {
    options = {
      version = lib.mkOption {
        type = lib.types.str;
        default = (lib.importJSON ./${name}.json).version;
        description = "Version of the lmah server binary to download. Defaults to the value in modules/apps/<name>.json.";
      };

      hash = lib.mkOption {
        type = lib.types.str;
        default = (lib.importJSON ./${name}.json).hash;
        description = "SHA256 hash of the lmah server binary. Defaults to the value in modules/apps/<name>.json.";
      };

      package = lib.mkOption {
        type = lib.types.package;
        readOnly = true;
        description = "Derived lmah server package. Set automatically from version and hash.";
      };
    };

    config.package = mkLmahBinary {
      inherit (config) version hash;
    };
  };
in
{
  # One release per instance, keyed by instance name (e.g. lmah, lmah-qa).
  # Version/hash default to modules/apps/<name>.json (see scripts/update-lmah.sh).
  options.services.lmah.releases = lib.mkOption {
    type = lib.types.attrsOf (lib.types.submodule releaseSubmodule);
    default = {};
    description = "lmah server releases, keyed by instance name.";
  };
}
