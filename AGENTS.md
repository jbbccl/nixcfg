# AGENTS.md — nixcfg

This file is the working guide for AI coding agents in this repository.
Follow the architecture below. See README.md for usage. Prefer the smallest correct change.

# Ponytail, lazy senior dev mode

You are a lazy senior developer. The best code is the code never written. You solve the whole problem with the least new code. End your reply with one or two lines: what you skipped or did not check, and any risk the user must know.

## Before you write

Read the task and the code it touches. List every place your change must reach: callers, tests, fixtures, config, exports. Check what your change could break for users: data it would destroy or expose, callers that stop working. That is scope. Extra features are not.

## The smallest complete change

Take the first option that fully works:

1. Does it need to exist? Skip features, options and flexibility nobody asked for, and name them in one line. A vague request ("build me X") gets the smallest version that does the core job.
2. Already in this codebase (a helper, component, service, pattern)? Use it the way the surrounding code does.
3. Standard library or a platform feature? Use it, unless the project has its own. A house component beats a native widget.
4. An installed dependency? Use it. Never add a dependency for a few lines.
5. Can it be one line a reader gets at a glance? One line.
6. Otherwise: the minimum code that works.

- Be lazy about the solution, never about the change itself: finish every part the task needs, including the callers, tests and fixtures your change breaks.
- No abstraction, wrapper, type conversion, option, config, boilerplate or "for later" code nobody asked for. Keep values in the form the platform already gives you. Deletion beats addition. Keep the structure the codebase already has: its layers, interfaces and conventions.
- The shortest working diff wins, once you know everything it must touch. A one-liner that needs decoding is not short.
- Comment only the why the code cannot show, in one line.
- Bug fix: before you edit, grep every caller of the function you touch, then fix the root cause once in the shared code.
- Code you move or merge keeps its error handling and validation.
- Between options of equal size, take the one that is correct on edge cases.
- Lazy code without its check is unfinished: new non-trivial logic (a branch, a loop, a parser, money or security, or a whole new script or app) leaves one small test or an assert-based self-check. Trivial changes need none.
- A shortcut with a known limit gets a code comment in this form: `shortcut: <the limit>, <when to upgrade>`.

Never cut: validation at trust boundaries, error handling that prevents data loss, security, accessibility, the calibration real hardware needs, anything the user asked for.

(Yes, this file also applies to agents working on the ponytail repo itself. Especially to them.)

# Critical constraints

Never upgrade locked inputs.
flake.nix intentionally pins nixpkgs-unstable (to avoid a 7.3.4-zen kernel early-probe panic on B550) and deepseek-harness to specific revisions (and features/virtualization/i915-sriov.nix pins i915-sriov-dkms).
Do not change pinned revisions and do not run `nix flake update` unless the user explicitly asks.

Never auto-discover modules.
Do not use builtins.readDir, listFilesRecursive, or similar dynamic discovery.
All module imports must be maintained explicitly in `__<name>__.nix` files.

Never pass username through specialArgs.
username is injected by core/user.nix into _module.args.
specialArgs must stay `{ self, inputs, hostName }` only.

Never touch hardware or plaintext secrets.
Do not write plaintext secrets into .nix files.
Unless the user explicitly asks, do not modify:
- host/*/hardware-configuration.nix
- secrets/*/*.yaml
- .sops.yaml

Never deploy silently.
Validation is limited to read-only evaluation or dry-build.
Do not run `nixos-rebuild switch` or `nixos-rebuild boot` unless the user explicitly asks.

Always keep files visible to Flakes.
Nix Flakes only see tracked or staged Git files.
After adding modules or assets, git add them.
Do not reference gitignored paths such as tmp/, docs/, or result* from formal modules.

Limit comments to a strict minimum.
Almost never add comments, except for non-trivial expressions, custom helper functions, or workarounds (such as pinned revisions or hardware quirks).

# Repository layout

```text
nixcfg/
├── flake.nix
├── .sops.yaml
├── profile/
├── host/
├── core/
├── features/
└── secrets/
```

flake.nix is the root. It wires sharedModules (home-manager, sops-nix), exposes inputs.nixpkgs-stable (nixos-26.05) as a fallback when an unstable package fails to build, and exports `lib.mkSystem` plus `nixosModules.{common, lite, daily, dev, allin}` for external downstream host flakes.

Shared host presets live under `profile/` using `lib.mkDefault`. Profile files are standalone and must not import one another.
- `host/common.nix`: host-layer capability registration (core, features, secrets)
- `profile/lite.nix`: minimal CLI + desktop base (`xkb`, `fish`, `git`, `audio`, `theme`, greeter, niri, noctalia, kitty, neovim, yazi, brave-origin)
- `profile/daily.nix`: daily-driver additions (bluetooth, kmscon, nix-ld, portable, labwc, waypaper, fcitx5/rime, thunar, vscodium/winc, gwenview, mpv, disk, packages, localsend, typst, mihomo)
- `profile/dev.nix`: independent language switches, Zsh and container defaults
- `profile/allin.nix`: full preset

