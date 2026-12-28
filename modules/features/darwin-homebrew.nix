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

    programs.mas = {
      enable = true;
      # Install missing apps only, matching the old homebrew.masApps behavior.
      update = false;
      packages = {
        "1Password for Safari" = 1569813296;
        Xcode = 497799835;
      };
    };
  };
}
