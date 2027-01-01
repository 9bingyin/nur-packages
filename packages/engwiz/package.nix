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
  version = "0-unstable-2027-01-01";

  src = fetchFromGitHub {
    owner = "9bingyin";
    repo = "engwiz";
    rev = "a65782eb4e1abb5540def7a48086907b438075bc";
    hash = "sha256-nVsCU+YDPFonldQizijJg/ljFFPV1TTVntAHSlSZ6jw=";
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