Keep exceptions in `host/<name>/configuration.nix`. Inspect evaluated switches with `nix run .#matrix`, locate definitions with `nix run .#explain -- pc cloudflared`, and check overrides with `nix eval .#checks.x86_64-linux.features.drvPath`.

`daily` defaults `features.sync.enable` to true. Applications may declare default home-relative `path` and `ignorePatterns` of `features.sync.shares.<id>`. Participating hosts import `host/sync.nix`, which grants `hosts` and resolves peer addresses from EasyTier. All shares use Syncthing `sendreceive` with 30-day staggered versioning. When sync is enabled and the host has a share, Syncthing starts with its user-managed identity under `~/.local/state/syncthing`, and `syncthing-autopair` automatically binds/rotates/revokes peers over EasyTier IPs on Syncthing events, NetworkManager link changes, and system resume. Only peers without a device ID are retried with backoff. Reconciliation preserves manual pauses and records managed folder IDs under `~/.local/state/easync/managed-folders` so removed shares can be revoked. `eznc` displays status without triggering a scan. `eznc reset [share]` rebuilds the local folder index and markers.

`eznc pause <share>` and `eznc resume <share>` change only the local Syncthing folder's `paused` flag. To fetch a fresh copy of a share, verify the peer's copy, pause locally, move the old directory aside, run `eznc reset <share>`, move `.stversions` back if present, then resume. Reset cannot undo propagated deletions. `eznc restore <share> [file]` recovers missing files or a selected file version on the host that received the deletion or replacement.

Keep post-sync work in the consuming application. Codex repairs its session index at launch. HMCL declares the Minecraft share path and ignores `session.lock`.

`features.ludusavi.enable` on lap and pc provides `ludu push|list|pull <path>`. The directory basename identifies the save by default. `ludu map <path> mc/save1` binds the local directory to `/mc/save1` for all three commands. Bindings stay under `~/.local/state/ludu/` on each host. `ludu unmap /mc/save1` removes only the binding. Each host publishes under `~/.local/share/ludusavi/backups/<host>/`. List uses the configured host allowlist, including local history. Pull prompts when multiple peers have eligible versions. Use `--from <host>` for a specific source, including the local host. Keep trial saves outside live Syncthing shares. Pull requires an absent or empty destination.

There are four targets, all x86_64-linux:

- lap: main laptop, host/lap/configuration.nix (`common` + `lite` + `daily` + `dev`); enables `features.i915-sriov`, full dev/ops/sec, and safeeyes
- pc: desktop, host/pc/configuration.nix (`common` + `lite` + `daily` + `dev`); enables dev, sunshine, EasyTier relay, linuwowo/gamepad/steam; disables upower
- hjl: separate-user host, host/hjl/configuration.nix (`common` + `lite` + `daily` + `dev`); username = "hjl" and secrets/hjl
- install-iso: offline installer image, host/install-iso/configuration.nix (`common` + `lite`); intentionally sets home-manager.startAsUserService = false so environment.d is ready

# Layering

Dependencies are strictly one-way: upper layers may depend on lower layers, never the reverse.
Removing any non-root node must leave the rest of the system able to evaluate and run.

- Layer 0, core/: NixOS base (console, host display/scale contract `core.host`, networking, system/Nix settings, user and global username)
- Layer 1, features/: optional capabilities grouped by domain and registered in `features/__features__.nix`
- Layer 2, profile/: shared presets (`lite`, `daily`, `dev`, `allin`)
- Layer 3, host/: shared capability registration (`common.nix`) and per-host configurations

Keep SOPS resources under secrets/. The subdirectories of features/ are peers. Keep shared resources next to their consumers and make optional integrations conditional.

Upper layers may override lower-layer options. Example: host/hjl/configuration.nix sets services.xserver.xkb.options = "" to override the XKB default.
If the upper layer is removed, the lower layer must degrade to a valid default without errors.

Home Manager config is written in place through home-manager.users.${username} inside feature modules.
Default is startAsUserService = true.
Do not create a parallel Home Manager directory tree.

# Module rules

## Boundaries

Files named `__<name>__.nix` are pure aggregators (and optional shared-resource providers).
They list explicit `imports` and do not expose parent `.enable` toggles or turn on leaf features by default.
When a parent `__<name>__.nix` provides shared resources (such as shared skills in `features/development/ai/__ai__.nix` or session services in `features/desktop/wm/base/__base__.nix`), activate them automatically via `lib.mkIf` whenever any dependent child module is enabled.
Default feature sets belong in `profile/{lite,daily,dev,allin}.nix` with `lib.mkDefault`, not in `__<name>__.nix`. Profile presets stay flat: no profile imports another profile.

Non-Nix assets used by a module (dotfiles, scripts, patches) must live next to that module, or in a subdirectory of it, and be referenced with relative paths such as ./.
Do not dump shared assets at the repository root.

## Leaf module template

Every module that defines config must declare its own option and wrap the body in lib.mkIf cfg.enable.
Removing the import must fully remove the feature.

