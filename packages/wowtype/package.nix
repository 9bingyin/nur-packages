{
  lib,
  stdenv,
  fetchFromGitHub,
  fetchurl,
  rustPlatform,
  cargo,
  rustc,
  cmake,
  kdePackages,
  pkg-config,
  gobject-introspection,
  wrapGAppsHook4,
  writableTmpDirAsHomeHook,
  alsa-lib,
  fcitx5,
  gtk4,
  libadwaita,
  python3,
}:
let
  sources = lib.importJSON ./sources.json;
in
stdenv.mkDerivation (finalAttrs: {
  pname = "wowtype";
  inherit (sources) version;

  src = fetchFromGitHub {
    owner = "Gloridust";
    repo = "WowType";
    tag = "v${finalAttrs.version}";
    hash = sources.srcHash;
  };

  cargoDeps = rustPlatform.fetchCargoVendor {
    inherit (finalAttrs) pname version src;
    hash = sources.cargoHash;
  };

  data = fetchurl {
    url = "https://github.com/Gloridust/WowType/releases/download/v${finalAttrs.version}/wowtype-data-rime-ice-${sources.data.version}.tar.gz";
    hash = sources.data.hash;
  };

  patches = [
    ./disable-auto-update.patch
  ];

  strictDeps = true;

  nativeBuildInputs = [
    rustPlatform.cargoSetupHook
    cargo
    rustc
    cmake
    kdePackages.extra-cmake-modules
    pkg-config
    gobject-introspection
    wrapGAppsHook4
  ];

  buildInputs = [
    alsa-lib
    fcitx5
    gtk4
    libadwaita
    (python3.withPackages (ps: [ ps.pygobject3 ]))
  ];

  # Point the self-check tool to the bundled dictionary directory.
  postPatch = ''
    substituteInPlace core/src/bin/check.rs \
      --replace-fail /usr/share/wowtype "$out/share/wowtype"
  '';

  # The fcitx5 addon statically links target/release/libwowtype_core.a during CMake configuration.
  preConfigure = ''
    cargo build --release --frozen --offline -j "$NIX_BUILD_CORES" -p wowtype-core
  '';

  cmakeDir = "../fcitx5-addon";
  cmakeFlags = [
    (lib.cmakeFeature "WOWTYPE_VERSION" finalAttrs.version)
    (lib.cmakeFeature "FCITX_INSTALL_PKGDATADIR" "${placeholder "out"}/share/fcitx5")
  ];

  postInstall = ''
    rm -rf "$out/include"
    for bin in wowtype-check wowtype-show wowtype-sync; do
      install -Dm755 "../target/release/$bin" "$out/bin/$bin"
    done

    mkdir -p data
    tar -xzf "$data" -C data
    install -Dm644 -t "$out/share/wowtype" data/lexicon.tsv data/english.txt data/words.lm
    if [ -f data/DATA-MANIFEST ]; then
      install -Dm644 -t "$out/share/wowtype" data/DATA-MANIFEST
    fi
    if [ -f data/nnlm.bin ]; then
      install -Dm644 -t "$out/share/wowtype" data/nnlm.bin
    fi
    install -Dm644 ../README.md "$out/share/doc/wowtype/README.md"
    install -Dm644 data/SOURCE.txt "$out/share/doc/wowtype/DATA-SOURCE.txt"
    echo ${sources.data.version} > "$out/share/doc/wowtype/DATA-VERSION"
    install -Dm644 data/LICENSE "$out/share/licenses/wowtype/LICENSE.rime-ice"
    if [ -f data/wubi86.tsv ]; then
      install -Dm644 -t "$out/share/wowtype" data/wubi86.tsv
      install -Dm644 -t "$out/share/doc/wowtype" data/WUBI-SOURCE.txt data/WUBI-AUTHORS
      install -Dm644 data/WUBI-LICENSE "$out/share/licenses/wowtype/LICENSE.rime-wubi"
    fi

    substituteInPlace "$out/bin/wowtype-config" \
      --replace-fail /usr/share/wowtype "$out/share/wowtype" \
      --replace-fail /usr/share/doc/wowtype "$out/share/doc/wowtype"
  '';

  dontWrapGApps = true;
  postFixup = ''
    wrapGApp "$out/bin/wowtype-config"
  '';

  doInstallCheck = stdenv.buildPlatform.canExecute stdenv.hostPlatform;
  nativeInstallCheckInputs = [ writableTmpDirAsHomeHook ];
  installCheckPhase = ''
    runHook preInstallCheck

    # Mirror the read-only Nix store so lexicon.tsv.wcache goes to XDG cache instead of $out.
    chmod a-w "$out/share/wowtype"
    test -f "$out/lib/fcitx5/libwowtype.so"
    test -f "$out/share/fcitx5/addon/wowtype.conf"
    test -f "$out/share/fcitx5/inputmethod/wowtype.conf"
    test -s "$out/share/wowtype/words.lm"
    "$out/bin/wowtype-check"
    "$out/bin/wowtype-show" --lexicon "$out/share/wowtype/lexicon.tsv" nihao | grep -q '1\.你好'
    "$out/bin/wowtype-config" --self-test
    "$out/bin/wowtype-sync" status --state "$TMPDIR/sync.json" | grep -q '"paired":false'
    test ! -e "$out/share/wowtype/lexicon.tsv.wcache"
    chmod u+w "$out/share/wowtype"

    runHook postInstallCheck
  '';

  passthru.updateScript = ./update.ts;

  meta = {
    description = "WeChat-style pinyin input method for fcitx5, with bundled dictionaries and language model";
    homepage = "https://github.com/Gloridust/WowType";
    changelog = "https://github.com/Gloridust/WowType/releases/tag/${finalAttrs.src.tag}";
    license = with lib.licenses; [
      mit
      asl20
      unicode-30
      gpl3Only
      cc-by-sa-40
      lgpl3Only
    ];
    maintainers = [ lib.maintainers._9bingyin ];
    mainProgram = "wowtype-config";
    platforms = lib.intersectLists lib.platforms.linux (lib.platforms.x86_64 ++ lib.platforms.aarch64);
  };
})
