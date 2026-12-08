{
  lib,
  stdenv,
  fetchFromGitHub,
  fetchPnpmDeps,
  pnpmConfigHook,
  pnpm,
  nodejs,
  makeWrapper,
  autoPatchelfHook,
  llvmPackages,
  musl,
  cacert,
  jq,
  moreutils,
  versionCheckHook,
  writableTmpDirAsHomeHook,
  nix-update-script,
}:
stdenv.mkDerivation (finalAttrs: {
  pname = "cf";
  version = "1.0.0-rc.9";

  src = fetchFromGitHub {
    owner = "cloudflare";
    repo = "cf";
    tag = "cf@${finalAttrs.version}";
    hash = "sha256-kAsWRe+5F3ikfX3PeUPZpWdo9YdPhGP7gllbynopL2w=";
  };

  pnpmDeps = fetchPnpmDeps {
    inherit (finalAttrs)
      pname
      version
      src
      postPatch
      pnpmWorkspaces
      ;
    inherit pnpm;
    fetcherVersion = 4;
    hash = "sha256-h67h/+1eg4bhgfWgVBzq2GtMldHbRpevpT0E6dQnrF4=";

    # Normalize Darwin's empty links directory: https://github.com/NixOS/nixpkgs/pull/575633.
    preFixup = ''
      rm -rf "$storePath"/{v3,v10,v11}/links
    '';
  };

  pnpmWorkspaces = [ "cf" ];

  postPatch = ''
    jq 'del(.packageManager)' package.json | sponge package.json
  '';

  nativeBuildInputs = [
    nodejs
    pnpm
    pnpmConfigHook
    makeWrapper
    jq
    moreutils
  ]
  ++ lib.optionals stdenv.hostPlatform.isLinux [ autoPatchelfHook ];

  buildInputs = [
    llvmPackages.libcxx
    llvmPackages.libunwind
  ]
  ++ lib.optionals stdenv.hostPlatform.isLinux [ musl ];

  env.NODE_OPTIONS = "--max-old-space-size=4096";

  preBuild = lib.optionalString stdenv.hostPlatform.isLinux ''
    autoPatchelf node_modules
  '';

  buildPhase = ''
    runHook preBuild

    # The release already contains generated API commands; regeneration needs network access.
    NODE_ENV=production pnpm --filter cf exec node node_modules/vite-plus/bin/vp pack

    runHook postBuild
  '';

  doCheck = true;
  __darwinAllowLocalNetworking = true;

  # Native fs.watch can exhaust file descriptors in the Darwin sandbox.
  preCheck = lib.optionalString stdenv.hostPlatform.isDarwin ''
    export CHOKIDAR_USEPOLLING=true
  '';

  checkPhase = ''
    runHook preCheck

    substituteInPlace \
      packages/cli/src/__tests__/helpers/executable.ts \
      packages/cli/src/__tests__/commands/dev/spawn.test.ts \
      packages/cli/src/__tests__/commands/dev/discover.test.ts \
      --replace-fail '#!/usr/bin/env node' '#!${lib.getExe nodejs}'
    # Inline @cloudflare/deploy-helpers so its FormData uses the undici mock's globalThis.FormData.
    substituteInPlace packages/cli/vite.config.ts \
      --replace-fail \
        'inline: ["@cloudflare/workers-utils", "@cloudflare/workers-auth"]' \
        'inline: ["@cloudflare/workers-utils", "@cloudflare/workers-auth", "@cloudflare/deploy-helpers"]'
    export SSL_CERT_FILE=${cacert}/etc/ssl/certs/ca-bundle.crt
    # These integration tests need the separately installed Wrangler fixture workspace.
    pnpm --filter cf exec node node_modules/vite-plus/bin/vp test run \
      --testNamePattern='^(?!.*(?:builds and profiles a Worker from cloudflare\.config\.ts|builds a working Worker route and binding after explicit migration))'

    runHook postCheck
  '';

  installPhase = ''
    runHook preInstall

    pnpm config set --location=project injectWorkspacePackages true
    pnpm --filter cf deploy --prod --offline --ignore-scripts "$out/lib/cf"
    mkdir -p "$out/bin"
    makeWrapper ${lib.getExe nodejs} "$out/bin/cf" \
      --add-flags "$out/lib/cf/bin/cf" \
      --set-default SSL_CERT_FILE "${cacert}/etc/ssl/certs/ca-bundle.crt"
    ln -s cf "$out/bin/cloudflare"

    runHook postInstall
  '';

  doInstallCheck = true;
  nativeInstallCheckInputs = [
    versionCheckHook
    writableTmpDirAsHomeHook
  ];
  versionCheckKeepEnvironment = [ "HOME" ];

  passthru.updateScript = nix-update-script {
    extraArgs = [
      "--version=unstable"
      "--version-regex=^cf@(.*)$"
      "--use-github-releases"
    ];
  };

  meta = {
    description = "Agentic CLI for the entire Cloudflare API";
    homepage = "https://developers.cloudflare.com/cf/";
    changelog = "https://github.com/cloudflare/cf/releases/tag/${finalAttrs.src.tag}";
    license = with lib.licenses; [
      mit
      asl20
    ];
    maintainers = [ lib.maintainers._9bingyin ];
    mainProgram = "cf";
    platforms = lib.intersectLists (lib.platforms.linux ++ lib.platforms.darwin) (
      lib.platforms.x86_64 ++ lib.platforms.aarch64
    );
  };
})
