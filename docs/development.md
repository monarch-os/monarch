# Development reference

Repository paths below are relative to the repository root. Common contribution rules live in [AGENTS.md](../AGENTS.md); validation procedures live in the [testing guide](../agents/skills/testing.md).

## Command Naming

All commands start with `monarch-`. Prefixes indicate purpose.

The authoritative user-facing command group list lives in `bin/monarch` in `GROUP_DESCRIPTIONS`. Update it when adding a browsable group. Do not add a group whose commands are all `# monarch:hidden=true`: the table advertises groups independently of command visibility. Consult the router instead of maintaining a second exhaustive prefix list here.

## Command Metadata

Commands in `bin/` can declare CLI metadata in comments near the top of the file. `bin/monarch` scans the first 80 lines, and tests expect command metadata to remain valid.

Supported metadata keys:

- `# monarch:summary=...` - short help text
- `# monarch:group=...` - command group when it differs from the filename-derived prefix
- `# monarch:name=...` - command name within the group
- `# monarch:args=...` - usage arguments
- `# monarch:examples=...` - examples separated with ` | `
- `# monarch:alias=...` / `# monarch:aliases=...` - alternate routes
- `# monarch:hidden=true` - hide from default command listings
- `# monarch:requires-sudo=true` - mark commands that require sudo

Prefer explicit metadata for user-facing commands. Keep routes consistent with the filename unless there is a deliberate alias or compatibility route.

Example:

```bash
# monarch:summary=Take a screenshot
# monarch:group=capture
# monarch:args=[smart|region|windows|fullscreen] [slurp|copy]
# monarch:examples=monarch screenshot | monarch capture screenshot region
# monarch:aliases=monarch screenshot
```

## Shell Helper Descriptions

Shell aliases live in `default/shells/aliases`, and named functions live in
`default/shells/fns/`. Their descriptions for the command picker are maintained
in `default/shells/command-descriptions.tsv`.

- Each row has two fields separated by a literal tab: helper name and a short
  English description. There is no header; names must be unique.
- When adding, renaming, removing or changing the behavior of a public helper,
  update its description in the same change. Keep the row when moving a helper
  from an alias to a function without changing its name.
- Describe what the helper does, rather than repeating its shell definition.
  Keep entries for conditionally available helpers; omit internal functions
  whose names start with `_`.

The TSV documents shell helpers only. Command descriptions for `bin/monarch-*`
still come from their `# monarch:summary` metadata via `monarch commands --json`.
User-defined helpers without a catalog entry remain visible in the picker with
a generic description.

Validate changes with `bash test/shell.d/shell-helpers-test.sh`, which checks
unique description names and coverage of the loaded Monarch helpers.

## Install Scripts

Install entry points (`install.sh`, `boot.sh`) use `#!/bin/bash`. Many scripts under `install/` are sourced via `run_logged` and intentionally do not have shebangs.

Install stage files follow this pattern:

- `install/*/all.sh` lists scripts in execution order
- leaf scripts are sourced by `run_logged $MONARCH_INSTALL/path/to/script.sh`
- avoid `exit` in sourced install scripts unless intentionally aborting the install
- use `$MONARCH_INSTALL` and `$MONARCH_PATH` instead of hard-coded Monarch paths
- keep root hardware logic under `install/hardware/` and session-dependent fixes under `install/user/hardware/`
- prefer helper commands for package and command checks where available

Raw `command -v`, `pacman`, and `pacman-key` are acceptable in bootstrap/preflight/package-helper contexts where the helper commands may not be available yet or where direct package-manager behavior is the point of the script.

The [provisioning LUKS rekey contract](provisioning-luks-rekey.md) documents durable disk-ownership phases, reset staging, boot verification, required runtime tools and keyboard-artifact guarantees and acceptance limits.

## Helper Commands

Use these instead of raw shell commands:

