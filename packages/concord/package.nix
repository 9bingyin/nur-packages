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
  version = "0.1.1-unstable-2027-01-02";

  src = fetchFromGitHub {
    owner = "concord-net";
    repo = "concord";
    rev = "6e7e57e4fd0ba36f7aec7c608ac0359ffd6a59e7";
    hash = "sha256-ErIBy5DcQWn++riKlFBeG+nKw4tcaL6yi9hpZgkyjRU=";
  };

  cargoHash = "sha256-8hoqYtf8QY1XuwjRV6H/3yWhSKKt+HH9xKu+piM0d1c=";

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
