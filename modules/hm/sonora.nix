{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.programs.sonora;
  json = pkgs.formats.json { };
  generated = json.generate "sonora-settings.json" ({ version = 1; } // cfg.settings);
  apply = pkgs.writeShellApplication {
    name = "sonora-apply-settings";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.diffutils
      pkgs.jq
    ];
    text = ''
      generated=$1
      dest="''${XDG_CONFIG_HOME:-$HOME/.config}/sonora/settings.json"

      if [[ -L "$dest" || ( -e "$dest" && ! -f "$dest" ) ]]; then
        echo "Sonora settings must be a regular file, not a symlink: $dest" >&2
        exit 1
      fi

      mkdir -p "$(dirname "$dest")"
      umask 077
      if [[ -f "$dest" ]]; then
        tmp=$(mktemp "$dest.XXXXXX")
        trap 'rm -f -- "$tmp"' EXIT
        jq --indent 2 -s \
          'if length == 2 and (.[0] | type) == "object"
           then .[0] * .[1]
           else error("Sonora settings must contain one JSON object") end' \
          "$dest" "$generated" > "$tmp"
        if ! cmp -s -- "$tmp" "$dest"; then
          mv -f -- "$tmp" "$dest"
        fi
      else
        install -m600 "$generated" "$dest"
      fi
    '';
  };
  applySettings = "${lib.getExe apply} ${generated}";
in
{
  _class = "homeManager";

  options.programs.sonora = {
    enable = lib.mkEnableOption "Sonora, a native, familiar music streaming client";

    package = lib.mkOption {
      type = lib.types.package;
      default = pkgs.callPackage ../../packages/sonora/package.nix { };
      defaultText = lib.literalExpression "pkgs.callPackage ../../packages/sonora/package.nix { }";
      description = "The Sonora package to install.";
    };

    finalPackage = lib.mkOption {
      type = lib.types.package;
      readOnly = true;
      description = "The Sonora package with declarative settings merging applied when configured.";
    };

    settings = lib.mkOption {
      type = json.type;
      default = { };
      example = {
        gapless = true;
        appearance = {
          theme = "dark";
          icons = "solar";
        };
      };
      description = ''
        Configuration written to {file}`$XDG_CONFIG_HOME/sonora/settings.json`.
        Same JSON keys as the app. Set keys are merged on switch and each launch;
        omitted keys, including resume and window bounds, are kept.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = pkgs.stdenv.hostPlatform.isLinux;
        message = "programs.sonora is only supported on Linux.";
      }
    ];

    programs.sonora.finalPackage =
      if cfg.settings == { } then
        cfg.package
      else
        pkgs.symlinkJoin {
          name = "${cfg.package.pname or "sonora"}-wrapped-${cfg.package.version or "0"}";
          paths = [ cfg.package ];
          nativeBuildInputs = [ pkgs.makeWrapper ];
          postBuild = ''
            rm -f "$out/bin/sonora"
            makeWrapper ${lib.getExe cfg.package} "$out/bin/sonora" \
              --run ${lib.escapeShellArg applySettings}
          '';
        };

    home.packages = [ cfg.finalPackage ];

    home.activation.sonoraSettings = lib.mkIf (cfg.settings != { }) (
      lib.hm.dag.entryAfter [ "writeBoundary" ] ''
        $DRY_RUN_CMD env XDG_CONFIG_HOME=${lib.escapeShellArg config.xdg.configHome} \
          ${applySettings}
      ''
    );
  };
}
