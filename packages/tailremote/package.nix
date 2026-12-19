{
  lib,
  stdenv,
  fetchFromGitHub,
  addDriverRunpath,
  cairo,
  cmake,
  coreutils,
  curl,
  esbuild,
  glib,
  libgbm,
  libva,
  libxkbcommon,
  makeBinaryWrapper,
  ninja,
  nix-update-script,
  nodejs,
  openssl,
  pango,
  pipewire,
  pkg-config,
  python3,
  versionCheckHook,
  wayland,
  wayland-protocols,
  wayland-scanner,
  wl-clipboard,
}:

stdenv.mkDerivation (finalAttrs: {
  pname = "tailremote";
  version = "2.3.0";

  src = fetchFromGitHub {
    owner = "LewisOrton";
    repo = "tailremote";
    tag = "v${finalAttrs.version}";
    hash = "sha256-lt0wsZfiGk+h3XGplir8SryqoZTtj0ILFNCxUnJQo6M=";
  };

  strictDeps = true;

  nativeBuildInputs = [
    cmake
    coreutils
    esbuild
    makeBinaryWrapper
    ninja
    nodejs
    pkg-config
    python3
    wayland-scanner
  ];

  buildInputs = [
    openssl
    pipewire
    wayland
    wayland-protocols
  ];

  cmakeDir = "../linux";

  # Upstream passes -flto manually. Slim LTO objects need gcc-ar so the
  # static archives keep a symbol index the linker can extract.
  cmakeFlags = [
    (lib.cmakeFeature "TAILREMOTE_VERSION" finalAttrs.version)
    (lib.cmakeFeature "CMAKE_AR" "${stdenv.cc.cc}/bin/gcc-ar")
    (lib.cmakeFeature "CMAKE_RANLIB" "${stdenv.cc.cc}/bin/gcc-ranlib")
    (lib.cmakeFeature "CMAKE_NM" "${stdenv.cc.cc}/bin/gcc-nm")
  ];

  postPatch = ''
    substituteInPlace linux/src/main.c \
      --replace-fail /usr/share/tailremote/web "$out/share/tailremote/web"
    # The NixOS system profile resolves into the root-owned, sticky Nix store (1775).
    substituteInPlace linux/src/tr_tailscale.c \
      --replace-fail /usr/bin/tailscale /run/current-system/sw/bin/tailscale \
      --replace-fail '|| (st.st_mode & 0022) != 0) {' \
        '|| ((st.st_mode & 0022) != 0 && !(strcmp(dir, "${builtins.storeDir}") == 0 && (st.st_mode & 07777) == 01775))) {'
    # The sandbox's /tmp does not satisfy the cache directory permission check.
    substituteInPlace linux/tests/test_wol.c \
      --replace-fail /tmp/tr_test_wol_cache_ /tmp/tr_test_wol/cache_
    # The proc tests put only /usr/bin and /bin on PATH. mv lives in coreutils.
    substituteInPlace linux/tests/test_proc.c \
      --replace-fail 'char path_env[256];' 'char path_env[1024];' \
      --replace-fail 'char path_env[384];' 'char path_env[1024];' \
      --replace-fail /usr/bin:/bin "${coreutils}/bin:/bin"
  '';

  doCheck = true;

  installPhase = ''
    runHook preInstall

    install -Dm755 tailremote "$out/bin/tailremote"
    install -Dm644 "$src/linux/packaging/tailremote-host.service" \
      "$out/lib/systemd/user/tailremote-host.service"
    install -Dm644 "$src/linux/packaging/tailremote.desktop" \
      "$out/share/applications/tailremote.desktop"
    substituteInPlace \
      "$out/lib/systemd/user/tailremote-host.service" \
      "$out/share/applications/tailremote.desktop" \
      --replace-fail /usr/bin/tailremote "$out/bin/tailremote"

    install -Dm755 "$src/linux/packaging/waybar-tailremote.sh" \
      "$out/share/tailremote/waybar-tailremote.sh"
    substituteInPlace "$out/share/tailremote/waybar-tailremote.sh" \
      --replace-fail 'tr -d' '${coreutils}/bin/tr -d' \
      --replace-fail 'curl -fsS' '${lib.getExe curl} -fsS'

    mkdir -p "$out/share/tailremote/web"
    cp -a --no-preserve=mode "$src/web/." "$out/share/tailremote/web/"
    chmod -R u+w "$out/share/tailremote/web"
    python3 "$src/scripts/minify-web.py" "$out/share/tailremote/web"

    install -dm755 "$out/share/icons/hicolor/scalable/apps"
    ln -s "$out/share/tailremote/web/icon.svg" \
      "$out/share/icons/hicolor/scalable/apps/tailremote.svg"
    install -dm755 "$out/share/icons/hicolor/180x180/apps"
    ln -s "$out/share/tailremote/web/icon-180.png" \
      "$out/share/icons/hicolor/180x180/apps/tailremote.png"

    install -Dm644 "$src/LICENSE" "$out/share/licenses/tailremote/LICENSE"

    runHook postInstall
  '';

  # These libraries are loaded with dlopen(), including NVENC from the system driver.
  postFixup = ''
    wrapProgram "$out/bin/tailremote" \
      --prefix LD_LIBRARY_PATH : ${
        lib.makeLibraryPath [
          cairo
          curl
          glib
          libgbm
          libva
          libxkbcommon
          pango
          wayland
        ]
      } \
      --suffix LD_LIBRARY_PATH : ${addDriverRunpath.driverLink}/lib \
      --suffix PATH : ${lib.makeBinPath [ wl-clipboard ]}
  '';

  nativeInstallCheckInputs = [ versionCheckHook ];
  doInstallCheck = true;

  passthru.updateScript = nix-update-script {
    # v2.3.1 is a macOS-only hotfix.
    extraArgs = [ ''--version-regex=^v(?!2\.3\.1$)([0-9]+\.[0-9]+\.[0-9]+)$'' ];
  };

  meta = {
    description = "Remote desktop host for Hyprland over Tailscale or LAN";
    homepage = "https://tailremote.com";
    changelog = "https://github.com/LewisOrton/tailremote/releases/tag/v${finalAttrs.version}";
    license = lib.licenses.agpl3Only;
    maintainers = [ lib.maintainers._9bingyin ];
    mainProgram = "tailremote";
    platforms = lib.intersectLists lib.platforms.linux (lib.platforms.x86_64 ++ lib.platforms.aarch64);
  };
})
