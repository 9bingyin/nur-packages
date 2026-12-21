{
  lib,
  buildGoModule,
  fetchFromGitHub,
  rustPackages_1_100,
  cmake,
  gitMinimal,
  go,
  pkg-config,
}:
# Upstream requires Rust 1.100. Switch back to rustPlatform once nixpkgs catches up.
let
  rustPlatform = rustPackages_1_100.rustPlatform;
in
rustPlatform.buildRustPackage (
  finalAttrs:
  let
    # build.rs forces GOFLAGS=-mod=readonly, so the module download cache has to be a file proxy.
    tsnetModules =
      (buildGoModule {
        pname = "concord-tsnet";
        inherit (finalAttrs) version src;

        modRoot = "crates/tsnet/go";
        vendorHash = "sha256-Cxk2tL5w8wgQqCCyhy5kWuO2R3P2SEAmh7zlefGlTQ0=";
        proxyVendor = true;

        env.GOTOOLCHAIN = "local";
      }).goModules;
  in
  {
    pname = "concord";
    version = "0.1.1-unstable-2026-12-20";

    src = fetchFromGitHub {
      owner = "concord-net";
      repo = "concord";
      rev = "fcd534e14290150415c52bff02509ad330499105";
      hash = "sha256-V/K8Lrfhw3JV3mN5k7OjaNe0g5injjuaxn7ujqJBA20=";
    };

    cargoHash = "sha256-tZ/OpqNh1pRK9Fpj8j4wU5p5qlOB1o1UHO0PJQj9+UE=";

    # The check compares `go env GOVERSION` with go.mod's toolchain line. The library hash is taken from this build.
    patches = [ ./relax-go-toolchain.patch ];

    cargoBuildFlags = [
      "--locked"
      "--package=concord-desktop"
    ];

    # Tests need network access, a TUN device, and root.
    doCheck = false;

    nativeBuildInputs = [
      cmake
      gitMinimal
      go
      pkg-config
      rustPlatform.bindgenHook
    ];

    # The core pins these bytes, then loads that file from a memfd. patchelf has no per-file exclude.
    stripExclude = [ "libconcord_tsnet.so" ];
    dontPatchELF = true;

    env = {
      CONCORD_TSNET_REQUIRED = "1";
      CFLAGS = "-DNDEBUG";
      CXXFLAGS = "-DNDEBUG";
    };

    preBuild = ''
      # cargoSetupHook asks for a system AWS-LC. Concord builds it from source.
      unset AWS_LC_SYS_USE_SYSTEM

      export GOCACHE=$TMPDIR/go-cache
      export GOPATH=$TMPDIR/go
      export GOMODCACHE=$TMPDIR/gomodcache
      export GOPROXY=file://${tsnetModules}
      export GOSUMDB=off
      export HOME=$TMPDIR/home
      mkdir -p "$GOCACHE" "$GOMODCACHE" "$HOME"
    '';

    # cargoInstallHook removes target/release, where the host build script writes this library.
    preInstall = ''
      libso=$(find target -name libconcord_tsnet.so -print -quit)
      if [[ -z $libso ]]; then
        echo "libconcord_tsnet.so was not produced" >&2
        find target -name '*.so' >&2 || true
        exit 1
      fi
      install -Dm755 "$libso" "$out/bin/libconcord_tsnet.so"
    '';

    doInstallCheck = true;
    installCheckPhase = ''
      runHook preInstallCheck
      "$out/bin/concord" run -h | grep -F "Usage: concord run"
      test -f "$out/bin/libconcord_tsnet.so"
      runHook postInstallCheck
    '';

    passthru = {
      inherit tsnetModules;
      updateScript = ./update.sh;
    };

    meta = {
      description = "Proxy core written in Rust that reads Clash profiles, routes connections by rules through proxy groups to an outbound protocol, and runs on its own or inside an application over a control API";
      homepage = "https://github.com/concord-net/concord";
      license = lib.licenses.gpl3Plus;
      maintainers = [ lib.maintainers._9bingyin ];
      mainProgram = "concord";
      platforms = lib.intersectLists lib.platforms.linux (lib.platforms.x86_64 ++ lib.platforms.aarch64);
    };
  }
)
