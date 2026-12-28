{ den, inputs, ... }:

{
  den.aspects.desktop = {
    includes = [
      (den.batteries.unfree [
        "keymapp"
        "obsidian"
        "raycast"
        "shortcat"
      ])
    ];

    darwin.homebrew = {
      brews = [ "displayplacer" ];
      casks = [
        "mikker/tap/dinky"
        "figma"
        "handy"
        "karabiner-elements"
        "polypane"
        "slack"
      ];
    };

    darwin.programs.mas = {
      enable = true;
      # Install missing apps only, matching the old homebrew.masApps behavior.
      update = false;
      packages = {
        "1Password for Safari" = 1569813296;
        Xcode = 497799835;
      };
    };

    homeManager =
      {
        lib,
        osConfig,
        pkgs,
        ...
      }:
      let
        # hodor (NixOS-WSL) has no GUI session; skip browsers there.
        isWsl = (osConfig.wsl or { }).enable or false;
      in
      {
        home.packages =
          lib.optionals pkgs.stdenv.hostPlatform.isDarwin (
            with pkgs;
            [
              keymapp
              raycast
              # dontStrip: shortcat uses plain stdenv, so fixup strips the app
              # binary and Nix re-signs it ad-hoc, breaking the upstream
              # Developer ID signature (re-prompts TCC permissions on every
              # rebuild). keymapp/raycast are already guarded (stdenvNoCC /
              # dontFixup in nixpkgs).
              (shortcat.overrideAttrs (_: {
                dontStrip = true;
              }))
            ]
          )
          ++ lib.optionals (!isWsl) [
            # dontFixup: Nix's fixup phase strips Mach-O binaries and patches
            # shebangs (e.g. the framework's Resources/install.sh); both break
            # the upstream Developer ID signature's sealed resources, and
            # Gatekeeper then reports the app as "damaged". Skipping fixup
            # keeps the imput LLC signature + notarization intact, which
            # 1Password also requires for its browser integration.
            (inputs.helium.packages.${pkgs.stdenv.hostPlatform.system}.default.overrideAttrs (_: {
              dontFixup = true;
            }))
          ];

        # Only the app, CLI, and vault list are managed here. Per-vault settings
        # (theme, plugins, hotkeys) are left unset on purpose: the module would
        # write read-only /nix/store symlinks into the iCloud vaults, which
        # breaks sync to iOS and stops Obsidian saving settings. iCloud already
        # carries .obsidian/ to every machine.
        programs.obsidian = lib.mkIf pkgs.stdenv.hostPlatform.isDarwin {
          enable = true;
          package = pkgs.obsidian;
          cli.enable = true;
          vaults.Personal.target = "Library/Mobile Documents/iCloud~md~obsidian/Documents/Personal";
        };

        xdg.configFile."dinky/dinky.toml" = lib.mkIf pkgs.stdenv.hostPlatform.isDarwin {
          source = ./dinky.toml;
        };

        xdg.configFile."karabiner.edn" = lib.mkIf pkgs.stdenv.hostPlatform.isDarwin {
          source = ./karabiner.edn;
          onChange = "${pkgs.goku}/bin/goku";
        };
      };
  };
}
