{
  lib,
  stdenvNoCC,
  fetchurl,
  _7zz,
  makeBinaryWrapper,
  makeShellWrapper,
  autoPatchelfHook,
  patchelf,
  dpkg,
  stdenv,
  qt6,
  libdrm,
  glib,
  libglvnd,
  nix,
  pipewire,
  libpulseaudio,
  vulkan-loader,
  wayland,
  libxcb,
  xcbutilwm,
  xdg-utils,
  cacert,
  ffmpeg_9-headless,
  libva-minimal,
  makeFontsConf,
  liberation_ttf_v2,
}:

let
  inherit (stdenvNoCC.hostPlatform) isDarwin isLinux system;
  sources = lib.importJSON ./sources.json;
  source = sources.${system} or (throw "ladybird-bin: unsupported system ${system}");
  fontsConf = makeFontsConf {
    fontDirectories = [ liberation_ttf_v2 ];
    # Keep NixOS system fonts without loading rules too new for the bundled Fontconfig.
    includes = [ "/etc/fonts/conf.d/00-nixos-cache.conf" ];
  };
in
stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "ladybird-bin";
  inherit (sources) version;

  strictDeps = true;

  src = fetchurl {
    # Debian's Ubuntu revision contains a tilde, which is invalid in a store name.
    name = "ladybird-${finalAttrs.version}.${if isDarwin then "dmg" else "deb"}";
    inherit (source) url hash;
  };

  sourceRoot = if isDarwin then "." else "root";

  nativeBuildInputs =
    lib.optionals isDarwin [
      _7zz
      makeBinaryWrapper
    ]
    ++ lib.optionals isLinux [
      autoPatchelfHook
      dpkg
      makeShellWrapper
      patchelf
      qt6.wrapQtAppsHook
    ];

  buildInputs = lib.optionals isLinux [
    stdenv.cc.cc.lib
    qt6.qtbase
    qt6.qtpositioning
    qt6.qtwayland
    libdrm
    glib
    libglvnd
    pipewire
    libpulseaudio
    vulkan-loader
    wayland
    libxcb
    xcbutilwm
  ];

  # The video decoder loads libva-drm with dlopen.
  runtimeDependencies = lib.optional isLinux (lib.getLib libva-minimal);

  unpackPhase = lib.optionalString isDarwin ''
    runHook preUnpack
    7zz x -snld -sns- "$src" >/dev/null
    runHook postUnpack
  '';

  dontPatch = true;
  dontConfigure = true;
  dontBuild = true;
  dontFixup = isDarwin;
  dontStrip = true;
  dontWrapQtApps = true;

  # SDL probes these optional backends at runtime.
  autoPatchelfIgnoreMissingDeps = [
    "libGLES_CM.so.1"
    "libsteam_api.so"
  ];

  installPhase =
    if isDarwin then
      ''
        runHook preInstall

        mkdir -p "$out/Applications" "$out/bin"
        cp -R Ladybird.app "$out/Applications/Ladybird.app"
        makeWrapper "$out/Applications/Ladybird.app/Contents/MacOS/ladybird" "$out/bin/ladybird"

        runHook postInstall
      ''
    else
      ''
        runHook preInstall

        mkdir -p "$out/libexec" "$out/bin"
        cp -R opt/ladybird "$out/libexec/"
        cp -R usr/share "$out/"
        substituteInPlace "$out/share/applications/org.ladybird.Ladybird.desktop" \
          "$out/share/dbus-1/services/org.ladybird.Ladybird.service" \
          --replace-fail /opt/ladybird/bin/ladybird "$out/bin/ladybird"

        runHook postInstall
      '';

  preFixup = lib.optionalString isLinux ''
    addAutoPatchelfSearchPath "$out/libexec/ladybird/lib"
    # ANGLE loads EGL after the GPU sandbox has restricted library access.
    patchelf --add-needed libEGL.so.1 "$out/libexec/ladybird/libexec/ladybird-gpu"
    # Ladybird's GPU sandbox allows EGL search directories, but NixOS driver
    # dependencies live in separate store paths. See LadybirdBrowser/ladybird#15448.
    makeShellWrapper "$out/libexec/ladybird/bin/ladybird" "$out/bin/ladybird" \
      "''${qtWrapperArgs[@]}" \
      --prefix PATH : ${lib.makeBinPath [ xdg-utils ]} \
      --suffix XDG_DATA_DIRS : "${libglvnd.driverLink}/share" \
      --run '
        if [[ -d ${libglvnd.driverLink} ]]; then
          export __EGL_VENDOR_LIBRARY_DIRS="''${__EGL_VENDOR_LIBRARY_DIRS:-${libglvnd.driverLink}/share/glvnd/egl_vendor.d}"
          while IFS= read -r path; do
            if [[ -d "$path/lib" ]]; then
              __EGL_VENDOR_LIBRARY_DIRS+=":$path/lib"
            fi
          done < <(${lib.getExe' nix "nix-store"} --store auto -qR ${libglvnd.driverLink})
        fi
      ' \
      --set-default FONTCONFIG_FILE "${fontsConf}" \
      --set-default LADYBIRD_SYSTEM_FFMPEG_LIBAVCODEC "${lib.getLib ffmpeg_9-headless}/lib/libavcodec.so" \
      --append-flag --certificate \
      --append-flag "${cacert}/etc/ssl/certs/ca-bundle.crt"
  '';

  passthru.updateScript = ./update.ts;

  meta = {
    description = "Independent web browser with its own standards-based engine";
    homepage = "https://ladybird.org";
    downloadPage = "https://ladybird.org/download/";
    changelog = "https://github.com/LadybirdBrowser/ladybird/releases/tag/${finalAttrs.version}";
    license = lib.licenses.bsd2;
    maintainers = [ lib.maintainers._9bingyin ];
    mainProgram = "ladybird";
    mainDarwinApp = "Ladybird.app";
    platforms = lib.intersectLists (lib.platforms.linux ++ lib.platforms.darwin) (
      lib.platforms.x86_64 ++ lib.platforms.aarch64
    );
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
  };
})