- `monarch-cmd-missing` / `monarch-cmd-present` - check for commands
- `monarch-pkg-missing` / `monarch-pkg-present` - check for packages when the add/drop helper cannot already express the operation
- `monarch-pkg-add` - install packages from configured pacman repositories; if a configured repository database is missing or unreadable, ask before running a full `pacman -Syu` and stop if it fails or is declined. This checks database presence, not freshness. Use `monarch-pkg-aur-add` for AUR packages.
- `monarch-pkg-drop` - remove packages instead of raw `pacman -R*`
- `monarch-notification-send` - send desktop notifications instead of raw `notify-send`
- `monarch-hw-asus-rog` - detect ASUS ROG hardware (and similar `hw-*` commands)

Exceptions are allowed for bootstrap, preflight, reconciliation, and package-helper scripts where the helper may not be available yet, where the helper itself is being implemented, or where direct package-manager behavior is required.

Invoke dependencies guaranteed by the default package set directly. Presence checks are for optional dependencies or code that runs before those packages are installed, not for hiding a broken installation.

The [manual drive password contract](drive-password.md) defines the installed privileged helpers, LUKS1/LUKS2 metadata adapters, durable journal, slot proofs and recovery boundaries.

## Config Structure

`monarch-restart-noctalia` launches the shell through `uwsm-app -t service`, inheriting the user manager's graphical session environment. A scope instead inherits the caller's environment, which is deliberately restricted during updates and cannot resolve user-installed tools. Noctalia runs without `-d` so systemd supervises the foreground process; failure to submit the service propagates to the caller. Do not broaden the updater's privileged command search path to repair a desktop environment.

- `config/` - default configs copied to `~/.config/`
- `config/noctalia/config.toml` - Monarch's Noctalia defaults (theme, bar lanes, per-widget settings, hooks, idle). Noctalia merges *every* `*.toml` in `~/.config/noctalia/`, and keeps its own mutable state in `~/.local/state/noctalia/settings.toml` — never ship that file.
- `config/noctalia/palettes/Monarch.json` - the single Monarch color scheme (`dark` + `light` blocks, plus a `terminal` block of ANSI colors); Noctalia owns colors and dark/light
- `config/noctalia/templates/herdr.toml` - Herdr's single packaged configuration source. Noctalia renders it to `~/.config/herdr/config.toml`; `monarch refresh herdr` restores and reapplies the template.
- `default/noctalia/plugins/` - Luau plugins, seeded to `~/.local/share/noctalia/plugins/` (NOT `~/.config/`) by `monarch`
- `default/noctalia/indicators/` - the shell scripts the bar indicators stream; each emits one JSON object per line
- `themes/<scheme>/` - per-Noctalia-scheme wallpaper sets (flat layout, the only surviving `themes/` content); seeded into `~/.config/monarch/backgrounds/<scheme>/` by `monarch-theme-apply`

### Memory pressure policy

The package copies `etc/` into `/etc`. Memory policy belongs there so both the current settings package and the unified runtime package deploy it without an extra copy step:

- `etc/systemd/user/app.slice.d/10-monarch-oomd.conf` makes application descendants eligible for `systemd-oomd` pressure and swap decisions. Niri runs in `session.slice` through UWSM and is outside this candidate tree. A selected application group can contain several processes, including VMs launched from an agent; eligibility does not guarantee which application will be stopped, nor protection from the kernel OOM killer.
- `etc/systemd/oomd.conf.d/10-monarch.conf` retains the pressure threshold of 50% for 20 seconds. Enabling the daemon alone is insufficient without the application slice policy. User reconciliation reloads the user manager before proceeding so package updates register the new policy; a failed reload stops reconciliation and remains retryable.
- `etc/systemd/zram-generator.conf.d/90-monarch.conf` adopts Omarchy Quattro's RAM-sized logical capacity, `zstd` compression and priority 100. Compression savings depend on the workload; logical swap capacity is not additional physical RAM. Generator drop-ins override the base configuration, while a later local drop-in or a same-named `/dev/null` symlink can override or mask this policy. User systemd policy can override the same-named application slice drop-in or set different values in a later drop-in.

Zram sizing takes effect at the next boot. Installation and reconciliation must not reset active zram, disable swap or restart the desktop to apply it. Disk swap creation and hibernation remain explicit setup operations; this policy does not adopt an unreferenced swapfile, edit `fstab`, remove Docker data or impose a global Docker memory cap. The existing zswap-disable tmpfiles rule avoids double compression and is unchanged.

