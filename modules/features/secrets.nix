{ den, inputs, ... }:

{
  den.aspects.secrets = {
    homeManager =
      { config, lib, ... }:
      {
        imports = [ inputs.opnix.homeManagerModules.default ];

        # Home Manager's reloadSystemd starts newly-added user units, so
        # rendered secrets must exist before that step runs (for example
        # Rex's LoadCredential reads the Tailscale auth key on first start).
        # The DAG entry is a no-op bridge because activation entries own their
        # command strings, while dependency lists can only come from the same
        # entry definition.
        home.activation.opnixSecretsBeforeReloadSystemd =
          lib.hm.dag.entryBetween [ "reloadSystemd" ] [ "retrieveOpnixSecrets" ]
            "";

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
