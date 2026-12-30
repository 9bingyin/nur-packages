{
  lib,
  stdenv,
  buildGoModule,
  fetchFromGitHub,
  testers,
  installShellFiles,
  git,
  rake,
  nix-update-script,
}:

buildGoModule (finalAttrs: {
  pname = "flyctl";
  version = "0.5.45";

  src = fetchFromGitHub {
    owner = "superfly";
    repo = "flyctl";
    tag = "v${finalAttrs.version}";
    postCheckout = ''
      cd "$out"
      git rev-parse HEAD > COMMIT
    '';
    hash = "sha256-MOiI0tQNbQhp9XzD0ya5C5sU11pvsOXeZ4AAPGDIkOM=";
  };

  proxyVendor = true;
  vendorHash = "sha256-Ujoc3HgaMEED9yXw4s7D/XXq0YTJD+jetVZceXOanUg=";

  subPackages = [ "." ];

  ldflags = [
    "-s"
    "-w"
    "-X github.com/superfly/flyctl/internal/buildinfo.buildDate=1970-01-01T00:00:00Z"
    "-X github.com/superfly/flyctl/internal/buildinfo.buildVersion=${finalAttrs.version}"
  ];
  tags = [ "production" ];

  __darwinAllowLocalNetworking = true;

  checkFlags =
    let
      skippedTests = [
        "TestSetupGitHubActionsToken"
      ]
      ++ lib.optionals stdenv.hostPlatform.isDarwin [
        # The sandbox prevents running sandbox-exec.
        "TestVersionWithoutHostname"

        # The login shell cannot read /etc/profile in the sandbox.
        "TestSSHShellScriptFallsBackToALoginShell"
      ];
    in
    [ "-skip=^${builtins.concatStringsSep "$|^" skippedTests}$" ];

  nativeBuildInputs = [
    installShellFiles
    git
  ];

  patches = [
    ./disable-auto-update.patch
    ./set-commit.patch
  ];

  preBuild = ''
    ldflags+=" -X github.com/superfly/flyctl/internal/buildinfo.commit=$(cat COMMIT)"
    export GOFLAGS="$GOFLAGS -buildvcs=false"
    GOOS= GOARCH= CGO_ENABLED=0 go generate ./...
  '';

  nativeCheckInputs = [ rake ];

  preCheck = ''
    HOME=$(mktemp -d)

    patchShebangs --build scripts/{bump_version,force_bump_version}.sh
    substituteInPlace internal/command/root/release_workflow_test.go \
      --replace-fail '#!/usr/bin/env bash' '#!${stdenv.shell}'
  '';

  # We override checkPhase to be able to test ./... while using subPackages
  checkPhase = ''
    runHook preCheck
    # We do not set trimpath for tests, in case they reference test assets
    export GOFLAGS=''${GOFLAGS//-trimpath/}

    buildGoDir test ./...

    runHook postCheck
  '';

  postInstall = ''
    ln -s flyctl $out/bin/fly
  ''
  + lib.optionalString (stdenv.buildPlatform.canExecute stdenv.hostPlatform) ''
    installShellCompletion --cmd flyctl \
      --bash <($out/bin/flyctl completion bash) \
      --fish <($out/bin/flyctl completion fish) \
      --zsh <($out/bin/flyctl completion zsh)
  '';

  passthru.updateScript = nix-update-script { };

  passthru.tests.version = testers.testVersion {
    package = finalAttrs.finalPackage;
    command = "HOME=$(mktemp -d) flyctl version";
    version = "v${finalAttrs.version}";
  };

  meta = {
    description = "Command line tools for fly.io services";
    downloadPage = "https://github.com/superfly/flyctl";
    homepage = "https://fly.io/";
    license = lib.licenses.asl20;
    maintainers = [ lib.maintainers._9bingyin ];
    platforms = lib.intersectLists (lib.platforms.linux ++ lib.platforms.darwin) (
      lib.platforms.x86_64 ++ lib.platforms.aarch64
    );
    mainProgram = "flyctl";
  };
})
