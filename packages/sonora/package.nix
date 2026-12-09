{
  lib,
  stdenv,
  fetchFromGitHub,
  rustPackages_1_100,
  cmake,
  installShellFiles,
  makeBinaryWrapper,
  mold,
  nix-update-script,
  pkg-config,
  symlinkJoin,
  writeShellScript,
  alsa-lib,
  alsa-lib-with-plugins,
  alsa-plugins,
  dbus,
  fontconfig,
  freetype,
  glib-networking,
  gsettings-desktop-schemas,
  gst_all_1,
  gtk3,
  libpulseaudio,
  libx11,
  libxcb,
  libxcursor,
  libxi,
  libxkbcommon,
  pipewire,
  sqlite,
  vulkan-loader,
  wayland,
  webkitgtk_4_1,
}:
# Upstream requires Rust 1.100 (std::mem::DropGuard); switch back to rustPlatform once nixpkgs catches up.
rustPackages_1_100.rustPlatform.buildRustPackage (finalAttrs: {
  pname = "sonora";
  version = "0.53.0";

  src = fetchFromGitHub {
    owner = "sonorahq";
    repo = "sonora";
    tag = "v${finalAttrs.version}";
    hash = "sha256-+r2uj/7hlDzuVYzBkSzFpewa9o3FMllinxTkWT9eZwA=";
  };

  cargoHash = "sha256-4ne7JCq2ssgvBih3CuVlLGXqE5tOedUhXp5/ZySduA8=";

  strictDeps = true;

  cargoBuildFlags = [ "--package=sonora" ];
  doCheck = false;

  nativeBuildInputs = [
    cmake
    installShellFiles
    makeBinaryWrapper
    mold
    pkg-config
  ];

  buildInputs = [
    dbus
    fontconfig
    libx11
    libxcb
    libxkbcommon
    pipewire
    sqlite
    stdenv.cc.cc.lib
    (alsa-lib-with-plugins.override {
      plugins = [
        alsa-plugins
        pipewire
      ];
    })
  ];

  env = {
    # Soloist is downloaded at runtime and needs the Nix dynamic linker and audio libraries.
    SONORA_SOLOIST_LAUNCHER = writeShellScript "sonora-soloist" ''
      if [[ $HOME && ! -v PIPEWIRE_CONFIG_DIR && ! -v PIPEWIRE_CONFIG_PREFIX && ! -v PIPEWIRE_CONFIG_NAME ]]; then
        for config in "''${XDG_CONFIG_HOME:-$HOME/.config}"/pipewire/{client.conf,client.conf.d/*.conf} \
          "$HOME"/.config/pipewire/{client.conf,client.conf.d/*.conf} \
          /{etc,usr/share}/pipewire/{client.conf,client.conf.d/*.conf}; do
          [[ -r $config ]] && break
        done
        [[ -r $config ]] || export PIPEWIRE_CONFIG_DIR=${pipewire}/share/pipewire
      fi
      exec ${stdenv.cc.bintools.dynamicLinker} \
        --library-path ${
          lib.makeLibraryPath [
            stdenv.cc.cc.lib
            pipewire
            libpulseaudio
          ]
        } --argv0 "$1" "$@"
    '';
  };

  postInstall = ''
    install -Dm444 assets/linux/sonora.desktop "$out/share/applications/sonora.desktop"
    install -Dm444 assets/linux/sonora.svg "$out/share/icons/hicolor/scalable/apps/sonora.svg"
    for icon in assets/linux/icons/hicolor/*/apps/sonora.png; do
      size="$(basename "$(dirname "$(dirname "$icon")")")"
      install -Dm444 "$icon" "$out/share/icons/hicolor/$size/apps/sonora.png"
    done

    install -Dm444 COPYING "$out/share/licenses/sonora/LICENSE"
    install -Dm444 docs/THIRD-PARTY.md "$out/share/licenses/sonora/THIRD-PARTY.md"
    install -Dm444 assets/fonts/LICENSE.txt "$out/share/licenses/sonora/LICENSE.Inter"
    for licence in assets/icons/*/LICENSE; do
      pack="$(basename "$(dirname "$licence")")"
      install -Dm444 "$licence" "$out/share/licenses/sonora/icons/LICENSE.$pack"
    done
    install -Dm444 assets/icons/LICENSE "$out/share/licenses/sonora/icons/LICENSE"

    ${lib.optionalString (stdenv.buildPlatform.canExecute stdenv.hostPlatform) ''
      installShellCompletion --cmd sonora \
        --bash <("$out/bin/sonora" completions bash) \
        --zsh <("$out/bin/sonora" completions zsh) \
        --fish <("$out/bin/sonora" completions fish)
    ''}
  '';

  # Expose dlopen runtime libraries and WebKit/GStreamer/ALSA environment.
  postFixup = ''
    patchelf --add-rpath ${
      lib.makeLibraryPath [
        alsa-lib
        dbus
        fontconfig
        freetype
        glib-networking
        libx11
        libxcb
        libxcursor
        libxi
        libxkbcommon
        stdenv.cc.cc.lib
        vulkan-loader
        wayland
        webkitgtk_4_1
      ]
    } "$out/bin/sonora"

    wrapProgram "$out/bin/sonora" \
      --set ALSA_PLUGIN_DIR ${
        symlinkJoin {
          name = "sonora-alsa-plugins";
          paths = [
            "${pipewire}/lib/alsa-lib"
            "${alsa-plugins}/lib/alsa-lib"
          ];
        }
      } \
      --prefix GIO_EXTRA_MODULES : ${glib-networking}/lib/gio/modules \
      --prefix GST_PLUGIN_SYSTEM_PATH_1_0 : ${
        lib.makeSearchPathOutput "lib" "lib/gstreamer-1.0" (
          with gst_all_1;
          [
            gstreamer
            gst-plugins-base
            gst-plugins-good
          ]
        )
      } \
      --prefix XDG_DATA_DIRS : ${
        lib.concatMapStringsSep ":" (pkg: "${pkg}/share/gsettings-schemas/${pkg.name}") [
          gsettings-desktop-schemas
          gtk3
        ]
      }
  '';

  doInstallCheck = stdenv.buildPlatform.canExecute stdenv.hostPlatform;
  installCheckPhase = ''
    runHook preInstallCheck

    "$out/bin/sonora" --version | grep -Fq "$version"
    "$out/bin/sonora" completions bash > /dev/null

    runHook postInstallCheck
  '';

  passthru.updateScript = nix-update-script {
    extraArgs = [ "--use-github-releases" ];
  };

  meta = {
    description = "Native, familiar music streaming client";
    homepage = "https://sonorahq.org/";
    changelog = "https://github.com/sonorahq/sonora/releases/tag/${finalAttrs.src.tag}";
    license = with lib.licenses; [
      gpl3Plus
      ofl
      isc
      mit
      asl20
      cc-by-40
      cc0
      cc-by-sa-40
    ];
    maintainers = [ lib.maintainers._9bingyin ];
    mainProgram = "sonora";
    platforms = lib.intersectLists lib.platforms.linux (lib.platforms.x86_64 ++ lib.platforms.aarch64);
  };
})
