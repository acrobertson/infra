# Dotfiles 2: Nix Boogaloo

Nix flake for managing personal host and home configurations.

## Hosts

| Name      | Platform         | Description                     |
| --------- | ---------------- | ------------------------------- |
| `pequod`  | `aarch64-darwin` | Macbook (`nix-darwin`)     |
| `dragula` | `aarch64-darwin` | Macbook (`nix-darwin`) |
| `hodor`   | `x86_64-linux`   | Windows Desktop (`NixOS-WSL`)   |

## Layout

Using the [Den](https://github.com/denful/den) framework.

Every nix file in `modules/` is a `flake-parts` module imported automatically with [import-tree](https://github.com/denful/import-tree).

| Directory           | Purpose                                                                                                                                                |
| ------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------ |
| `modules/features/` | One file or directory per feature: terminal, git, desktop, etc… Each feature configures every Nix class it touches (`darwin`, `homeManager`, `nixos`). |
| `modules/hosts/`    | Host definitions                                                                                                                                       |
| `modules/users/`    | User profile configs                                                                                                                                   |
| `modules/flake/`    | Vanilla flake config: systems, overlays, checks, etc.                                                                                                  |
| modules/den.nix`    | Den config                                                                                                                                             |

## Rebuilding a host

From a checkout of this flake, on the host, using [`nh`](https://github.com/viperML/nh):

```console
# macOS hosts
nh darwin switch -H pequod -a .
nh darwin switch -H dragula -a .

# NixOS-WSL
nh os switch -H hodor -a .
```

`nh` with the `--ask`/`-a` flag prompts for confirmation with a list of the packages that will be added, removed and updated before applying the switch.

Home Manager is imported directly into each system configuration, so both the system and home configs can be rebuilt together.

## Secrets

Config secrets are stored in 1Password and rendered at Home Manager activation by [opnix](https://github.com/brizzbuzz/opnix). Only `op://` references live in Nix. The Git commit email lives at `op://Infra/Git/email` and is rendered to `~/.config/git/config.local` (mode `0600`), which Home Manager's Git config includes. `programs.git.settings.user.useConfigOnly = true` makes commits fail rather than guess an identity if that file is missing.

Each host has its own read-only service account scoped to the `Infra` vault (`opnix-pequod`, `opnix-dragula`, `opnix-hodor`). The accounts are non-expiring; rotate or revoke them manually when needed. The token is stored outside the Nix store at `~/.config/opnix/token` (mode `0600`; keep it on the Linux filesystem on WSL, not `/mnt/c`).

### First-time token provisioning

1. On the host, run the normal switch once. This installs `opnix`; without a token it warns and skips retrieval, and Git commits fail safely because of `useConfigOnly`.
2. Store that host's service-account token:
   ```console
   opnix token set --path "$HOME/.config/opnix/token"
   ```
3. Rerun the switch so activation renders `~/.config/git/config.local`.
4. Verify:
   ```console
   git config --show-origin user.email
   stat -f '%Sp' ~/.config/git/config.local   # macOS: -rw-------
   ```
   On NixOS-WSL use `stat -c '%a' ~/.config/git/config.local`.

### Rotating a token

Generate a new token for the host's service account in 1Password, run `opnix token set --path "$HOME/.config/opnix/token"` on that host, rerun the switch, then revoke the old token.
