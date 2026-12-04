{
  _7zz,
  lib,
  stdenvNoCC,
  fetchurl,
  autoPatchelfHook,
  dpkg,
  makeWrapper,
  wrapGAppsHook3,
  alsa-lib,
  gtk3,
  libdrm,
  libgbm,
  libglvnd,
  libnotify,
  libsecret,
  nss,
  udev,
  xdg-utils,
}:
let
  inherit (stdenvNoCC.hostPlatform) isDarwin isLinux system;
  source = (lib.importJSON ./sources.json).${if isDarwin then "darwin" else "linux"};
in
stdenvNoCC.mkDerivation {
  pname = "termius";
  inherit (source) version;

  src = fetchurl {
    urls =
      if isDarwin then
        [
          "https://web.archive.org/web/${source.waybackTimestamp}if_/https://autoupdate.termius.com/mac-arm64/Termius.zip"
          "https://autoupdate.termius.com/mac-arm64/Termius.zip"
        ]
      else
        [ "https://deb.termius.com/pool/main/t/termius-app/termius-app_${source.version}_amd64.deb" ];
    hash = source.hashes.${system};
  };

  nativeBuildInputs = [
    makeWrapper
  ]
  ++ lib.optionals isDarwin [ _7zz ]
  ++ lib.optionals isLinux [
    autoPatchelfHook
    dpkg
    wrapGAppsHook3
  ];

  buildInputs = lib.optionals isLinux [
    alsa-lib
    gtk3
    libdrm
    libgbm
    libsecret
    nss
    udev
  ];

  runtimeDependencies = lib.optionals isLinux [ (lib.getLib libnotify) ];

  # ANGLE loads OpenGL from its shared libraries, not from the main executable.
  appendRunpaths = lib.optionals isLinux [ "${lib.getLib libglvnd}/lib" ];

  strictDeps = true;
  dontUnpack = isDarwin;
  dontConfigure = true;
  dontBuild = true;
  dontFixup = isDarwin;
  dontWrapGApps = true;

  installPhase =
    if isDarwin then
      ''
        runHook preInstall

        unpacked="$TMPDIR/Termius"
        mkdir "$unpacked"
        7zz x -snld -sns- -o"$unpacked" "$src"

        mkdir -p "$out/Applications" "$out/bin"
        cp -R "$unpacked/Termius.app" "$out/Applications/Termius.app"
        makeWrapper \
          "$out/Applications/Termius.app/Contents/MacOS/Termius" \
          "$out/bin/termius-app"

        runHook postInstall
      ''
    else
      ''
        runHook preInstall

        mkdir -p "$out/bin"
        cp -r opt usr/share "$out/"
        substituteInPlace "$out/share/applications/termius-app.desktop" \
          --replace-fail /opt/Termius/termius-app "$out/bin/termius-app"

        runHook postInstall
      '';

  postFixup = lib.optionalString isLinux ''
    makeWrapper "$out/opt/Termius/termius-app" "$out/bin/termius-app" \
      "''${gappsWrapperArgs[@]}" \
      --prefix PATH : "${lib.makeBinPath [ xdg-utils ]}"
  '';

  passthru.updateScript = {
    command = [ ./update.ts ];
    supportedFeatures = [
      "commit"
      "same-version"
    ];
  };

  meta = {
    description = "Cross-platform SSH client with cloud data sync and more";
    homepage = "https://termius.com/";
    downloadPage = "https://termius.com/download/${if isDarwin then "macos" else "linux"}";
    license = lib.licenses.unfree;
    maintainers = [ lib.maintainers._9bingyin ];
    mainProgram = "termius-app";
    platforms = lib.intersectLists lib.platforms.linux lib.platforms.x86_64 ++ lib.platforms.darwin;
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
  };
}
