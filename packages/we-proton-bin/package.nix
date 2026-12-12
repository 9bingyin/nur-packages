{
  lib,
  mkProtonBinDerivation,
  fetchzip,
}:
mkProtonBinDerivation (finalAttrs: {
  steamDisplayName = "WE-Proton";

  pname = "we-proton-bin";
  version = "we-proton-ge11-14-34";

  variants = {
    "x86_64-linux" = {
      toolName = finalAttrs.version;
      src = fetchzip {
        url = "https://github.com/SHORiN-KiWATA/we-proton/releases/download/${finalAttrs.version}/${finalAttrs.version}.tar.xz";
        hash = "sha256-cxQxm1gmDZ8zPv3Nq2fW+rgLxANEcyMVvY4apZltQFw=";
      };
    };
  };

  passthru.updateScript = ./update.ts;

  meta = {
    description = "Proton compatibility tool for WeGame based on GE-Proton and DW-Proton";
    longDescription = ''
      Proton compatibility tool based on GE-Proton and DW-Proton with additional
      Wine, Proton, vkd3d-proton, and builtin wintun fixes for the WeGame client
      and games without kernel-level anti-cheat.

      Intended for use with `programs.steam.extraCompatPackages`.
    '';
    homepage = "https://github.com/SHORiN-KiWATA/we-proton";
    changelog = "https://github.com/SHORiN-KiWATA/we-proton/releases/tag/${finalAttrs.version}";
    license = lib.licenses.bsd3;
    maintainers = [ lib.maintainers._9bingyin ];
  };
})
