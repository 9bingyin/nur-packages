{ pkgs, package }:
pkgs.testers.runNixOSTest {
  name = "concord";

  nodes.machine = { lib, ... }: {
    imports = [ ../modules/nixos/concord.nix ];

    services.concord = {
      enable = true;
      inherit package;
      webui = pkgs.writeTextDir "index.html" "Concord dashboard";
      settings = {
        mixed-port = 7890;
        external-controller = "127.0.0.1:9090";
        external-ui = "ui";
        rules = [ "MATCH,DIRECT" ];
      };
    };

    specialisation.new-port.configuration.services.concord.settings.mixed-port = lib.mkForce 7891;
    specialisation.runtime.configuration.services.concord = {
      settings = lib.mkForce { };
      configFile = "/run/concord.yaml";
      tunMode = true;
    };
  };

  testScript = ''
    unit = "concord.service"
    machine.wait_for_unit(unit)
    machine.wait_for_open_port(7890)
    machine.wait_until_succeeds("curl -fsS http://127.0.0.1:9090/ui/ | grep 'Concord dashboard'")
    pid = machine.get_unit_property(unit, "MainPID")

    machine.succeed("/run/current-system/specialisation/new-port/bin/switch-to-configuration test")
    machine.wait_for_open_port(7891)
    machine.wait_for_closed_port(7890)
    assert machine.get_unit_property(unit, "MainPID") == pid

    machine.succeed("umask 077; echo 'tun: {enable: true, device: concord0, auto-route: false}' > /run/concord.yaml")
    machine.succeed("/run/booted-system/specialisation/runtime/bin/switch-to-configuration test")
    machine.wait_until_succeeds("ip link show concord0")
    machine.succeed("test ! -e /etc/concord/config.yaml")
    machine.succeed("systemctl stop concord")
    machine.fail("ip link show concord0")
  '';
}
