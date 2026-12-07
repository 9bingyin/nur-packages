{
  lib,
  stdenvNoCC,
  fetchurl,
  makeBinaryWrapper,
  coreutils,
  iproute2,
  iptables,
  nftables,
  versionCheckHook,
}:

stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "uuplugin";
  version = "14.14.4";

  src = fetchurl {
    url = "https://uurouter.gdl.netease.com/uuplugin/steam-deck-plugin-x86_64/v${finalAttrs.version}/uu.tar.gz";
    hash = "sha256-+TICXNb3tKKoJd55UVOB+AUy6SFEeVHy/HdBCOmUoLY=";
  };

  nativeBuildInputs = [ makeBinaryWrapper ];

  sourceRoot = ".";
  dontConfigure = true;
  dontBuild = true;
  dontPatchELF = true;
  dontStrip = true;

  installPhase = ''
    runHook preInstall

    install -Dm755 -t "$out/bin" uuplugin xuplugin-guardian
    install -Dm644 uu.conf "$out/share/uuplugin/uu.conf"

    runHook postInstall
  '';

  postFixup = ''
    wrapProgram "$out/bin/uuplugin" --prefix PATH : ${
      lib.makeBinPath [
        coreutils
        iproute2
        iptables
        nftables
      ]
    }
  '';

  nativeInstallCheckInputs = [ versionCheckHook ];
  doInstallCheck = true;

  passthru.updateScript = ./update.ts;

  meta = {
    description = "Network acceleration plugin for Steam Deck";
    homepage = "https://uu.163.com/console/";
    license = lib.licenses.unfree;
    maintainers = [ lib.maintainers._9bingyin ];
    mainProgram = "uuplugin";
    platforms = lib.intersectLists lib.platforms.linux lib.platforms.x86_64;
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
  };
})
