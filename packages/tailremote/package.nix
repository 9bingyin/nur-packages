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
  libei,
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
  systemd,
  versionCheckHook,
  wayland,
  wayland-protocols,
  wayland-scanner,
  wl-clipboard,
  writableTmpDirAsHomeHook,
}:

stdenv.mkDerivation (finalAttrs: {
  pname = "tailremote";
  version = "2.4.0";

  src = fetchFromGitHub {
    owner = "LewisOrton";
    repo = "tailremote";
    tag = "v${finalAttrs.version}";
    hash = "sha256-c/jTMfn/e9LEkA/PY+hLlNkHVrm44jfH2gSisNoMhh0=";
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
    libei
    openssl
    pipewire
    systemd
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
    # The update test looks for curl in /usr/bin or /bin.
    substituteInPlace linux/tests/test_update_check.c \
      --replace-fail \
        'const char *curl_real = access("/usr/bin/curl", X_OK) == 0 ? "/usr/bin/curl" : "/bin/curl";' \
        'const char *curl_real = "${lib.getExe curl}";'
    # libx264 and libopenh264 are optional runtime dlopen targets, not build inputs.
    substituteInPlace linux/tests/test_encoder_sw.c \
      --replace-fail \
        'CHECK(tr_sw_probe(&has_h264, &has_hevc, vendor, sizeof(vendor)) == true);' \
        'if (!tr_sw_probe(&has_h264, &has_hevc, vendor, sizeof(vendor))) { printf("[skip] no H.264 encoder library installed\n"); return 0; }'
    # The sandbox has no multicast-capable interface, so skip only the live
    # mDNS round-trips and keep the packet encoding checks.
    substituteInPlace linux/tests/test_mdns.c \
      --replace-fail \
        '    tr_mdns_t *mdns = tr_mdns_start(&cfg);
        CHECK(mdns != NULL);
        CHECK(tr_mdns_matches(mdns, &cfg));' \
        '    tr_mdns_t *mdns = tr_mdns_start(&cfg);
        if (mdns != NULL) {
        CHECK(tr_mdns_matches(mdns, &cfg));' \
      --replace-fail \
        '    close(sock);
        tr_mdns_stop(mdns);

        /* Tailscale Serve URL mode' \
        '    close(sock);
        tr_mdns_stop(mdns);
        }

        /* Tailscale Serve URL mode' \
      --replace-fail \
        '    tr_mdns_t *ts_mdns = tr_mdns_start(&ts_cfg);
        CHECK(ts_mdns != NULL);
        CHECK(tr_mdns_matches(ts_mdns, &ts_cfg));
        CHECK(!tr_mdns_matches(ts_mdns, &cfg));' \
        '    tr_mdns_t *ts_mdns = tr_mdns_start(&ts_cfg);
        if (ts_mdns != NULL) {
        CHECK(tr_mdns_matches(ts_mdns, &ts_cfg));
        CHECK(!tr_mdns_matches(ts_mdns, &cfg));
        struct timeval tv = {2, 0};
        struct sockaddr_in dst;
        memset(&dst, 0, sizeof(dst));
        dst.sin_family = AF_INET;
        dst.sin_port = htons(5353);
        inet_pton(AF_INET, "224.0.0.251", &dst.sin_addr);
        ssize_t sent;
        ssize_t got;' \
      --replace-fail \
        '    close(ts_sock);
        tr_mdns_stop(ts_mdns);

        printf("test_mdns: ALL PASSED\n");' \
        '    close(ts_sock);
        tr_mdns_stop(ts_mdns);
        }

        printf("test_mdns: ALL PASSED\n");'
  '';

  nativeCheckInputs = [ writableTmpDirAsHomeHook ];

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

  passthru.updateScript = nix-update-script { };

  meta = {
    description = "Pure-C11 remote desktop host for Hyprland, Omarchy & Wayland over Tailscale";
    homepage = "https://tailremote.com";
    changelog = "https://github.com/LewisOrton/tailremote/releases/tag/v${finalAttrs.version}";
    license = lib.licenses.agpl3Only;
    maintainers = [ lib.maintainers._9bingyin ];
    mainProgram = "tailremote";
    platforms = lib.intersectLists lib.platforms.linux (lib.platforms.x86_64 ++ lib.platforms.aarch64);
  };
})
