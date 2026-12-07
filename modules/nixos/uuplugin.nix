{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.services.uuplugin;
  firewallPorts = {
    allowedTCPPorts = [
      14554
      16363
    ];
    allowedUDPPorts = [ 16363 ];
  };
in
{
  _class = "nixos";

  options.services.uuplugin = {
    enable = lib.mkEnableOption "the UU network acceleration plugin for Steam Deck" // {
      description = ''
        Whether to enable the UU network acceleration plugin for Steam Deck.
        The service runs as root and changes the host's routes and firewall rules during acceleration.
      '';
    };

    package = lib.mkPackageOption (import ../../default.nix { inherit pkgs; }) "uuplugin" {
      pkgsText = "(import ../../default.nix { inherit pkgs; })";
    };

    autoStart = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        Whether to start the service at boot. If disabled, start it manually with
        {command}`systemctl start uuplugin.service`.
      '';
    };

    openFirewall = lib.mkEnableOption "opening TCP ports 14554 and 16363 and UDP port 16363 for UU";

    firewallInterface = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      example = "wlan0";
      description = ''
        Interface on which to open ports when {option}`services.uuplugin.openFirewall` is enabled.
        If null, the ports are opened on all interfaces. Set this to a trusted LAN interface
        to restrict access to that interface.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = lib.meta.availableOn pkgs.stdenv.hostPlatform cfg.package;
        message = "The package selected by services.uuplugin.package does not support this platform.";
      }
    ];

    networking.firewall = lib.mkIf cfg.openFirewall (
      if cfg.firewallInterface == null then
        firewallPorts
      else
        { interfaces.${cfg.firewallInterface} = firewallPorts; }
    );

    systemd.services.uuplugin = {
      description = "UU network acceleration plugin for Steam Deck";
      wantedBy = lib.optional cfg.autoStart "multi-user.target";
      wants = [ "network-online.target" ];
      after = [ "network-online.target" ];

      serviceConfig = {
        Type = "exec";
        ExecStart = "${lib.getExe cfg.package} ${cfg.package}/share/uuplugin/uu.conf";
        WorkingDirectory = "/var/lib/uuplugin";
        StateDirectory = "uuplugin";
        StateDirectoryMode = "0700";
        PIDFile = "/run/uuplugin.pid";
        PrivateTmp = true;
        Restart = "on-failure";
      };
    };
  };
}