## Menu

Monarch's interface language is independent of the system locale and Noctalia.
Keep English command metadata, translate only human-facing output, and preserve
command JSON. Shipped
menu presentation fields are translated before user overlays are merged; never
translate actions, guards, routes or user-defined labels.

**The menu is data, not code.** `default/monarch/monarch-menu.jsonc` holds the
tree; the `monarch/menu` Noctalia panel draws it; `bin/monarch-menu` loads the
data for the panel and routes the keybinds to it. Adding a menu entry means
editing the `.jsonc`, never the renderer.

Shipped `label`, `title`, `description` and `disabledLabel` text belongs in the
`menu` section of `default/i18n/en.json`, keyed `<entry-id>.<field>`, with French
translations in `fr.json`. The shipped JSONC contains structure and behavior
only; user extensions may still set presentation fields directly.

- IDs are object keys and **the dotted ID is the tree** — `trigger.share.file`
  is a child of `trigger.share`. There is no parent field to keep in sync.
- Kind is inferred: `action` → action, `target` → link, otherwise submenu.
  Guards are `when` (hide), `checked` (append ✓), `disabled` (listed but inert).
- The user overlays `~/.config/monarch/extensions/monarch-menu.jsonc`, merged per
  key *and per field*, so reusing a shipped ID overrides only what it declares
  and keeps its position. New IDs append. The sample lives in
  `config/monarch/extensions/`.
- Routes resolve exact ID → alias → last ID segment, so `monarch menu style` and
  `monarch menu trigger.capture` both work and new entries rarely need an alias.
  **Watch the group collision**: `monarch menu share` dispatches to the
  `monarch-menu-share` *command*, not to the menu's `trigger.share` route —
  `monarch-menu share` is the one that opens the menu there.
- Anything a row cannot express as one shell command belongs in a command of its
  own (`monarch-capture-screenrecording-with-webcam`, `monarch-reminder -i`),
  because actions run detached and cannot call helpers defined in the renderer.
- Dynamic rows come from a `provider` (`fonts`, `power-profiles`), defined in the
  renderer's `PROVIDER_*` maps. Data can point at one but cannot declare one.

Install rows carry `disabled` with a presence check, so software already on the
machine reads as installed instead of vanishing — the list stays a catalog of
what Monarch can install. Remove rows are the opposite and hide with `when` what
is not there to remove.

The panel (`default/noctalia/plugins/monarch-menu/`) never parses the JSONC: it
calls `monarch-menu --state` for the tree and every guard in one payload, and
`--provider <id>` for runtime rows. The global launcher uses
`--launcher-state`, which omits checked guards it cannot display, through the
plugin's `[[launcher_provider]]` entry (`/mm`). **Do not cache the tree across
opens** — editing the JSONC or the user's extension would then
change nothing until the shell restarted; `--state` is one subprocess and the
guards have to be re-read anyway. Two hard-won constraints govern any panel
work:

- **A plugin callback has a small CPU budget and the host kills the callback that
  exceeds it.** The cost that matters is per-callback total, so do the expensive
  things once and index them: decoding 38 kB of JSON and indexing 266 entries is
  ~3 ms, but deriving a level's children by scanning every entry made `isVisible`
  quadratic (~70 000 pattern matches) and was killed every time. Build lookups in
  the load pass, never per level.
- **Anything per-entry must be a native call, not a Luau loop.** The guards come
  back as a JSON object keyed `<id>:<w|c|d>` precisely so `json.decode` builds
  it; parsing the same 130 lines in Luau blew the budget. Search results are
  capped and breadcrumbs memoised for the same reason — `onQueryChanged` fires
  per keystroke.
- **`ui.box` takes no children** — wrapping a row in one silently drops
  everything inside it (`ui tree: 'box' cannot have children`). Rows carry their
  own `fill`/`radius`/`padding`.

Escape is consumed by the host and closes the panel, so back-navigation is Left
(and clearing the search field), never Escape.

