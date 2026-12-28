{ den, inputs, ... }:

{
  den.aspects.authentication = {
    includes = [
      (den.batteries.unfree [
        "1password"
        "1password-cli"
      ])
    ];

    darwin = {
      programs._1password-gui.enable = true;

      security.pam.services.sudo_local = {
        reattach = true;
        touchIdAuth = true;
      };
    };

    homeManager =
      {
        config,
        lib,
        pkgs,
        ...
      }:
      {
        imports = [ inputs._1password-shell-plugins.hmModules.default ];

        # hodor uses Windows' ssh.exe via WSL, so only darwin gets a managed config.
        programs.ssh = {
          enable = pkgs.stdenv.hostPlatform.isDarwin;
          enableDefaultConfig = false;
          includes =
            lib.optional config.services.colima.enable "${config.home.homeDirectory}/${config.services.colima.colimaHomeDir}/ssh_config"
            ++ [
              "~/.ssh/1Password/config"
              # Client hosts; untracked, hand-managed. Ignored if missing.
              "~/.ssh/config.local"
            ];
          # Use 1Password's documented native agent socket per platform
          # rather than a hand-created symlink. On macOS this is 1Password's
          # fixed app-group container (2BUA8C4S2C is its Apple team ID).
          settings."*".IdentityAgent =
            if pkgs.stdenv.hostPlatform.isDarwin then
              ''"~/Library/Group Containers/2BUA8C4S2C.com.1password/t/agent.sock"''
            else
              ''"~/.1password/agent.sock"'';
        };

        # Shell plugins drive the 1Password GUI/CLI app integration, which
        # does not exist headless on Linux/WSL.
        programs._1password-shell-plugins = {
          enable = pkgs.stdenv.hostPlatform.isDarwin;
          plugins = with pkgs; [ gh ];
        };
      };
  };
}
