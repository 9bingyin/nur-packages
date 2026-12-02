{
  lib,
  fetchurl,
  passt,
}:
# nixpkgs's passt 2026_07_16 puts spawned commands in a new PID namespace
# without --no-pidns, breaking session keeper PID handoff and host /proc checks.
# Remove this file and use pkgs.passt directly once nixpkgs ships passt >= 2026_09_25.
if lib.versionAtLeast passt.version "2026_09_25" then
  passt
else
  passt.overrideAttrs (
    finalAttrs: _prev: {
      version = "2026_10_02.cba3570";
      src = fetchurl {
        url = "https://passt.top/passt/snapshot/passt-${finalAttrs.version}.tar.gz";
        hash = "sha256-e4GJKxBwUh7SF95nLNzkPXo3Q25vhQzQTytjkZrEhLY=";
      };
    }
  )
