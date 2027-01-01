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
  version = "0.1.1-unstable-2026-12-31";

  src = fetchFromGitHub {
    owner = "concord-net";
    repo = "concord";
    rev = "c6d556a108df6e2127832515b945c9c2cc086fa1";
    hash = "sha256-84poR+Z5U/XYWgzfLGZG9YkQhAoNu+KX0SqKxRQTkRU=";
  };

  cargoHash = "sha256-bfIhUWRCm+bzbCrn3LxK75LuB3xGliImn8cOLYQIjhQ=";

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