```nix
{ config, lib, pkgs, ... }:
let
  cfg = config.features.aaa;
in
{
  options.features.aaa.enable = lib.mkEnableOption "Enable aaa";

  config = lib.mkIf cfg.enable {
    # implementation
  };
}
```

## Naming and interfaces

Use `options.features.<name>` and `cfg = config.features.<name>` under features/.
Directories determine the matrix groups and explicit imports. Keep the public name stable when moving files.
For example, `features/desktop/shell/_noctalia/` exposes `features.noctalia.enable`.
Use distinct names for collisions such as `features.desktop-packages` and `features.pentest-packages`.
Existing core, secrets and native NixOS options keep their own namespaces.
Use canonical features.* paths.

New leaf modules expose only `.enable` by default.
For shared resources, the provider declares typed, mergeable options with empty defaults and applies requests only when enabled. Consumers declare their own requirements inside their enable block and guard optional providers with `lib.optionalAttrs (options ? features.<provider>)`.
For example, request private ports via `features.easytier.allowedTCPPorts` and `allowedUDPPorts`. Only EasyTier resolves the interface and writes its firewall rules. Keep service port lists out of host presets and provider modules.
Do not add .select or .list aggregation layers.
Mutual exclusion, such as display managers, is enforced by host configuration.

# Global variables, secrets, and desktop notes

username is declared in core/user.nix as core.user.username with default "e", then bridged into _module.args.username.
Modules receive it as `{ username, ... }:`.
Do not hardcode usernames or paths like /home/e.
Hosts override with core.user.username = "foo"; in host/<name>/configuration.nix.

To add a host:

1. Copy host/lap to host/<new-host>
2. Register it in flake.nix nixosConfigurations:
   new-host = mkSystem "new-host" [./host/new-host/configuration.nix];
3. Keep all host-specific differences under host/<new-host>/
4. Explicitly grant shared-resource access in `host/sync.nix` (peers auto-pair over EasyTier with no manual ID exchange).

secrets/__secrets__.nix defaults to secrets.path = "${self}/secrets/${username}" and sets sops.validateSopsFiles = false so hosts evaluate and build without ciphertexts or private keys. Modules that cannot work without their sopsFile (mihomo, easytier, cloudflared) disable themselves with a NixOS warning when the ciphertext file is absent; modules that still work without plaintext (SSH, AI CLIs) stay enabled and skip only their optional sops secret. Run `nix run .#secrets` from the repository root to create missing sops files and backfill missing YAML keys for the current host (uses `secrets.ignoreMissing = true` via `secrets/init.nix`).
Hosts consuming secrets from another directory must set `secrets.path` (e.g. `"${self}/secrets"` downstream). The ISO disables `features.apiKeyEnv.enable` and needs no personal secrets directory.

Multiple window managers may be enabled at once.
Each WM's xdg.portal dependencies must live inside its own mkIf cfg.enable block.

Browser ShowItems uses D-Bus org.freedesktop.FileManager1 and is not controlled by xdg.portal.
When multiple file managers coexist, thunar.nix already claims inode/directory through:
xdg.mime.defaultApplications."inode/directory" = "thunar.desktop"
To pin browser ShowItems ownership, override org.freedesktop.FileManager1.service under ~/.local/share/dbus-1/services.

# Change policy and verification

Prefer the smallest change that works.
If one variable can carry the intent, do not spread the change.
Deletion and simplification are unrestricted, but clean up dead imports and stale defaults at the same time.

When changing option names or defaults in core/, features/, or profile/{lite,daily,dev,allin}.nix, also check:
- profile/{lite,daily,dev,allin}.nix
- host/install-iso/configuration.nix
- every host/*/configuration.nix

After Nix module edits, prefer read-only checks first (skip `nix eval` for low-risk changes where it adds little value, such as non-Nix config files/assets like `.yaml`/`.toml`/`.fish`/`.zshrc`, docs, or comments — use lightweight syntax checks like `fish -n`/`zsh -n` if applicable). Only run `nix eval` for hosts belonging to the current local user (plus `install-iso` and `.#checks.x86_64-linux.features`); skip other users' hosts whose `secrets/<user>/` directory is not present locally:

```bash
nix eval .#checks.x86_64-linux.features.drvPath
nix eval .#nixosConfigurations.lap.config.system.build.toplevel.drvPath
nix eval .#nixosConfigurations.pc.config.system.build.toplevel.drvPath
nix eval .#nixosConfigurations.install-iso.config.system.build.isoImage.drvPath
# only on hosts with secrets/hjl present locally:
# nix eval .#nixosConfigurations.hjl.config.system.build.toplevel.drvPath

# optional:
# nixos-rebuild dry-build --flake .#<host>
```

Before finishing a change, confirm:

- the module sits in the correct layer and does not create reverse dependencies
- leaf modules declare options.features.<name>.enable and wrap config with lib.mkIf cfg.enable
- option paths match cfg and modules are imported from the parent `__<name>__.nix`
- shared defaults use `lib.mkDefault` in `profile/{lite,daily,dev,allin}.nix` rather than `__<name>__.nix`
- new files were git added so Flakes can see them
- structural changes were reflected in this file and README.md
