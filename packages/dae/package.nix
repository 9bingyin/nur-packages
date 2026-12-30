{
  lib,
  buildGoModule,
  clang,
  fetchFromGitHub,
  versionCheckHook,
  nix-update-script,
}:
buildGoModule (finalAttrs: {
  pname = "dae";
  version = "1.1.0-unstable-2026-12-30";

  src = fetchFromGitHub {
    owner = "9bingyin";
    repo = "dae";
    rev = "9ba4285a70d587c55841e7b9f9f66158e0a0debc";
    hash = "sha256-rBhX2eikHz+IBNOBYW7CpJALOsxgQrN3NVeJY73S1p0=";
    fetchSubmodules = true;
  };

  vendorHash = "sha256-2DTEYgZl260f0KZo6/cKdP0HBpzvH0gjX74pCOcGXE4=";
  proxyVendor = true;

  nativeBuildInputs = [ clang ];

  hardeningDisable = [ "zerocallusedregs" ];

  buildPhase = ''
    runHook preBuild

    make CFLAGS="-D__REMOVE_BPF_PRINTK -fno-stack-protector -Wno-unused-command-line-argument" \
      NOSTRIP=y \
      VERSION=${finalAttrs.version} \
      OUTPUT=$out/bin/dae

    runHook postBuild
  '';

  # Tests require network access.
  doCheck = false;

  postInstall = ''
    install -Dm444 install/dae.service $out/lib/systemd/system/dae.service
    substituteInPlace $out/lib/systemd/system/dae.service \
      --replace-fail "/usr/bin/dae" "$out/bin/dae"
  '';

  nativeInstallCheckInputs = [ versionCheckHook ];
  doInstallCheck = true;

  passthru.updateScript = nix-update-script {
    # 只使用稳定标签作为快照版本基数，并去掉标签的 v 前缀。
    extraArgs = [
      "--version=branch=legacy"
      ''--version-regex=^v([0-9]+(?:\.[0-9]+)+-unstable-[0-9]{4}-[0-9]{2}-[0-9]{2})$''
    ];
  };

  meta = {
    description = "Linux high-performance transparent proxy solution based on eBPF";
    homepage = "https://github.com/9bingyin/dae";
    license = lib.licenses.agpl3Only;
    maintainers = [ lib.maintainers._9bingyin ];
    mainProgram = "dae";
    platforms = lib.intersectLists lib.platforms.linux (lib.platforms.x86_64 ++ lib.platforms.aarch64);
  };
})
