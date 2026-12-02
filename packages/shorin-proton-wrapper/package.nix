{
  lib,
  stdenvNoCC,
  callPackage,
  fetchFromGitHub,
  makeWrapper,
  bash,
  coreutils,
  curl,
  file,
  findutils,
  gawk,
  gnugrep,
  gnused,
  gnutar,
  gzip,
  iproute2,
  procps,
  python3,
  util-linux,
  xz,
  writableTmpDirAsHomeHook,
  nix-update-script,
}:
let
  runtimePath = lib.makeBinPath [
    bash
    coreutils
    curl
    file
    findutils
    gawk
    gnugrep
    gnused
    gnutar
    gzip
    iproute2
    # Temporary override for --no-pidns; see ./passt.nix.
    (callPackage ./passt.nix { })
    procps
    python3
    util-linux
    xz
  ];
in
stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "shorin-proton-wrapper";
  version = "1.2.1";

  src = fetchFromGitHub {
    owner = "SHORiN-KiWATA";
    repo = "proton-wrapper";
    tag = "v${finalAttrs.version}";
    hash = "sha256-ENk5kxILsICdZT7YaDJdi0kv9R2t+9DBhkVje6SIVIo=";
  };

  strictDeps = true;
  dontConfigure = true;
  dontBuild = true;

  nativeBuildInputs = [ makeWrapper ];
  buildInputs = [ bash ];

  postPatch = ''
    # Keep packaged runtime tools on PATH after Steam %command% resets PATH to SYSTEM_PATH.
    substituteInPlace shorin-proton-wrapper \
      --replace-fail \
        '[[ -v SYSTEM_PATH ]] && export PATH="$SYSTEM_PATH"' \
        '[[ -v SYSTEM_PATH ]] && export PATH="${runtimePath}''${SYSTEM_PATH:+:$SYSTEM_PATH}"'
  '';

  installPhase = ''
    runHook preInstall

    install -Dm755 shorin-proton-wrapper "$out/bin/shorin-proton-wrapper"
    wrapProgram "$out/bin/shorin-proton-wrapper" \
      --prefix PATH : "${runtimePath}"

    runHook postInstall
  '';

  doInstallCheck = true;
  nativeInstallCheckInputs = [ writableTmpDirAsHomeHook ];

  installCheckPhase = ''
    runHook preInstallCheck

    env -i HOME="$HOME" LANG=C.UTF-8 "$out/bin/shorin-proton-wrapper" --help > /dev/null
    doctor_output="$(env -i HOME="$HOME" LANG=C.UTF-8 "$out/bin/shorin-proton-wrapper" --doctor)"
    grep -Fq 'pasta (netns)            ok' <<< "$doctor_output"
    grep -Fq 'nsenter (netns)          ok' <<< "$doctor_output"

    runHook postInstallCheck
  '';

  passthru.updateScript = nix-update-script { };

  meta = {
    description = "Simple Proton wrapper for running Windows executables";
    homepage = "https://github.com/SHORiN-KiWATA/proton-wrapper";
    changelog = "https://github.com/SHORiN-KiWATA/proton-wrapper/releases/tag/${finalAttrs.src.tag}";
    license = lib.licenses.mit;
    maintainers = [ lib.maintainers._9bingyin ];
    mainProgram = "shorin-proton-wrapper";
    platforms = lib.intersectLists lib.platforms.linux (lib.platforms.x86_64 ++ lib.platforms.aarch64);
  };
})
