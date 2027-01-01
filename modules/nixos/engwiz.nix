{
  config,
  lib,
  pkgs,
  utils,
  ...
}:
let
  cfg = config.services.engwiz;
  settingsFormat = pkgs.formats.json { };
  useSettings = cfg.configFile == null;
  hostInterface = "engwiz-host";
  settingsFile = settingsFormat.generate "engwiz-settings.json" cfg.settings;
  generatedConfig =
    if pkgs.stdenv.buildPlatform.canExecute pkgs.stdenv.hostPlatform then
      pkgs.runCommandLocal "engwiz.json" { } ''
        cp ${settingsFile} "$out"
        ${lib.getExe cfg.package} check "$out"
      ''
    else
      settingsFile;
  # SIGHUP reopens the path passed at startup, not the new store path.
  configFile = if useSettings then "/etc/engwiz/config.json" else cfg.configFile;
in
{
  _class = "nixos";

  options.services.engwiz = {
    enable = lib.mkEnableOption "Engwiz eBPF transparent proxy gateway";

    package = lib.mkPackageOption (import ../../default.nix { inherit pkgs; }) "engwiz" {
      pkgsText = "(import ../../default.nix { inherit pkgs; })";
    };

    settings = lib.mkOption {
      type = settingsFormat.type;
      default = { };
      example = {
        gateway.wan = [ "eth0" ];
        route.rules = [ "MATCH,direct" ];
      };
      description = ''
        Engwiz settings written to the Nix store and checked at build time
        when the build platform can run Engwiz.
        Set `gateway.data_dir` to `/var/lib/engwiz` for automatic rule and geodata updates.
        Use {option}`configFile` instead for secrets or runtime-only local files.
      '';
    };

    configFile = lib.mkOption {
      type = lib.types.nullOr lib.types.path;
      default = null;
      example = "/run/secrets/engwiz.jsonc";
      description = ''
        Path to a JSON or JSONC configuration read at runtime instead of
        {option}`settings`. Reload the service after changing the file.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = lib.meta.availableOn pkgs.stdenv.hostPlatform cfg.package;
        message = "The package selected by services.engwiz.package does not support this platform.";
      }
      {
        assertion = (cfg.settings != { }) == useSettings;
        message = "Set exactly one of services.engwiz.settings (non-empty) and services.engwiz.configFile.";
      }
    ];

    environment.etc."engwiz/config.json" = lib.mkIf useSettings { source = generatedConfig; };

    networking.dhcpcd.denyInterfaces = [ hostInterface ];
    networking.networkmanager.unmanaged = [ "interface-name:${hostInterface}" ];
    systemd.network.networks."50-engwiz" = {
      matchConfig.Name = hostInterface;
      linkConfig = {
        Unmanaged = true;
        ActivationPolicy = "manual";
      };
    };

    systemd.services.engwiz = {
      description = "Engwiz eBPF transparent proxy gateway";
      wantedBy = [ "multi-user.target" ];
      wants = [ "network-online.target" ];
      after = [ "network-online.target" ];
      reloadTriggers = lib.optional useSettings generatedConfig;
      # Engwiz cannot change the link mode during a reload.
      restartTriggers = lib.optional useSettings (cfg.settings.gateway.link or "auto");

      serviceConfig = {
        Type = "notify-reload";
        ReloadSignal = "SIGHUP";
        ExecStart = utils.escapeSystemdExecArgs [
          (lib.getExe cfg.package)
          "run"
          configFile
        ];
        StateDirectory = "engwiz";
        StateDirectoryMode = "0700";
        Restart = "on-failure";
        RestartSec = "3s";
        LimitMEMLOCK = "infinity";
        LimitNOFILE = 1048576;
        CapabilityBoundingSet = [
          "CAP_BPF"
          "CAP_NET_ADMIN"
          "CAP_NET_BIND_SERVICE"
          "CAP_NET_RAW"
          "CAP_PERFMON"
          "CAP_SYS_ADMIN"
        ];
        LockPersonality = true;
        NoNewPrivileges = true;
        PrivateTmp = true;
        ProtectHome = true;
        ProtectSystem = "strict";
        RestrictRealtime = true;
      };
    };
  };
}
