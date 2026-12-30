{ den, inputs, ... }:

let
  # Sandboxed pi runtime. The sandbox policy lives in the
  # Nix store so a mutable pi config cannot widen its own confinement.
  mkRuntime =
    hostName:
    {
      config,
      lib,
      pkgs,
      userConfig,
      ...
    }:
    let
      system = pkgs.stdenv.hostPlatform.system;
      inherit (inputs.agent-sandbox.lib.${system}) commonTools mkSandbox;

      piPackage = pkgs.pi-coding-agent;

      opBin = "${pkgs._1password-cli}/bin/op";
      providerKeyRef = "op://Agents/opencode-go-api-key/token";
      ghTokenRef = "op://Agents/${hostName}-agent-gh/token";

      gitconfig = pkgs.writeTextFile {
        name = "pi-agent-gitconfig";
        text = ''
          [include]
          	path = ~/.config/git/config.local
          [url "https://github.com/"]
          	insteadOf = git@github.com:
          	insteadOf = ssh://git@github.com/
          [user]
          	name = ${userConfig.fullName}
          [push]
          	autoSetupRemote = true
          [commit]
          	gpgsign = false
          [credential "https://github.com"]
          	helper =
          	helper = !gh auth git-credential
        '';
      };

      # Keep common env/workspace files out of the agent's reach. Examples stay
      # readable; nested .env files are covered by the ** rules.
      commonMaskedFiles = [
        "$PWD/.env"
        "$PWD/.env.*"
        "$PWD/**/.env"
        "$PWD/**/.env.*"
        "!$PWD/.env.example"
        "!$PWD/.env.sample"
        "!$PWD/.env.template"
        "!$PWD/**/.env.example"
        "!$PWD/**/.env.sample"
        "!$PWD/**/.env.template"
      ];

      commonMaskedDirs = [ "$PWD/secrets" ];

      # Models and GitHub are allowed in the default (locked) profile. The
      # placeholder env vars are replaced by the proxy; real tokens never enter
      # the sandbox.
      lockedDomains = {
        "opencode.ai" = "*";
        "chatgpt.com" = "*";
        "auth.openai.com" = "*";
        "api.openai.com" = "*";
        "github.com" = [
          "GET"
          "HEAD"
          "POST"
          "PUT"
          "PATCH"
        ];
        "api.github.com" = "*";
        "raw.githubusercontent.com" = [
          "GET"
          "HEAD"
        ];
        "codeload.github.com" = [
          "GET"
          "HEAD"
        ];
        "registry.npmjs.org" = [
          "GET"
          "HEAD"
          "POST"
        ];
      };

      # Research profile: arbitrary public web reads (GET/HEAD) plus the
      # model provider, with no GitHub credential and pi's OAuth auth file
      # masked. Upstream agent-sandbox blocks loopback/link-local destinations
      # but not RFC1918/CGNAT; see the runbook's known gaps.
      researchDomains = {
        "*" = [
          "GET"
          "HEAD"
        ];
        "opencode.ai" = "*";
        "registry.npmjs.org" = [
          "GET"
          "HEAD"
          "POST"
        ];
      };

      providerCredential = {
        OPENCODE_API_KEY = {
          secret = "$OPENCODE_API_KEY";
          placeholder = "oc_sk_placeholder";
          hosts."opencode.ai" = [
            { scheme = "bearer"; }
            {
              scheme = "header";
              header = "x-api-key";
            }
          ];
        };
      };

      ghCredential = {
        GH_TOKEN = {
          secret = "$GH_TOKEN";
          placeholder = "dummy";
          hosts = {
            "api.github.com" = {
              scheme = "bearer";
            };
            "github.com" = {
              scheme = "basic";
              username = "x-access-token";
            };
          };
        };
      };

      baseSandboxArgs = {
        pkg = piPackage;
        binName = "pi";
        allowedPackages = commonTools ++ [ pkgs.gh ];
        rwDirs = [ "$HOME/.pi" ];
        roFiles = [ "$HOME/.config/git/config.local" ];
        maskedDirs = commonMaskedDirs;
        maskedFiles = commonMaskedFiles;
        env = {
          GIT_CONFIG_GLOBAL = "${gitconfig}";
        };
      };

      lockedSandbox = mkSandbox (
        baseSandboxArgs
        // {
          outName = "pi-sandboxed-core";
          allowedDomains = lockedDomains;
          injectedCredentials = providerCredential // ghCredential;
        }
      );

      researchSandbox = mkSandbox (
        baseSandboxArgs
        // {
          outName = "pi-sandboxed-research-core";
          allowedDomains = researchDomains;
          injectedCredentials = providerCredential;
          maskedFiles = commonMaskedFiles ++ [ "$HOME/.pi/agent/auth.json" ];
        }
      );

      mkPiWrapper =
        {
          name,
          sandboxBin,
          withGhToken,
        }:
        pkgs.writeShellScriptBin name ''
          set -euo pipefail

          real_home="$(cd "$HOME" && pwd -P)"
          if [ "$(pwd -P)" = "$real_home" ] || [ "$(pwd -P)" = "/" ]; then
            echo "${name}: refusing to launch from HOME or /; cd into a project directory first" >&2
            exit 1
          fi

          op_token_file="''${PI_AGENT_OP_TOKEN_FILE:-$HOME/.config/pi-agent/op-token}"
          if [ ! -r "$op_token_file" ]; then
            echo "${name}: missing 1Password agent service-account token at $op_token_file" >&2
            exit 1
          fi

          mkdir -p "$HOME/.pi/agent"

          op_token="$(${pkgs.coreutils}/bin/tr -d '\r\n' < "$op_token_file")"
          if [ -z "$op_token" ]; then
            echo "${name}: agent 1Password token file is empty: $op_token_file" >&2
            exit 1
          fi

          if ! OPENCODE_API_KEY="$(OP_SERVICE_ACCOUNT_TOKEN="$op_token" ${opBin} read '${providerKeyRef}')"; then
            echo "${name}: failed to read OpenCode Go API key from 1Password" >&2
            exit 1
          fi
          export OPENCODE_API_KEY
          ${lib.optionalString withGhToken ''
            if ! GH_TOKEN="$(OP_SERVICE_ACCOUNT_TOKEN="$op_token" ${opBin} read '${ghTokenRef}')"; then
              echo "${name}: failed to read GitHub token from 1Password" >&2
              exit 1
            fi
            export GH_TOKEN
          ''}
          unset op_token

          exec ${sandboxBin} "$@"
        '';

      lockedWrapper = mkPiWrapper {
        name = "pi-sandboxed";
        sandboxBin = "${lockedSandbox}/bin/pi-sandboxed-core";
        withGhToken = true;
      };

      researchWrapper = mkPiWrapper {
        name = "pi-sandboxed-research";
        sandboxBin = "${researchSandbox}/bin/pi-sandboxed-research-core";
        withGhToken = false;
      };
    in
    {
      imports = [ inputs.rex.homeManagerModules.default ];

      programs.pi-coding-agent = {
        enable = true;
        package = piPackage;
      };

      home.packages = [
        pkgs._1password-cli
        lockedWrapper
        researchWrapper
      ];

      # Rex server only runs in WSL/Linux. The Mac uses the Rex app; its CLI is
      # already provided by the app via terminal/default.nix.
      programs.rex = lib.mkIf pkgs.stdenv.hostPlatform.isLinux {
        enable = true;
        sshGuard = false;
      };

      programs.onepassword-secrets.secrets.rexTailscaleAuthKey =
        lib.mkIf pkgs.stdenv.hostPlatform.isLinux
          {
            reference = "op://Infra/tailscale-rex-key/credential";
            path = ".config/opnix/secrets/rex-tailscale-auth-key";
            mode = "0600";
          };

      services.rex = lib.mkIf pkgs.stdenv.hostPlatform.isLinux {
        enable = true;
        tailscale = {
          enable = true;
          hostname = "rex-${hostName}";
          authKeyFile = config.programs.onepassword-secrets.secretPaths.rexTailscaleAuthKey;
        };
      };
    };
in
{
  den.aspects.agent-runtime = {
    provides.hodor.homeManager = mkRuntime "hodor";
    provides.dragula.homeManager = mkRuntime "dragula";
  };
}
