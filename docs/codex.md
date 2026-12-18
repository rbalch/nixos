# Codex CLI defaults

Home Manager seeds two writable files under `~/.codex` on profiles that
import `users/ryan/cli.nix`. Edit them in Codex or with a text editor.

- In `config.toml`, the repo supplies only `theme`, `status_line`, and
  `notifications` under `[tui]`. The default list covers questions, plan
  prompts, and approval requests. The wrapper runs no turn-complete hook.
- `themes/mocha-context-green.tmTheme` holds the custom colors.

On each rebuild, Home Manager fills missing keys and files. It updates each
existing key only if its value still matches the previous shared default.
It checks the theme as a whole. A local edit to one key leaves the other
keys free to update. To accept the latest default, remove just that key or
move the theme aside and rebuild.

The helper records only the three repo values and the repo theme's SHA-256
in `~/.local/state/nixos/codex-defaults.json`. Without this file it keeps
every existing value. If it warns about a failed sync, check the local TOML,
the state file, and whether either target is a symlink. Fix the problem and
rebuild. Start a new Codex session to load changes.

## Share a local edit

1. From `~/code/nixos`, edit the matching keys in
   `users/ryan/configs/codex/tui.toml`. Copy only the values you want to
   share. Keep the full config, credentials, and project settings local.
2. If you changed the colors, copy just the theme.

   ```sh
   cp ~/.codex/themes/mocha-context-green.tmTheme users/ryan/configs/codex/
   ```

3. Review `git diff -- users/ryan/configs/codex`, run the tests below,
   then commit and push the changes. Pull on the other hosts and run
   `make rebuild` on each NixOS host. Local edits still take precedence.

## Test the built files

Run from the repo root. The tests run the Codex activation step in temporary
homes and check the wrapper. They leave the live profile alone.

```sh
generation=$(nix build --no-link --print-out-paths \
  '.#nixosConfigurations.cortex.config.home-manager.users.ryan.home.activationPackage')
python3 tests/codex-defaults.py "$generation" -v
```
