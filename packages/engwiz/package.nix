{
  lib,
  stdenv,
  fetchFromGitHub,
  zig,
  pkg-config,
  makeBinaryWrapper,
  libbpf,
  pcre2,
  iproute2,
  nix-update-script,
}:
stdenv.mkDerivation (finalAttrs: {
  pname = "engwiz";
  version = "0-unstable-2027-01-02";

  src = fetchFromGitHub {
    owner = "9bingyin";
    repo = "engwiz";
    rev = "3378886149eb363dd19dc743f8967c8dfff50766";
    hash = "sha256-YrSpbGqOs2P8KDE2jFcjS3qIYNRLw/AAsbWB/mIQVCM=";
  };

  nativeBuildInputs = [
    zig.hook
    pkg-config
    makeBinaryWrapper
  ];

  buildInputs = [
    libbpf
    pcre2
  ];

  zigBuildFlags = [
    "--system"
    "."
  ];

  doCheck = true;
  zigCheckFlags = finalAttrs.zigBuildFlags ++ [
    "--summary"
    "all"
  ];

  postInstall = ''
    wrapProgram "$out/bin/engwiz" --prefix PATH : ${lib.makeBinPath [ iproute2 ]}
  '';

  passthru.updateScript = nix-update-script {
    extraArgs = [
      "--version=branch"
      "--version-regex=^(0-unstable-[0-9]{4}-[0-9]{2}-[0-9]{2})$"
    ];
  };

  meta = {
    description = "eBPF proxy gateway written in Zig";
    homepage = "https://github.com/9bingyin/engwiz";
    license = lib.licenses.gpl3Only;
    maintainers = [ lib.maintainers._9bingyin ];
    mainProgram = "engwiz";
    platforms = lib.intersectLists lib.platforms.linux (lib.platforms.x86_64 ++ lib.platforms.aarch64);
  };
})
