{
  lib,
  rustPlatform,
  fetchFromGitHub,
  pkg-config,
  oniguruma,
  nix-update-script,
}:
rustPlatform.buildRustPackage rec {
  pname = "longbridge-terminal";
  version = "0.34.0";

  src = fetchFromGitHub {
    owner = "longbridge";
    repo = "longbridge-terminal";
    rev = "v${version}";
    hash = "sha256-t6qF4i2SKSuhR+D7HuBI1iDTd0zO2iBd1X7RiS+Tp/M=";
  };

  cargoHash = "sha256-WIWicwWcEYeo9VrppSAe6BdbVwzksnDQ5fzk5W8JCk8=";

  nativeBuildInputs = [ pkg-config ];
  buildInputs = [ oniguruma ];

  __darwinAllowLocalNetworking = true;

  preCheck = ''
    export HOME=$(mktemp -d)
  '';

  checkFlags = [
    # Upstream expects the debug-only /debug command in a release-profile test.
    "--skip=ai::tui::tests::every_name_and_alias_resolves"
  ];

  passthru.updateScript = nix-update-script {
    extraArgs = [ "--use-github-releases" ];
  };

  meta = with lib; {
    description = "AI-native CLI for the Longbridge trading platform";
    homepage = "https://github.com/longbridge/longbridge-terminal";
    license = licenses.mit;
    maintainers = [ lib.maintainers._9bingyin ];
    mainProgram = "longbridge";
    platforms = intersectLists (platforms.linux ++ platforms.darwin) (
      platforms.x86_64 ++ platforms.aarch64
    );
  };
}