Validate with `bin/monarch-menu --check` (dangling targets, unknown providers,
orphaned parents, childless submenus) and `bash test/monarch-menu-test.sh`, which
covers the data layer and the payloads the panel consumes. `--resolve <route>`
and `--rows <id>` print what a level resolves to without opening a window.

## Theming

Theming is delegated to Noctalia. Noctalia is the source of truth for colors, dark/light, app templates, wallpaper, and the shell. Monarch's home-grown theme engine (curated theme set, `default/themed/*.tpl`, per-theme `colors.toml`, `monarch-theme-set` and friends) has been removed.

- Colors: Monarch ships `Monarch` plus the 22 Omarchy Quattro palettes, all under `config/noctalia/palettes/` and selected by `[theme] source = "custom"` + `custom_palette = "<Name>"` (default `Monarch`). Each carries the same block under both `dark` and `light` — these themes have one appearance, and Noctalia rejects a custom palette whose active-mode block is missing. Noctalia's ten built-in schemes remain selectable in its picker and are untouched; they ship no palette JSON, so the colour-derived parts of `monarch-theme-apply` no-op for them.
- Dark/light: Noctalia's global toggle (`[theme] mode`, or `noctalia msg theme-mode-toggle`). Nothing in Monarch flips it.
- App theming: prefer catalog ids. `[theme.templates] builtin_ids` covers alacritty, kitty, foot, ghostty, btop, helix, niri and starship; `community_ids` covers neovim, obsidian, zed and vscode. The `enable_builtin_templates` / `enable_community_templates` switches are master toggles only — **an id absent from the arrays is never rendered however true they are.** A template whose client is not installed is skipped silently, so listing them all is safe.
- Obsidian vaults: `monarch-obsidian-theme.path` watches Obsidian's vault registry and reapplies the community template when it changes. The oneshot verifies both the generated snippet and its activation before succeeding; no daemon or polling loop is added.
- User templates: Noctalia accepts `[theme.templates.user.<id>]` in any user `*.toml` overlay. Use static `input_path` and `output_path` for data-only templates; `pre_hook`, `post_hook` and `output_path_dynamic` execute trusted local code. A user entry is applied after catalog templates but does not shadow one by id, so remove the replaced id from `builtin_ids` or `community_ids` first. Keep remotely installed theme bundles separate and code-free. Herdr uses a user template because its `terminal` theme maps the accent to ANSI blue instead of the active Material primary. SDDM remains outside the catalog; `monarch-sddm-apply` renders its `theme.conf` and logo from `monarch-theme-colors`.
- Residual layer: `bin/monarch-theme-apply` (`monarch theme apply`) is wired to Noctalia's `[hooks] colors_changed`. It re-applies what Noctalia can't reach — wallpaper folder, keyboard RGB (asusctl/qmk_hid), and Chromium policy color — reading the active scheme via `noctalia msg color-scheme-get` / `theme-mode-get`. SDDM and Plymouth are selected together through the interactive Unlock gallery because applying Plymouth rebuilds the initramfs. The residual hook never writes the theme mode or either unlock screen.
- Wallpaper caveat: v5 has no IPC to change the wallpaper *directory* (only `wallpaper-set/get/next/previous/random`), so the per-scheme folder repointing v4 did is gone. `[wallpaper] directory` is pinned to Monarch's folder in `config.toml`.

## Visual Changes

When making visual changes, such as Noctalia bar/widget tweaks or desktop appearance, always take and analyze a screenshot after applying the change to verify the result. Use `monarch capture screenshot fullscreen save` for fullscreen screenshots.

## Refresh Pattern

To copy a default config to user config with automatic backup:

```bash
monarch-refresh-config noctalia/config.toml
```

This copies `/usr/share/monarch/config/noctalia/config.toml` to `~/.config/noctalia/config.toml`.

For the Niri compositor specifically, prefer `monarch-refresh-niri` — it rebuilds `~/.config/niri/config.kdl` by concatenating the Monarch default, the current theme overlay, and the user override (`~/.config/niri/user.kdl`), then validates and reloads.

## Reconciliation

