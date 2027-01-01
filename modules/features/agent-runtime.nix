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

      piPackage = pkgs.unstable.pi-coding-agent;

      # Carry local patches for nono 0.84.0: a runtime probe for WSL2
      # seccomp-notify (6.18 NAT supports it; nono statically gates WSL2),
      # recognizing GitHub CLI's "Authorization: token <phantom>" scheme
      # (needed on both hosts), supervised Linux deny-within-allow
      # enforcement for capability_elevation, and wildcard TLS-intercept
      # route-filter matching for allow_domain entries with endpoints. See
      # docs/plans/nono-pi-runtime-trial.md.
      nonoPackage = pkgs.unstable.nono.overrideAttrs (old: {
        patches = (old.patches or [ ]) ++ [ ./nono-trial.patch ];
      });

      opBin = "${pkgs._1password-cli}/bin/op";
      providerKeyRef = "op://Agents/opencode-go-api-key/token";
      ghTokenRef = "op://Agents/${hostName}-agent-gh/token";
      # Dedicated per-host 1Password service-account token for the nono
      # runtime itself (host-side op:// resolution). It is provisioned
      # out-of-band at 0600 and never exposed to the sandbox or rendered by
      # opnix; see docs/plans/nono-pi-runtime-trial.md.
      nonoTokenFile = ".config/nono/op-token";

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

      # GitHub HTTPS uses Basic auth with username x-access-token; nono's
      # basic_auth mode base64-encodes the whole secret, so capture the
      # prefixed credential host-side.
      githubGitCredential = pkgs.writeShellScript "pi-agent-github-git-credential" ''
        set -eu
        token="$(${opBin} read '${ghTokenRef}')"
        printf 'x-access-token:%s' "$token"
      '';

      # Consolidated trial profile. Arbitrary public web GET/HEAD is allowed
      # by default; write methods and credentials are scoped to providers,
      # GitHub, and npm. See docs/plans/nono-pi-runtime-trial.md.
      opencodeRoute =
        {
          header,
          format,
          path,
        }:
        {
          upstream = "https://opencode.ai";
          credential_key = providerKeyRef;
          env_var = "OPENCODE_API_KEY";
          inject_header = header;
          credential_format = format;
          endpoint_rules = [
            {
              method = "*";
              path = path;
            }
          ];
        };

      openaiTokenFields = [
        {
          path = "access_token";
          kind = "opaque";
        }
        {
          path = "refresh_token";
          kind = "opaque";
        }
        {
          path = "id_token";
          kind = "jwt";
        }
      ];

      openaiTokenEndpoint = path: {
        host = "https://auth.openai.com";
        inherit path;
        response_fields = openaiTokenFields;
        request_body = "auto";
        request_nonce_fields = [ "refresh_token" ];
      };

      fullMethodDomain = domain: {
        inherit domain;
        endpoints = [
          {
            method = "*";
            path = "/**";
          }
        ];
      };

      piProfile = {
        extends = "default";
        meta = {
          name = "pi";
          version = "1.0.0";
          description = "pi coding agent trial profile (nono)";
        };
        groups.include = [
          "node_runtime"
          "rust_runtime"
          "python_runtime"
          "nix_runtime"
          "git_config"
          "unlink_protection"
          {
            name = "user_caches_macos";
            when = "macos";
          }
          {
            name = "user_caches_linux";
            when = "linux";
          }
          {
            name = "linux_sysfs_read";
            when = "linux";
          }
        ];
        security = {
          signal_mode = "isolated";
          # Linux needs supervised file-open checks to enforce filesystem.deny
          # inside the writable workdir (Landlock cannot carve out deny paths).
          capability_elevation = pkgs.stdenv.hostPlatform.isLinux;
        };
        filesystem = {
          allow = [ "$HOME/.pi" ];
          read_file = [ "$HOME/.config/git/config.local" ];
          deny = [
            "$HOME/.config/nono"
            "$HOME/.config/pi-agent"
            "$WORKDIR/.env"
            "$WORKDIR/.env.*"
            "$WORKDIR/**/.env"
            "$WORKDIR/**/.env.*"
            "$WORKDIR/secrets"
          ];
        };
        workdir.access = "readwrite";
        environment = {
          deny_vars = [
            "OP_*"
            "OPENAI_*"
            "ANTHROPIC_*"
            "GEMINI_*"
            "GOOGLE_*"
            "AWS_*"
            "CODEX_*"
            "CLAUDE_*"
            "GH_TOKEN"
            "GITHUB_TOKEN"
            "OPENCODE_API_KEY"
            "NPM_TOKEN"
            "GITLAB_TOKEN"
            "NONO_OP_TOKEN_FILE"
            "PI_AGENT_OP_TOKEN_FILE"
            "SSH_AUTH_SOCK"
            "SSH_AGENT_PID"
          ];
          case_insensitive_vars = true;
          set_vars = {
            GIT_CONFIG_GLOBAL = "${gitconfig}";
          };
        };
        network = {
          block = false;
          allow_domain = [
            {
              domain = "*";
              endpoints = [
                {
                  method = "GET";
                  path = "/**";
                }
                {
                  method = "HEAD";
                  path = "/**";
                }
              ];
            }
            (fullMethodDomain "opencode.ai")
            (fullMethodDomain "auth.openai.com")
            (fullMethodDomain "api.openai.com")
            (fullMethodDomain "github.com")
            (fullMethodDomain "api.github.com")
            (fullMethodDomain "raw.githubusercontent.com")
            (fullMethodDomain "codeload.github.com")
            (fullMethodDomain "registry.npmjs.org")
          ];
          # pi's ChatGPT OAuth login binds its local callback on 127.0.0.1:1455.
          open_port = [ 1455 ];
          credentials = [
            "opencode_anthropic"
            "opencode_google"
            "opencode_openai"
            "github_api"
            "github_git"
          ];
          custom_credentials = {
            opencode_anthropic = opencodeRoute {
              header = "x-api-key";
              format = "{}";
              path = "/inference/go/anthropic/**";
            };
            opencode_google = opencodeRoute {
              header = "x-goog-api-key";
              format = "{}";
              path = "/inference/go/google/v1beta/**";
            };
            opencode_openai = opencodeRoute {
              header = "Authorization";
              format = "Bearer {}";
              path = "/inference/go/openai/v1/**";
            };
            github_api = {
              upstream = "https://api.github.com";
              credential_key = ghTokenRef;
              env_var = "GH_TOKEN";
              phantom_format = "ghp_{}";
              inject_header = "Authorization";
              credential_format = "token {}";
            };
            github_git = {
              upstream = "https://github.com";
              credential_key = "cmd://github_git";
              env_var = "GH_TOKEN";
              phantom_format = "ghp_{}";
              inject_mode = "basic_auth";
            };
          };
        };
        credential_capture.github_git = {
          command = [ "${githubGitCredential}" ];
          timeout_secs = 10;
          cache_ttl_secs = 300;
        };
        credential_providers.openai_chatgpt = {
          type = "oauth_capture";
          token_endpoints = [
            (openaiTokenEndpoint "/api/accounts/oauth/token")
          ];
          api_hosts = [ "https://api.openai.com" ];
          credential_store = {
            type = "file_json";
            path = "$HOME/.pi/agent/auth.json";
            phantom_fields = [
              "openai.access"
              "openai.refresh"
            ];
          };
        };
        credential_routes = [
          {
            name = "openai_chatgpt";
            provider = "openai_chatgpt";
          }
        ];
        open_urls = {
          allow_origins = [
            "https://auth.openai.com"
            "https://github.com"
          ];
          allow_localhost = true;
        };
        allow_launch_services = true;
        rollback = {
          exclude_patterns = [
            "node_modules"
            ".next"
            "__pycache__"
            "target"
            ".pi"
          ];
          exclude_globs = [ "*.tmp.[0-9]*.[0-9]*" ];
        };
      };

      # Legacy agent-sandbox wrappers stay available until the nono trial is
      # validated on both hosts; the old workflow is then removed.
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

          op_token_file="''${NONO_OP_TOKEN_FILE:-$HOME/${nonoTokenFile}}"
          if [ ! -r "$op_token_file" ]; then
            echo "${name}: missing 1Password nono service-account token at $op_token_file" >&2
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

      # The nono trial uses plain `nono run --profile pi -- pi`; the fish
      # function only supplies the dedicated nono 1Password service-account
      # token to nono's own process (nono strips it from the sandbox).
      programs.fish.functions.nono = {
        description = "Run nono with the nono 1Password service-account token";
        body = ''
          if test "$argv[1]" = "run"
              set -l real_pwd (pwd -P)
              set -l real_home (string replace -r '/$' "" "$HOME")
              if test "$real_pwd" = "$real_home" -o "$real_pwd" = "/"
                  echo "nono: refusing to run from HOME or /; cd into a project directory first" >&2
                  return 1
              end
              set -l token_file "$HOME/${nonoTokenFile}"
              if not test -r "$token_file"
                  echo "nono: missing 1Password nono service-account token at $token_file" >&2
                  return 1
              end
              set -lx OP_SERVICE_ACCOUNT_TOKEN (string trim < "$token_file")
              if test -z "$OP_SERVICE_ACCOUNT_TOKEN"
                  echo "nono: nono 1Password token file is empty: $token_file" >&2
                  return 1
              end
              # Keep the invocation inside this block: fish's `set -l` is
              # block-scoped, so exporting the token inside the `if` and
              # calling `command nono` outside it would drop the variable.
              command nono $argv
          else
              command nono $argv
          end
        '';
      };

      xdg.configFile."nono/profiles/pi.jsonc".text = builtins.toJSON piProfile;

      home.packages = [
        pkgs._1password-cli
        nonoPackage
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
