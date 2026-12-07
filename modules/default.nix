{
  nixosModules = {
    sonora = ./nixos/sonora.nix;
    usque = ./nixos/usque.nix;
    uuplugin = ./nixos/uuplugin.nix;
    vocat = ./nixos/vocat.nix;
  };
  homeModules = {
    helium = ./hm/helium.nix;
    sonora = ./hm/sonora.nix;
  };
  darwinModules = {
    sparkle = ./darwin/sparkle.nix;
    synthesizer-v-studio-2-pro = ./darwin/synthesizer-v-studio-2-pro.nix;
    uuremote = ./darwin/uuremote.nix;
  };
}
