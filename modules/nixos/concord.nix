{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.services.concord;
  concord = lib.getExe cfg.package;
  settingsFormat = pkgs.formats.yaml { };
  useSettings = cfg.configFile == null;
  settingsFile = settingsFormat.generate "concord.yaml" cfg.settings;
  checkedSettings =
    if pkgs.stdenv.buildPlatform.canExecute pkgs.stdenv.hostPlatform then
      pkgs.runCommandLocal "concord.yaml" { } ''
        ${concord} -t -c ${settingsFile}
        cp ${settingsFile} "$out"
      ''
    else
      settingsFile;
  profile = if useSettings then "/etc/concord/config.yaml" else "%d/config.yaml";
  webuiPath = lib.strings.escapeC (lib.stringToCharacters " \t\n\r\"'\\:") (
    lib.replaceStrings [ "%" ] [ "%%" ] "${cfg.webui}"
  );
  capabilities =
    lib.optional cfg.tunMode "CAP_NET_ADMIN"
    ++ lib.optional cfg.bindPrivilegedPorts "CAP_NET_BIND_SERVICE"
    ++ lib.optionals cfg.processesInfo [
      "CAP_DAC_READ_SEARCH"
      "CAP_SYS_PTRACE"
    ];
in
{
  _class = "nixos";

  options.services.concord = {
    enable = lib.mkEnableOption "Concord, a proxy core written in Rust";

    package = lib.mkPackageOption (import ../../default.nix { inherit pkgs; }) "concord" {
      pkgsText = "(import ../../default.nix { inherit pkgs; })";
    };

    settings = lib.mkOption {
      type = lib.types.attrsOf settingsFormat.type;
      default = { };
      example = {
        mixed-port = 7890;
        rules = [ "MATCH,DIRECT" ];
      };
      description = ''
        Clash profile written to the world-readable Nix store and checked with
        `concord -t` when the build platform can run Concord. Changes reload
        the service. Use {option}`configFile` instead for profiles containing secrets.
        See the [upstream example](https://github.com/concord-net/concord/blob/main/docs/config.yaml).
      '';
    };

    configFile = lib.mkOption {
      type = lib.types.nullOr lib.types.path;
      default = null;
      example = "/run/secrets/concord.yaml";
      description = ''
        Clash profile loaded as a systemd credential instead of {option}`settings`.
        Use an absolute path as a string to keep secrets out of the Nix store.
        systemd limits the total size of credentials per unit to 1 MB.
        Restart the service after changing this file.
      '';
    };

    webui = lib.mkOption {
      type = lib.types.nullOr lib.types.path;
      default = null;
      example = lib.literalExpression "pkgs.metacubexd";
      description = ''
        Dashboard directory mounted read-only under `ui` in Concord's home.
        Set `external-ui: ui` and `external-controller` in the profile to serve it.
      '';
    };

    tunMode = lib.mkEnableOption "TUN device access and network administration privileges. Set `tun.enable` separately in the profile";

    processesInfo = lib.mkEnableOption ''
      process lookup for `PROCESS-NAME` and `PROCESS-PATH` rules. This grants
      Concord `CAP_DAC_READ_SEARCH` and `CAP_SYS_PTRACE` to inspect other users' processes'';

    bindPrivilegedPorts = lib.mkEnableOption "binding privileged ports such as DNS on port 53";
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = (cfg.settings != { }) == useSettings;
        message = "Set exactly one of services.concord.settings (non-empty) and services.concord.configFile.";
      }
    ];

    environment.etc."concord/config.yaml" = lib.mkIf useSettings { source = checkedSettings; };

    security.polkit = lib.mkIf (cfg.tunMode && config.services.resolved.enable) {
      enable = lib.mkDefault true;
      extraConfig = ''
        polkit.addRule(function(action, subject) {
          if (subject.system_unit == "concord.service" && subject.no_new_privileges && [
            "org.freedesktop.resolve1.revert",
            "org.freedesktop.resolve1.set-default-route",
            "org.freedesktop.resolve1.set-dns-servers",
            "org.freedesktop.resolve1.set-domains",
          ].indexOf(action.id) >= 0) {
            return polkit.Result.YES;
          }
        });
      '';
    };

    systemd.services.concord = {
      description = "Concord, a proxy core written in Rust";
      documentation = [ "https://github.com/concord-net/concord/blob/main/docs/usage.md" ];
      wantedBy = [ "multi-user.target" ];
      wants = [ "network-online.target" ];
      after = [ "network-online.target" ];
      reloadTriggers = lib.optional useSettings checkedSettings;

      serviceConfig = {
        ExecStart = "${concord} run -d /var/lib/concord -c ${profile}";
        ExecReload = lib.mkIf useSettings "${pkgs.coreutils}/bin/kill -HUP $MAINPID";
        LoadCredential = lib.mkIf (!useSettings) "config.yaml:${cfg.configFile}";
        BindReadOnlyPaths = lib.mkIf (cfg.webui != null) [ "${webuiPath}:/var/lib/concord/ui" ];
        Restart = "on-failure";
        DynamicUser = true;
        StateDirectory = "concord";
        StateDirectoryMode = "0700";
        UMask = "0077";
        AmbientCapabilities = capabilities;
        CapabilityBoundingSet = capabilities;
        DevicePolicy = "closed";
        DeviceAllow = lib.optional cfg.tunMode "/dev/net/tun rw";
        PrivateDevices = !cfg.tunMode;
        LockPersonality = true;
        NoNewPrivileges = true;
        PrivateTmp = true;
        ProtectControlGroups = true;
        ProtectHome = true;
        ProtectKernelModules = true;
        ProtectKernelTunables = true;
        ProtectProc = if cfg.processesInfo then "default" else "invisible";
        ProtectSystem = "strict";
        RestrictAddressFamilies = [
          "AF_INET"
          "AF_INET6"
          "AF_NETLINK"
          "AF_UNIX"
        ];
        RestrictNamespaces = true;
        RestrictRealtime = true;
      };
    };
  };
}
