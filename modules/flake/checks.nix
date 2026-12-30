{
  config,
  lib,
  ...
}:
let
  hodor = config.flake.nixosConfigurations.hodor.config;
  hodorHm = (hodor.home-manager.users or { }).alecrobertson or null;

  wslSigner = "/mnt/c/Users/superbluesbros/AppData/Local/Microsoft/WindowsApps/op-ssh-sign-wsl.exe";
  macSigner = "/Applications/1Password.app/Contents/MacOS/op-ssh-sign";

  pequodHost = config.flake.darwinConfigurations.pequod.config;
  pequodHome = pequodHost.home-manager.users.alecrobertson;

  dragulaHost = config.flake.darwinConfigurations.dragula.config;
  dragulaHome = dragulaHost.home-manager.users.alecrobertson;

  packageNames = map (p: p.pname or p.name or "");

  nonoProfileFor =
    home:
    if home == null then
      null
    else
      let
        text = lib.attrByPath [ "xdg" "configFile" "nono/profiles/pi.jsonc" "text" ] null home;
      in
      if text == null then null else builtins.fromJSON (builtins.unsafeDiscardStringContext text);

  dragulaNonoProfile = nonoProfileFor dragulaHome;
  hodorNonoProfile = nonoProfileFor hodorHm;

  packageVersion =
    home: name:
    let
      matches = builtins.filter (p: (p.pname or p.name or "") == name) (home.home.packages or [ ]);
    in
    if matches == [ ] then "" else (builtins.head matches).version or "";

  profileHasGroup =
    profile: name:
    builtins.any (g: (if builtins.isAttrs g then g.name or "" else g) == name) (
      profile.groups.include or [ ]
    );

  profileHasFullDomain =
    profile: domain:
    builtins.any (entry: builtins.isAttrs entry && (entry.domain or "") == domain) (
      profile.network.allow_domain or [ ]
    );

  allHomes = [
    pequodHome
    dragulaHome
    hodorHm
  ];

  allHomesSatisfy = predicate: builtins.all (home: home != null && predicate home) allHomes;

  assertionsByName = {
    hodor-host-integrated-home = {
      assertion =
        hodorHm != null
        && hodorHm.home.username or "" == "alecrobertson"
        && hodorHm.home.homeDirectory or "" == "/home/alecrobertson";
      message = "hodor must activate an integrated Home Manager home for alecrobertson at /home/alecrobertson";
    };
    hodor-wsl-platform = {
      assertion =
        (hodor.wsl.enable or false)
        && hodor.wsl.defaultUser or "" == "alecrobertson"
        && (hodor.wsl.ssh-agent.enable or false)
        && !(hodor.wsl.startMenuLaunchers or false);
      message = "hodor must enable WSL with defaultUser alecrobertson and the ssh-agent bridge, without Start Menu launchers";
    };
    hodor-no-darwin-leaks = {
      assertion =
        hodorHm != null
        && !(hodorHm.xdg.configFile or { } ? "karabiner.edn")
        && !(hodorHm.programs.ghostty.enable or false)
        && !(hodorHm.programs._1password-shell-plugins.enable or false)
        && hodorHm.programs.git.signing.signer or "" == wslSigner
        && !(hodorHm.services.colima.enable or false);
      message = "hodor's integrated home must be free of darwin-only configuration (karabiner, ghostty, 1Password plugins, macOS signer)";
    };
    pequod-host-integrated-home = {
      assertion =
        pequodHome.home.username or "" == "alecrobertson"
        && pequodHome.home.homeDirectory or "" == "/Users/alecrobertson";
      message = "pequod must activate an integrated Home Manager home for alecrobertson at /Users/alecrobertson";
    };
    no-standalone-homes = {
      assertion = (config.flake.homeConfigurations or { }) == { };
      message = "the flake must publish no standalone homeConfigurations after the host-integrated migration";
    };
    pequod-linux-builder = {
      assertion =
        (pequodHost.nix.linux-builder.enable or false)
        && builtins.elem "x86_64-linux" (pequodHost.nix.linux-builder.systems or [ ])
        && (pequodHost.nix.linux-builder.package.name or "") == "create-builder";
      message = "pequod must enable the linux builder for x86_64-linux builds";
    };
    pequod-user-environment = {
      assertion =
        (pequodHome.xdg.configFile or { } ? "karabiner.edn")
        && (pequodHome.programs.ghostty.enable or false)
        && (pequodHome.programs._1password-shell-plugins.enable or false)
        && pequodHome.programs.git.signing.signer or "" == macSigner
        && (pequodHome.services.colima.enable or false);
      message = "pequod's integrated home must keep its darwin user environment";
    };
    dragula-host-integrated-home = {
      assertion =
        dragulaHome.home.username or "" == "alecrobertson"
        && dragulaHome.home.homeDirectory or "" == "/Users/alecrobertson";
      message = "dragula must activate an integrated Home Manager home for alecrobertson at /Users/alecrobertson";
    };
    claude-code-and-ccusage-are-pequod-only = {
      assertion =
        (pequodHome.programs.claude-code.enable or false)
        && builtins.elem "ccusage" (packageNames (pequodHome.home.packages or [ ]))
        && !(dragulaHome.programs.claude-code.enable or false)
        && !builtins.elem "ccusage" (packageNames (dragulaHome.home.packages or [ ]))
        && !(hodorHm.programs.claude-code.enable or false)
        && !builtins.elem "ccusage" (packageNames (hodorHm.home.packages or [ ]));
      message = "claude-code and ccusage must be enabled and installed on pequod only";
    };
    pi-runtime-scoped-to-hodor-and-dragula = {
      assertion =
        builtins.elem "pi-sandboxed" (packageNames (dragulaHome.home.packages or [ ]))
        && builtins.elem "pi-sandboxed-research" (packageNames (dragulaHome.home.packages or [ ]))
        && builtins.elem "pi-sandboxed" (packageNames (hodorHm.home.packages or [ ]))
        && builtins.elem "pi-sandboxed-research" (packageNames (hodorHm.home.packages or [ ]))
        && !(builtins.elem "pi-sandboxed" (packageNames (pequodHome.home.packages or [ ])));
      message = "pi-sandboxed and pi-sandboxed-research must be installed on hodor and dragula only";
    };
    nono-runtime-installed-on-agent-hosts = {
      assertion =
        packageVersion dragulaHome "nono" == "0.84.0"
        && packageVersion hodorHm "nono" == "0.84.0"
        && packageVersion pequodHome "nono" == ""
        && (dragulaHome.programs.fish.functions ? nono)
        && (hodorHm.programs.fish.functions ? nono)
        && !(pequodHome.programs.fish.functions ? nono)
        && (dragulaHome.programs.pi-coding-agent.package.version or "0") == "1.11.0"
        && (hodorHm.programs.pi-coding-agent.package.version or "0") == "1.11.0";
      message = "pinned nono 0.84.0, pi 1.11.0, and the fish bootstrap function must be installed on hodor and dragula only";
    };
    nono-agent-token-rendered-by-opnix = {
      assertion =
        let
          dragulaSecrets = dragulaHome.programs.onepassword-secrets.secrets;
          hodorSecrets = hodorHm.programs.onepassword-secrets.secrets;
        in
        (dragulaSecrets ? agentOpToken)
        && dragulaSecrets.agentOpToken.reference == "op://Infra/agent-dragula-token/token"
        && dragulaSecrets.agentOpToken.path == ".config/pi-agent/op-token"
        && dragulaSecrets.agentOpToken.mode == "0600"
        && (hodorSecrets ? agentOpToken)
        && hodorSecrets.agentOpToken.reference == "op://Infra/agent-hodor-token/token"
        && hodorSecrets.agentOpToken.path == ".config/pi-agent/op-token"
        && hodorSecrets.agentOpToken.mode == "0600"
        && !(pequodHome.programs.onepassword-secrets.secrets ? agentOpToken);
      message = "opnix must render each agent host's 1Password service-account token to ~/.config/pi-agent/op-token (0600) on hodor and dragula only";
    };
    nono-pi-profile-installed-on-agent-hosts = {
      assertion =
        dragulaNonoProfile != null
        && hodorNonoProfile != null
        && !((pequodHome.xdg.configFile or { }) ? "nono/profiles/pi.jsonc")
        &&
          builtins.all
            (
              profile:
              profile.extends == "default"
              && profile.meta.name == "pi"
              && builtins.elem "$HOME/.pi" profile.filesystem.allow
              && builtins.elem "$HOME/.config/git/config.local" profile.filesystem.read_file
              && builtins.all (path: builtins.elem path profile.filesystem.deny) [
                "$HOME/.config/pi-agent"
                "$WORKDIR/.env"
                "$WORKDIR/.env.*"
                "$WORKDIR/**/.env"
                "$WORKDIR/**/.env.*"
                "$WORKDIR/secrets"
              ]
              && profileHasGroup profile "unlink_protection"
              && builtins.any (
                entry:
                builtins.isAttrs entry
                && (entry.domain or "") == "*"
                && builtins.any (rule: (rule.method or "") == "GET" && (rule.path or "") == "/**") (
                  entry.endpoints or [ ]
                )
              ) profile.network.allow_domain
              && builtins.all (profileHasFullDomain profile) [
                "opencode.ai"
                "auth.openai.com"
                "api.openai.com"
                "github.com"
                "api.github.com"
                "raw.githubusercontent.com"
                "codeload.github.com"
                "registry.npmjs.org"
              ]
              && builtins.all (name: builtins.elem name profile.network.credentials) [
                "opencode_anthropic"
                "opencode_google"
                "opencode_openai"
                "github_api"
                "github_git"
              ]
              && profile.network.custom_credentials.github_api.phantom_format == "ghp_{}"
              && profile.network.custom_credentials.github_git.phantom_format == "ghp_{}"
              && (profile.credential_capture ? github_git)
              && (profile.credential_providers ? openai_chatgpt)
              && profile.credential_providers.openai_chatgpt.type == "oauth_capture"
              && profile.credential_providers.openai_chatgpt.credential_store.path == "$HOME/.pi/agent/auth.json"
              && (builtins.elem 1455 profile.network.open_port)
            )
            [
              dragulaNonoProfile
              hodorNonoProfile
            ]
        && dragulaNonoProfile.security.capability_elevation == false
        && hodorNonoProfile.security.capability_elevation == true;
      message = "the consolidated nono pi profile must be installed on hodor and dragula with the agreed network/credential policy and WSL capability elevation";
    };
    nono-trial-patch-applied-on-agent-hosts = {
      assertion =
        let
          patched =
            home:
            builtins.any (
              p:
              (p.pname or p.name or "") == "nono"
              && builtins.any (patch: lib.hasSuffix "nono-trial.patch" (toString patch)) (p.patches or [ ])
            ) (home.home.packages or [ ]);
        in
        patched dragulaHome && patched hodorHm;
      message = "nono on dragula and hodor must carry modules/features/nono-trial.patch";
    };
    rex-server-tailscale-on-hodor = {
      assertion =
        (hodorHm.services.rex.enable or false)
        && (hodorHm.services.rex.tailscale.enable or false)
        && (hodorHm.services.rex.tailscale.hostname or "") == "rex-hodor"
        && !(dragulaHome.services.rex.enable or false);
      message = "Rex personal server with built-in Tailscale must be enabled on hodor only";
    };
    rex-tailscale-auth-key-from-opnix = {
      assertion =
        let
          secrets = hodorHm.programs.onepassword-secrets;
          rex = hodorHm.services.rex.tailscale;
        in
        (secrets.secrets ? rexTailscaleAuthKey)
        && secrets.secrets.rexTailscaleAuthKey.reference == "op://Infra/tailscale-rex-key/credential"
        && secrets.secrets.rexTailscaleAuthKey.path == ".config/opnix/secrets/rex-tailscale-auth-key"
        && secrets.secrets.rexTailscaleAuthKey.mode == "0600"
        && rex.authKeyFile == secrets.secretPaths.rexTailscaleAuthKey
        && !(dragulaHome.programs.onepassword-secrets.secrets ? rexTailscaleAuthKey)
        && !(pequodHome.programs.onepassword-secrets.secrets ? rexTailscaleAuthKey);
      message = "hodor's Rex Tailscale auth key must be rendered by opnix from op://Infra/tailscale-rex-key/credential with mode 0600";
    };
    opnix-secrets-before-systemd-reload = {
      assertion = allHomesSatisfy (
        home:
        let
          bridge = home.home.activation.opnixSecretsBeforeReloadSystemd;
        in
        builtins.elem "retrieveOpnixSecrets" bridge.after && builtins.elem "reloadSystemd" bridge.before
      );
      message = "opnix secrets must be retrieved before reloadSystemd starts new user units";
    };
    hodor-linger-marker = {
      assertion = builtins.elem "f /var/lib/systemd/linger/alecrobertson 0644 root root -" (
        hodor.systemd.tmpfiles.rules or [ ]
      );
      message = "hodor must render the systemd linger marker for alecrobertson so Rex survives logout";
    };
    hodor-wsl-tarball-output = {
      assertion =
        ((config.flake.packages.x86_64-linux or { }).hodor-wsl-tarball or null) != null
        &&
          (config.flake.packages.x86_64-linux.hodor-wsl-tarball.meta.mainProgram or "")
          == "nixos-wsl-tarball-builder"
        && !(config.flake.packages.aarch64-darwin or { } ? hodor-wsl-tarball);
      message = "the hodor WSL tarball must be published as packages.x86_64-linux.hodor-wsl-tarball with mainProgram nixos-wsl-tarball-builder";
    };
    hodor-unfree-allowlist = {
      assertion = builtins.elem "1password-cli" (hodorHm.unfree.packages or [ ]);
      message = "hodor's integrated home must inherit the host's unfree allowlist (the unfree battery only emits to the OS class in host-user contexts)";
    };
    secrets-opnix-enabled = {
      assertion = allHomesSatisfy (
        home: (home.programs ? onepassword-secrets) && (home.programs.onepassword-secrets.enable or false)
      );
      message = "every home must enable opnix for config secrets";
    };
    git-email-included-from-local-file = {
      assertion = allHomesSatisfy (
        home:
        builtins.any (include: (include.path or "") == "~/.config/git/config.local") (
          home.programs.git.includes or [ ]
        )
      );
      message = "Git must include ~/.config/git/config.local so user.email is rendered outside the Nix store";
    };
    git-email-not-in-nix-config = {
      assertion = allHomesSatisfy (
        home:
        !((home.programs.git.settings.user or { }) ? email)
        && (home.programs.git.settings.user.useConfigOnly or false)
      );
      message = "Git user.email must not be set from Nix and user.useConfigOnly must guard a missing local config";
    };
    git-allowed-signers-wildcard = {
      assertion = allHomesSatisfy (
        home:
        let
          allowedSigners = home.programs.git.signing.allowedSigners or "";
        in
        lib.hasPrefix "* " allowedSigners && !(lib.hasInfix "@" allowedSigners)
      );
      message = "Git allowed signers must use a wildcard principal so the email is not embedded in the Nix store";
    };
    git-rendered-config-has-no-email = {
      assertion = allHomesSatisfy (
        home:
        !(lib.hasInfix "email = " (home.xdg.configFile."git/config".text or ""))
        && !(lib.hasInfix "@" (home.xdg.configFile."git/allowed_signers".text or ""))
      );
      message = "rendered Git config and allowed_signers must not contain an email address";
    };
    secrets-git-email-config = {
      assertion = allHomesSatisfy (
        home:
        let
          secrets = home.programs.onepassword-secrets;
          template = secrets.templates.gitConfigLocal;
        in
        toString secrets.tokenFile == "${home.home.homeDirectory}/.config/opnix/token"
        && secrets.secrets.gitEmail.reference == "op://Infra/Git/email"
        && secrets.secrets.gitEmail.path == ".config/opnix/secrets/git-email"
        && secrets.secrets.gitEmail.mode == "0600"
        && template.path == ".config/git/config.local"
        && template.mode == "0600"
        && lib.hasInfix "[user]" template.content
        && lib.hasInfix secrets.placeholder.gitEmail template.content
        && !(lib.hasInfix "@" template.content)
      );
      message = "opnix must render ~/.config/git/config.local from op://Infra/Git/email with mode 0600 and no literal email";
    };
  };
in
{
  perSystem =
    { pkgs, ... }:
    {
      checks = builtins.mapAttrs (
        name:
        { assertion, message }:
        assert lib.assertMsg assertion "check ${name}: ${message}";
        pkgs.runCommand name { } "touch $out"
      ) assertionsByName;
    };
}