The `unmount-fuse` system-sleep hook is owned by the `monarch` package at `/usr/lib/systemd/system-sleep/unmount-fuse`; package upgrades replace it directly. The existing legacy-runtime bootstrap adopts the old unowned hook via its constrained overwrite list. Do not add a reconciliation copy or a timestamped migration for this packaged path. Before sleep the hook lazy-unmounts GVFS; after sleep it submits one transient system timer per validated non-root user runtime bus. The five-second delay and nonblocking submission let the sleep hook return before `user.slice` thaws. The timer runs the fixed systemctl executable as that UID with a clean runtime/bus environment, no new privileges and a 30-second service limit. Submission and unmount failures are diagnosed and reflected in the hook status; later restart failures remain in the transient service's journal. Unsafe runtime directories or buses are skipped with a failure status, absent sessions are a no-op, and invalid UID names are ignored with a diagnostic.

`monarch-reconcile` converges supported installations onto the current state
after packages are updated. Do not add timestamped migrations. Put privileged,
idempotent ownership in `install/reconcile/system.sh` and user/session ownership
in `install/reconcile/user.sh`. A schema transition may add
`system-after-user.sh` when destructive system cleanup must wait until its user
replacement exists.

Reconcilers must detect the state they own, tolerate repeated execution and
stop before destructive cleanup if their replacement is unavailable. Remove a
legacy branch once its source state falls outside the supported upgrade window.
Use `$MONARCH_PATH` for the packaged runtime and `$MONARCH_SOURCE_ROOT` only when
the checkout that bootstrapped the transition matters. Privileged payloads may
pin `/usr/share/monarch` when accepting `$MONARCH_PATH` would let user-owned code
cross a root boundary.

T2 support packages come from the signed CachyOS repository. Hardware setup no longer adds the legacy `[arch-mact2]` repository; system reconciliation removes only the exact stanza Monarch previously appended to `/etc/pacman.conf`. It first checks CachyOS's effective package-signature policy and the three package entries in the local Pacman database. A customized stanza or missing signed replacement stops reconciliation for administrator review. The root-owned helper uses the packaged runtime and checks for concurrent edits before atomically replacing the config. Neither path replaces the CachyOS kernel.

`~/.local/state/monarch/schema` records one installation schema, not individual
changes. Bump it only for an architectural transition that needs a distinct
upgrade path, keep `CURRENT_SCHEMA` and `MIN_SUPPORTED_SCHEMA` explicit in
`monarch-reconcile`, and write the new value only after deferred work completes.
An unversioned legacy install must prove the documented floor marker before it
is treated as the minimum supported schema.

### Hibernation resume configuration

`install/reconcile/hibernation-resume.sh` owns the exact historical resume-only append lines emitted by `monarch-hibernation-setup`, provided `monarch_resume.conf` contains only the resume hook. It uses the filesystem UUID of the mounted swapfile for unencrypted storage and preserves `/dev/mapper/` names. It repairs matching generated copies in `/etc/default/limine` as well as the drop-in, without evaluating either file as shell code or replacing administrator command lines. Missing filesystem UUIDs fail closed rather than restoring volatile kernel device names.

Before publishing changed boot settings, the root-only payload atomically records and synchronizes `/var/lib/monarch/hibernation-resume-rebuild`. Reconciliation and repeated setup retry the rebuild while this marker exists, including after partial publication, rebuild failure or interruption. `--no-rebuild` defers work but deliberately retains the marker; an external installer rebuild alone does not acknowledge completion. The marker is removed only after Limine exits successfully, its output contains no per-kernel mkinitcpio failure, and the boot tree can be read successfully. This validates the rebuild protocol, not an actual boot or hibernation cycle. Customized resume files encountered while a rebuild is pending stop reconciliation for administrator review.

Setup, removal and reconciliation share the root-owned `hibernation-resume.lock`. Public setup/removal re-execute only their installed, fixed command as root and hold the lock through confirmation and all swap/configuration operations. Setup passes its inherited descriptor to the resume payload, which validates the descriptor against the trusted lock inode instead of acquiring a second lock. The reconciler reads its pending state only after acquiring the lock. Removal checks for any pending marker under that same lock before either declaring hibernation absent or prompting/removing anything; pending work fails with instructions to finish setup/reconstruction first. Cancelling removal releases the lock without changing swap or boot configuration.

