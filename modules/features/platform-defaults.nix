{ ... }:

let
  nixSettings = {
    optimise.automatic = true;
    settings = {
      builders-use-substitutes = true;
      experimental-features = [
        "flakes"
        "nix-command"
      ];
      extra-substituters = [
        "https://nix-community.cachix.org"
        "https://yazi.cachix.org"
        "https://cache.numtide.com"
      ];
      extra-trusted-public-keys = [
        "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs="
        "yazi.cachix.org-1:Dcdz63NZKfvUCbDGngQDAZq6kOroIrFoyO064uvLh8k="
        "niks3.numtide.com-1:DTx8wZduET09hRmMtKdQDxNNthLQETkc/yaX7M4qK0g="
      ];
      trusted-users = [ "@wheel" ];
      warn-dirty = false;
    };
  };
in
{
  den.aspects.platform-defaults = {
    darwin =
      { pkgs, ... }:
      {
        # Durable local builder for aarch64-linux and Rosetta-translated
        # x86_64-linux builds, running the guest on Apple's
        # Virtualization.framework.
        nix = nixSettings // {
          linux-builder = {
            enable = true;
            systems = [
              "aarch64-linux"
              "x86_64-linux"
            ];
            package = pkgs.darwin.linux-builder-vz;
            supportedFeatures = [
              "kvm"
              "benchmark"
              "big-parallel"
              "uid-range"
              "devnet"
            ];
          };
        };
      };

    nixos.nix = nixSettings // {
      buildLogRetention = "30d";
    };
  };
}
