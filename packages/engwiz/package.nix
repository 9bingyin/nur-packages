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
stdenv.mkDerivation {
  pname = "engwiz";
  version = "0-unstable-2027-01-01";

  src = fetchFromGitHub {
    owner = "9bingyin";
    repo = "engwiz";
    rev = "c246b6122451c31561f21c5e9f96f28483b6d9a6";
    hash = "sha256-OAwZV7RMG9D59r9ugmaRbWFl3jp8t+ZmqkBS/XjI+cM=";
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

  doCheck = true;
  zigCheckFlags = [
    "--summary"
    "all"
  ];

  postInstall = ''
    # The controller embeds the BPF object in the executable.
    rm "$out/lib/engwiz.bpf.o"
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
}
