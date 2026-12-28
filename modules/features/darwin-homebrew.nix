{ inputs, ... }:

{
  # Shared Homebrew policy for darwin hosts.
  den.aspects.darwin-homebrew.darwin = {
    imports = [
      inputs.nix-homebrew.darwinModules.nix-homebrew
      {
        nix-homebrew = {
          enable = true;
          enableRosetta = true;
          user = "alecrobertson";
          autoMigrate = true;
        };
      }
    ];

    homebrew.enable = true;
  };
}
