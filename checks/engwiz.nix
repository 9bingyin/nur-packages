{ pkgs, package }:
pkgs.testers.runNixOSTest {
  name = "engwiz";

  nodes.machine = { lib, ... }: {
    imports = [ ../modules/nixos/engwiz.nix ];

    services.engwiz = {
      enable = true;
      inherit package;
      settings = {
        gateway.wan = [ "eth1" ];
        route.rules = [
          "PROCESS-NAME,curl,block"
          "MATCH,direct"
        ];
        dns = {
          listen = [ "127.0.0.1:53" ];
          upstream = "127.0.0.1:5353";
          cache_size = 128;
          hijack = [ "tcp+udp://any:53" ];
        };
      };
    };

    specialisation.new-dns.configuration.services.engwiz.settings = {
      log_level = "trace";
      dns.listen = lib.mkForce [ "127.0.0.1:1053" ];
    };
  };

  testScript = ''
    machine.wait_for_unit("engwiz.service")
    unit = "engwiz.service"
    assert machine.get_unit_property(unit, "Type") == "notify-reload"
    pid = machine.get_unit_property(unit, "MainPID")
    assert int(pid) > 0
    machine.succeed("test -d /var/lib/engwiz", "ip link show engwiz-host")
    machine.wait_for_open_port(53)

    machine.succeed("/run/current-system/specialisation/new-dns/bin/switch-to-configuration test")
    machine.wait_for_open_port(1053)
    machine.wait_for_closed_port(53)
    assert machine.get_unit_property(unit, "MainPID") == pid

    machine.succeed("systemctl reload engwiz.service")
    assert machine.get_unit_property(unit, "MainPID") == pid
    assert not machine.succeed("ip -o address show dev engwiz-host").strip()
    machine.succeed("systemctl stop engwiz.service")
    machine.succeed("test ! -e /sys/class/net/engwiz-host")
  '';
}
