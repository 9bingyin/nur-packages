{
  lib,
  stdenv,
  buildNpmPackage,
  bun,
  libxcb,
  fetchurl,
  nix-update-script,
  versionCheckHook,
  writableTmpDirAsHomeHook,
  ripgrep,
  fd,
  makeBinaryWrapper,
}:
let
  inherit (stdenv.hostPlatform.node) platform arch;
  target = "${platform}-${arch}";
in
buildNpmPackage (finalAttrs: {
  pname = "pi-coding-agent";
  version = "1.10.0";

  # The provider model catalog (packages/ai/src/providers/data/) is gitignored
  # upstream, but included in the release tarball unlike the Git tag archive.
  src = fetchurl {
    url = "https://github.com/earendil-works/pi/releases/download/v${finalAttrs.version}/pi-${finalAttrs.version}-source.tar.gz";
    hash = "sha256-cvcNjpz6Qwp6smdhZV5uJA+3BudkGvg3fEgeIWaxphI=";
  };

  npmDepsHash = "sha256-Y9cQ9Ow4hC/nY7fxpDziEPU3BNVZXsWXYHvYQGI7X30=";

  # Skip native module rebuild for unneeded workspaces (e.g. canvas from web-ui)
  npmRebuildFlags = [ "--ignore-scripts" ];

  nativeBuildInputs = [
    bun
    makeBinaryWrapper
  ];

  buildInputs = lib.optionals stdenv.hostPlatform.isLinux [ libxcb ];

  # Stripping removes the JavaScript bundle embedded by Bun.
  dontStrip = true;

  postPatch = ''
    # Reuse the Nix-provided Bun instead of downloading a target runtime.
    substituteInPlace scripts/build-binaries.sh \
      --replace-fail '--target="$bun_target"' '--target=bun --minify --sourcemap --bytecode --format=esm'
  ''
  + lib.optionalString stdenv.hostPlatform.isDarwin ''
    substituteInPlace packages/tui/native/darwin/build.sh \
      --replace-fail 'build x64 x86_64-apple-macos10.15' ""
  '';

  buildPhase = ''
    runHook preBuild

    bash packages/tui/native/${platform}/build.sh
    bash scripts/build-binaries.sh --skip-install --offline-model-data \
      --platform ${target} --out "$PWD/binaries"

    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall

    mkdir -p "$out/libexec"
    mv binaries/${target} "$out/libexec/pi"
    # Bun already embeds the source maps in the executable.
    rm -f "$out/libexec/pi/"*.map

    makeBinaryWrapper "$out/libexec/pi/pi" "$out/bin/pi" \
      --prefix PATH : ${
        lib.makeBinPath [
          ripgrep
          fd
        ]
      } \
      --set-default PI_SKIP_VERSION_CHECK 1

    runHook postInstall
  '';

  doInstallCheck = true;
  nativeInstallCheckInputs = [
    writableTmpDirAsHomeHook
    versionCheckHook
  ];
  versionCheckKeepEnvironment = [ "HOME" ];
  versionCheckProgramArg = "--version";

  passthru.updateScript = nix-update-script { };

  meta = {
    description = "Coding agent CLI with read, bash, edit, write tools and session management";
    homepage = "https://pi.dev/";
    downloadPage = "https://github.com/earendil-works/pi/releases";
    changelog = "https://github.com/earendil-works/pi/blob/v${finalAttrs.version}/packages/coding-agent/CHANGELOG.md";
    license = lib.licenses.mit;
    sourceProvenance = with lib.sourceTypes; [
      fromSource
      binaryNativeCode
      binaryBytecode
    ];
    maintainers = [ lib.maintainers._9bingyin ];
    mainProgram = "pi";
    platforms = lib.intersectLists (lib.platforms.linux ++ lib.platforms.darwin) (
      lib.platforms.x86_64 ++ lib.platforms.aarch64
    );
  };
})
