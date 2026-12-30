{
  lib,
  fetchFromGitHub,
  rustPackages_1_100,
  cmake,
  gitMinimal,
  pkg-config,
}:
# Upstream requires Rust 1.100. Switch back to rustPlatform once nixpkgs catches up.
let
  rustPlatform = rustPackages_1_100.rustPlatform;
in
rustPlatform.buildRustPackage {
  pname = "concord";
  version = "0.1.1-unstable-2026-12-29";

  src = fetchFromGitHub {
    owner = "concord-net";
    repo = "concord";
    rev = "6c554b4ef528eab5ab246ccfeb2dd3ad6b50b517";
    hash = "sha256-dJs8t3U9quS2vhzFBI9pLMkurWHTIgfvWx7RfBU0Is8=";
  };

  cargoHash = "sha256-oNeGT5na9GKgnMEeQYPJbH11pU/r2WRpHmSJEPgAjyQ=";

  cargoBuildFlags = [
    "--locked"
    "--package=concord-desktop"
  ];

  # Tests need network access, a TUN device, and root.
  doCheck = false;

  nativeBuildInputs = [
    cmake
    gitMinimal
    pkg-config
    rustPlatform.bindgenHook
  ];

  env = {
    CFLAGS = "-DNDEBUG";
    CXXFLAGS = "-DNDEBUG";
  };

  preBuild = ''
    # cargoSetupHook asks for a system AWS-LC. Concord builds it from source.
    unset AWS_LC_SYS_USE_SYSTEM
  '';

  doInstallCheck = true;
  installCheckPhase = ''
    runHook preInstallCheck
    "$out/bin/concord" run -h | grep -F "Usage: concord run"
    runHook postInstallCheck
  '';

  passthru.updateScript = ./update.sh;

  meta = {
    description = "Proxy core written in Rust that reads Clash profiles, routes connections by rules through proxy groups to an outbound protocol, and runs on its own or inside an application over a control API";
    homepage = "https://github.com/concord-net/concord";
    license = lib.licenses.gpl3Plus;
    maintainers = [ lib.maintainers._9bingyin ];
    mainProgram = "concord";
    platforms = lib.intersectLists lib.platforms.linux (lib.platforms.x86_64 ++ lib.platforms.aarch64);
  };
}
