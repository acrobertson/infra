{ den, ... }:

{
  den.hosts.aarch64-darwin.pequod = { };

  den.aspects.pequod = {
    includes = [
      den.aspects.platform-defaults
      den.aspects.networking
      den.aspects.darwin-home
      den.aspects.darwin-homebrew
      # Dual-purpose aspects: their darwin settings apply on this host, while
      # the user aspect supplies the homeManager half.
      den.aspects.shell
      den.aspects.terminal
      den.aspects.desktop
      den.aspects.authentication
    ];

    darwin = {
      system = {
        # Used for backwards compatibility, please read the changelog before changing.
        stateVersion = 5;

        defaults = {
          # Mouse tracking speed: Fast
          ".GlobalPreferences"."com.apple.mouse.scaling" = 3.0;
          # Trackpad tracking speed: Fast
          NSGlobalDomain."com.apple.trackpad.scaling" = 3.0;
          # Delay until key repeat: Short
          NSGlobalDomain.InitialKeyRepeat = 15;
          # Key repeat rate: Fast
          NSGlobalDomain.KeyRepeat = 2;
          # Automatically hide and show the dock
          dock.autohide = true;
        };

        primaryUser = "alecrobertson";
      };

      users.users.alecrobertson = {
        name = "alecrobertson";
        home = "/Users/alecrobertson";
      };
    };
  };

  # Host-scoped Home Manager user config, activated with the host.
  den.aspects.alecrobertson.provides.pequod.homeManager =
    { ... }:
    {
      programs.home-manager.enable = true;

      # https://nixos.wiki/wiki/FAQ/When_do_I_update_stateVersion
      home.stateVersion = "23.11";
    };
}
