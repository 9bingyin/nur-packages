{
  lib,
  stdenvNoCC,
  callPackage,
  fetchFromGitHub,
  makeWrapper,
  wrapGAppsHook4,
  gobject-introspection,
  desktop-file-utils,
  gtk4,
  icoextract,
  xdg-utils,
  bash,
  coreutils,
  curl,
  file,
  findutils,
  gawk,
  gnugrep,
  gnused,
  gnutar,
  gzip,
  iproute2,
  procps,
  python3,
  util-linux,
  xz,
  writableTmpDirAsHomeHook,
  nix-update-script,
  desktopWrapper ? null,
}:
let
  runtimePath = lib.makeBinPath [
    bash
    coreutils
    curl
    file
    findutils
    gawk
    gnugrep
    gnused
    gnutar
    gzip
    iproute2
    # Temporary override for --no-pidns; see ./passt.nix.
    (callPackage ./passt.nix { })
    procps
    python3
    util-linux
    xz
  ];
in
stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "shorin-proton-wrapper";
  version = "1.2.1";

  src = fetchFromGitHub {
    owner = "SHORiN-KiWATA";
    repo = "proton-wrapper";
    tag = "v${finalAttrs.version}";
    hash = "sha256-ENk5kxILsICdZT7YaDJdi0kv9R2t+9DBhkVje6SIVIo=";
  };

  strictDeps = true;
  dontConfigure = true;
  dontBuild = true;

  nativeBuildInputs = [
    makeWrapper
    wrapGAppsHook4
    gobject-introspection
  ];
  buildInputs = [
    bash
    gtk4
    (python3.withPackages (ps: [
      ps.pygobject3
      ps.pillow
    ]))
  ];
  dontWrapGApps = true;

  postPatch = ''
    # Keep packaged runtime tools on PATH after Steam %command% resets PATH to SYSTEM_PATH.
    substituteInPlace shorin-proton-wrapper \
      --replace-fail \
        '[[ -v SYSTEM_PATH ]] && export PATH="$SYSTEM_PATH"' \
        '[[ -v SYSTEM_PATH ]] && export PATH="${runtimePath}''${SYSTEM_PATH:+:$SYSTEM_PATH}"'
  ''
  + lib.optionalString (desktopWrapper != null) ''
    substituteInPlace shorin-proton-wrapper-manager \
      --replace-fail 'self.wrapper = resolve_sibling("shorin-proton-wrapper")' \
        'self.wrapper = ${builtins.toJSON desktopWrapper}'
    substituteInPlace shorin-proton-wrapper-configure \
      --replace-fail 'env = os.environ.get("SHORIN_PROTON_WRAPPER")' \
        'env = ${builtins.toJSON desktopWrapper}'
  '';

  installPhase = ''
    runHook preInstall

    install -Dm755 -t "$out/bin" shorin-proton-wrapper shorin-proton-wrapper-manager shorin-proton-wrapper-configure
    install -Dm644 -t "$out/share/applications" shorin-proton-wrapper-*.desktop
    install -Dm644 icons/shorin-proton.png "$out/share/icons/hicolor/512x512/apps/shorin-proton.png"

    substituteInPlace "$out/share/applications/shorin-proton-wrapper-manager.desktop" \
      --replace-fail 'Exec=shorin-proton-wrapper-manager' "Exec=$out/bin/shorin-proton-wrapper-manager"
    substituteInPlace "$out/share/applications/shorin-proton-wrapper-windows-program-configure.desktop" \
      --replace-fail 'Exec=shorin-proton-wrapper-configure' "Exec=$out/bin/shorin-proton-wrapper-configure"
    substituteInPlace "$out/share/applications/shorin-proton-wrapper-run-windows-program.desktop" \
      --replace-fail 'Exec=shorin-proton-wrapper %f' "Exec=${
        if desktopWrapper == null then "$out/bin/shorin-proton-wrapper" else toString desktopWrapper
      } %f"

    runHook postInstall
  '';

  preFixup = ''
    wrapProgram "$out/bin/shorin-proton-wrapper" --prefix PATH : "${runtimePath}"
    for program in shorin-proton-wrapper-manager shorin-proton-wrapper-configure; do
      wrapGApp "$out/bin/$program" --prefix PATH : "${
        lib.makeBinPath [
          icoextract
          xdg-utils
        ]
      }"
    done
  '';

  doInstallCheck = true;
  nativeInstallCheckInputs = [
    writableTmpDirAsHomeHook
    desktop-file-utils
  ];

  installCheckPhase = ''
    runHook preInstallCheck

    env -i HOME="$HOME" LANG=C.UTF-8 "$out/bin/shorin-proton-wrapper" --help > /dev/null
    doctor_output="$(env -i HOME="$HOME" LANG=C.UTF-8 "$out/bin/shorin-proton-wrapper" --doctor)"
    grep -Fq 'pasta (netns)            ok' <<< "$doctor_output"
    grep -Fq 'nsenter (netns)          ok' <<< "$doctor_output"
    desktop-file-validate "$out"/share/applications/*.desktop
    "$out/bin/shorin-proton-wrapper-manager" --help > /dev/null

    runHook postInstallCheck
  '';

  passthru.updateScript = nix-update-script { };

  meta = {
    description = "Simple Proton wrapper for running Windows executables";
    homepage = "https://github.com/SHORiN-KiWATA/proton-wrapper";
    changelog = "https://github.com/SHORiN-KiWATA/proton-wrapper/releases/tag/${finalAttrs.src.tag}";
    license = lib.licenses.mit;
    maintainers = [ lib.maintainers._9bingyin ];
    mainProgram = "shorin-proton-wrapper";
    platforms = lib.intersectLists lib.platforms.linux (lib.platforms.x86_64 ++ lib.platforms.aarch64);
  };
})