Removal records a separate durable `/var/lib/monarch/hibernation-remove-rebuild` intention before changing swap or configuration. A rerun resumes even after the hook was deleted, and only acknowledges success after the rebuild and boot-tree validation. While removal is pending, setup/reconciliation stop rather than recreating swap or resume settings. Only exact generated resume-only append lines are removed from Limine; mixed administrator command lines remain. Customized drop-ins/hooks and unsafe file paths stop removal before destructive work. Rebuild errors, skipped kernels and signals retain the intention for an explicit retry.

Removal stops on the first failed swapoff or cleanup operation. A failed rebuild, including Limine reporting a skipped kernel with exit status zero, returns failure without printing completion; this does not make the historical removal sequence transactional.

## Factory reset recovery

`monarch-system-factory-reset` serializes attempts with a root-owned `/run` lock. It keeps the ESP mounted outside the prepared root, saves `limine.conf`, `EFI/Linux`, `EFI/limine` and `EFI/BOOT` in a private temporary directory, and arms restoration only after that backup succeeds. Preparation must verify at least one Monarch UKI in the new identity's entry; missing or stale foreign images do not block it. The existing menu preamble and foreign top-level blocks retain their positions. Only an unambiguous old identity using exclusively the Monarch UKI namespace is handed to the new identity; duplicate owned top-level entries stop preparation.

Before activation, failure or HUP/INT/TERM restores boot files and revokes only the temporary LUKS slot identified by its generated passphrase, with automatic tokens excluded from passphrase tests. Failure to restore files or revoke the slot retains the staged root and reports recovery material. A failed second root rename attempts to restore the original root to `@`; if that fails too, both recoverable roots are retained. After the new root reaches `@`, cleanup must not restore the old kernel or revoke its temporary key, including a signal immediately after the rename. Identity directories still referenced by retained entries are not removed.

Cleanup only removes this attempt's staged root and owned mounts. A retained staging root or mount blocks a new attempt rather than being erased automatically; resolve the earlier attempt from a trusted recovery environment first. These guarantees cover handled failures and catchable signals, not power loss or SIGKILL. Durable, automatic reset recovery remains separate from the [provisioning](provisioning-luks-rekey.md) and [manual password-change](drive-password.md) journals.

Reset prevalidates and stages the current owner executable, setup form and rekey helper from the installed runtime. It removes only the cloned provisioning journal and `.luks-rekey.*` temporaries before staging a new key, on both encrypted and unencrypted resets; live journals are preserved. A symlink in the cloned provisioning directory or its ancestors stops cleanup. Hibernation recreation also stages the current setup command, root-file/as-root/shared-lock helpers, resume payload and keyboard-backlight asset together, so old factories cannot run a new command without its dependencies.

Reset, provisioning rekey and manual rekey cooperate through `/run/monarch-drive-password.lock`, acquired before inspecting disk-transition state and held through their mutations and cleanup. A pending manual journal for the same UUID blocks reset/provisioning, while unfinished first-boot provisioning blocks manual changes/reset. Completed provisioning journals do not prohibit later manual recovery keys. Independent administrator tools that ignore this lock are outside this serialization guarantee; no recovery slot is removed by the manual flow.

## Upstream Sync

