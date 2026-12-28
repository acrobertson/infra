{ den, inputs, ... }:

{
  den.aspects.secrets = {
    homeManager =
      { config, ... }:
      {
        imports = [ inputs.opnix.homeManagerModules.default ];

        # Render the Git email outside the Nix store. The service-account token
        # is provisioned out of band at ~/.config/opnix/token (see README).
        programs.onepassword-secrets = {
          enable = true;
          tokenFile = "${config.home.homeDirectory}/.config/opnix/token";

          secrets.gitEmail = {
            reference = "op://Infra/Git/email";
            path = ".config/opnix/secrets/git-email";
            mode = "0600";
          };

          templates.gitConfigLocal = {
            path = ".config/git/config.local";
            mode = "0600";
            content = ''
              [user]
              	email = ${config.programs.onepassword-secrets.placeholder.gitEmail}
            '';
          };
        };
      };
  };
}
