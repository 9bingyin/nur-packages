{ pkgs, package }:
pkgs.testers.runNixOSTest {
  name = "uuplugin";

  nodes.machine = {
    imports = [ ../modules/nixos/uuplugin.nix ];

    services.uuplugin = {
      enable = true;
      autoStart = false;
      inherit package;
    };
  };

  testScript = ''
    machine.wait_for_unit("multi-user.target")
    machine.fail("systemctl is-active --quiet uuplugin.service")
    machine.succeed("systemctl start uuplugin.service")
    machine.wait_for_unit("uuplugin.service")
    machine.wait_for_open_port(14554)
    machine.wait_for_open_port(16363)
    machine.wait_until_succeeds("ss -H -lu 'sport = :16363' | grep -q .")
    machine.wait_until_succeeds("pgrep -f '^xuplugin-guardian '")
    machine.succeed("test $(stat -c %a /var/lib/uuplugin) = 700")
    machine.succeed("test -s /run/uuplugin.pid")

    machine.succeed("systemctl restart uuplugin.service")
    machine.wait_for_open_port(14554)
    machine.succeed("systemctl stop uuplugin.service")
    machine.succeed("test ! -e /run/uuplugin.pid")
    machine.fail("pgrep -f '^xuplugin-guardian '")
    machine.fail("ss -H -ltu 'sport = :14554 or sport = :16363' | grep -q .")
  '';
}