Monarch is a fork of [Omarchy](https://github.com/basecamp/omarchy) and tracks upstream releases via the `omarchy` git remote. The sync renames `omarchy*` → `monarch*` (binaries, paths, `# omarchy:` metadata directives, env vars like `OMARCHY_PATH`).

Preserve the choices in [Monarch product decisions](product-decisions.md) when adopting upstream features.

Some `omarchy` references are intentional and must be preserved:

- AUR package names that still encode the upstream name

When Monarch diverges from upstream, mark it clearly:

- `bin/monarch-branch-set` only supports `main|dev` (no `rc` channel)
- `test/monarch-cli-test.sh` may need assertion adjustments to match Monarch divergences after a sync
- Some upstream commands (cliamp, etc.) are intentionally not shipped — skip their reconciliation logic
- **Compositor: Monarch replaces Hyprland with Niri.** Hyprland-the-compositor and its tightly-coupled daemons (`hypridle`, `hyprsunset`, `xdg-desktop-portal-hyprland`) are dropped in favour of `niri`, `wlsunset`, and `xdg-desktop-portal-gnome`; no Hyprland package remains. `hyprpicker` was the last one and left the set when 0.4.8 dropped `wlr-screencopy` for `ext-image-copy-capture-v1`, which niri does not implement: the color picker is `monarch-capture-color` (grim + slurp) and the screenshot editor path takes its screen freeze from Tensaku's own capture overlay. Configs live under `config/niri/`, `default/niri/`. Night light is owned by Noctalia (`noctalia msg nightlight-toggle` / `[nightlight]`), which spawns `wlsunset` itself, so Monarch ships no wlsunset config. Idle (screensaver / lock / DPMS) is owned by Noctalia's `[idle.behavior.<name>]` blocks in `config.toml`; lid-close lock is a niri `switch-events` block (`default/niri/power.kdl`). During upstream syncs, drop any new Hyprland compositor configs that come from Omarchy and keep their Niri equivalents.
- **Desktop shell: Noctalia v5 replaces waybar + walker + mako + hyprlock + swayosd + swaybg.** v5 is a native C++ rewrite with **no Qt and no Quickshell** — v4 (`noctalia-shell` + `qs -c`) is frozen upstream and gone from Monarch. The `noctalia` daemon (`noctalia -d`, package `noctalia` from Arch `extra`) provides the bar, launcher, notifications, control center, lock screen, OSDs and wallpaper management. Driven via `noctalia msg <command> [args]` over a Unix socket — flat verbs, not v4's `<target> <function>`; see `default/agents/skills/monarch/SKILL.md` for the command reference. User config lives at `~/.config/noctalia/*.toml`. Monarch's menus and pickers use native Noctalia panels. During upstream syncs, drop any waybar/walker/mako/hyprlock/swayosd configs that come from Omarchy and surface their equivalents through Noctalia instead.
- **Plugins are Luau, not QML.** v5 has no `CustomButton`; a bar entry that runs a command and renders its output is a plugin under `default/noctalia/plugins/`, referenced in the lanes as `<author>/<plugin>:<entry>`. A plugin declares any of **five** entry kinds — `[[widget]]` (bar), `[[panel]]`, `[[launcher_provider]]`, `[[desktop_widget]]`, `[[shortcut]]` — and may declare several in one manifest; bar widgets are simply the only kind Monarch uses today, not the API's ceiling. The authoritative surface is `noctalia.d.luau` at the root of `github.com/noctalia-dev/official-plugins` (declares `noctalia.*`, `barWidget.*`, `panel.*`, `launcher.*`, `desktopWidget.*`, `shortcut.*`, the `ui.*` node set and every entry-point callback); `noctalia plugins lint` checks a manifest offline. Plugin ids are namespaced, so a plugin **cannot override a built-in widget** — you remove the built-in from the lane and put yours in its place. Built-in widgets are tuned instead through top-level `[widget.<id>]` sections. Two traps: `plugin_api` must be **≥ 22** for relative `require()`, whose path must include the `.luau` extension; and the shell runs without Monarch's `bin/` on `PATH`, so every command a plugin launches needs an absolute path.
- **Theming: delegated to Noctalia.** Monarch's home-grown theme engine is removed (no `default/themed/*.tpl`, per-theme `colors.toml`, `monarch-theme-set`/`-list`/`-current`/`-bg-*`, or `theme-set` hook). Monarch ships its palette and the Quattro palette set under `config/noctalia/palettes/`; colors, dark/light, app templates and wallpaper are owned by Noctalia. The residual `monarch-theme-apply` (`monarch theme apply`) is wired to `[hooks] colors_changed` for the system layer Noctalia cannot reach: wallpaper folders, keyboard RGB, Chromium policy color, and SDDM. Plymouth stays manual because applying it rebuilds the initramfs. See the **Theming** section above. During upstream syncs, do not reintroduce Omarchy's theme scripts/templates; route theming through Noctalia.

After a sync, run `bash test/monarch-cli-test.sh` and `bin/monarch commands --check` to validate metadata and routes.
