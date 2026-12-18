{ config, inputs, lib, pkgs, ... }:

let
    isDarwin = pkgs.stdenv.hostPlatform.isDarwin;

    herdr = pkgs.callPackage ../../packages/herdr { };

    # Network installers for CLIs that update themselves; see lib/hm-bootstrap.nix.
    bootstrap = import ../../lib/hm-bootstrap.nix { inherit lib pkgs; };

    codexPython = pkgs.python3.withPackages (ps: [ ps.tomlkit ]);

    # npx through full Node: the nixpkgs npx shebang points to nodejs-slim
    # (missing /lib), which crashes npm's globalDir lookup with ENOENT.
    npx = "${pkgs.nodejs_24}/bin/node ${pkgs.nodejs_24}/lib/node_modules/npm/bin/npx-cli.js";
in {
    imports = [ inputs.ouija.homeManagerModules.default ./atuin.nix ];

    # Yes/no, choice, and score questions against the System One decision
    # server on dgx, reached by its Tailscale MagicDNS name. Port 8083 is the
    # replacement for karpo (:18440); it serves /health, not /healthz, so
    # `ouija config --check` reports it unreachable until ouija learns /health.
    programs.ouija = {
        enable = true;
        settings.url = "http://dgx:8083";
    };

    # Defaults only: the Home Manager NixOS/nix-darwin modules set these from
    # the system user, and the macOS work profile is not named "ryan".
    home.username = lib.mkDefault "ryan";
    home.homeDirectory = lib.mkDefault "/home/ryan";

    # Native claude install lives in ~/.local/bin; ensure it's on PATH and beats
    # any stale wrappers from /etc/profiles.
    home.sessionPath = [ "$HOME/.local/bin" ];

    # Bootstrap claude-code into ~/.local/bin on first rebuild (or any rebuild
    # where the binary is missing). Subsequent rebuilds are silent no-ops.
    # Claude's own self-updater handles all upgrades after this.
    home.activation.claudeCodeBootstrap = bootstrap "claude" { } ''
        ${npx} --yes @anthropic-ai/claude-code@latest install latest
    '';

    # `pi update` handles later upgrades outside the Nix store.
    home.activation.piBootstrap = lib.mkIf (!isDarwin) (bootstrap "pi" { } ''
        ${pkgs.nodejs_24}/bin/node \
            ${pkgs.nodejs_24}/lib/node_modules/npm/bin/npm-cli.js \
            install -g --prefix "$HOME/.local" --ignore-scripts \
            @earendil-works/pi-coding-agent
    '');

    # Hide the managed shell so Grok does not try to edit Home Manager's .zshrc.
    # `grok update` handles later upgrades outside the Nix store.
    home.activation.grokBootstrap = lib.mkIf (!isDarwin) (bootstrap "grok" { } ''
        installer="$(${pkgs.coreutils}/bin/mktemp)"
        trap 'rm -f "$installer"' EXIT
        ${pkgs.curl}/bin/curl -fsSL --connect-timeout 10 --max-time 60 \
            https://x.ai/cli/install.sh \
            -o "$installer"
        ${pkgs.coreutils}/bin/env \
            SHELL=/bin/false \
            PATH=${lib.makeBinPath [ pkgs.bash pkgs.coreutils pkgs.curl pkgs.gawk pkgs.gnugrep pkgs.gnused ]} \
            ${pkgs.bash}/bin/bash "$installer"
    '');

    # `grok update` relinks ~/.grok/bin, not GROK_BIN_DIR. Point ~/.local/bin
    # at those links so updates take effect; this also repairs installs that
    # linked ~/.local/bin straight to the first downloaded binary.
    home.activation.grokLinks = lib.mkIf (!isDarwin) (lib.hm.dag.entryAfter [ "grokBootstrap" ] ''
        for bin in grok agent; do
            if [ -e "$HOME/.grok/bin/$bin" ]; then
                run ${pkgs.coreutils}/bin/ln -sfn "$HOME/.grok/bin/$bin" "$HOME/.local/bin/$bin"
            fi
        done
    '');

    home.packages = with pkgs; [
        awscli2
        cliamp
        fd
        gh
        google-cloud-sdk
        nodejs_24
        pay-respects
        ripgrep
        terraform
        tmux
        # AI CLIs via npx; their versions are not fixed by flake.lock.
        (pkgs.writeShellScriptBin "codex" ''
          exec ${npx} @openai/codex@latest "$@"
        '')
        (pkgs.writeShellScriptBin "gemini" ''
          exec ${npx} @google/gemini-cli@latest "$@"
        '')
        herdr
    ] ++ lib.optionals (!isDarwin) [
        sshfs
    ];

    home.file = {
        # Lets ad-hoc nix-shell / nix repl on the legacy channel use unfree packages.
        ".config/nixpkgs/config.nix".source = ./configs/config.nix;
        ".config/tmux/tmux.conf".source = ./configs/tmux.conf;
        ".pi/agent/extensions/italic-yellow.ts".source = ./configs/pi/extensions/italic-yellow.ts;
        ".claude/statusline.sh".source = ./configs/claude/statusline.sh;
    };

    # Codex edits both files. Keep writable copies and merge each default
    # separately so local changes survive rebuilds. See docs/codex.md.
    home.activation.codexDefaults = lib.hm.dag.entryAfter [ "linkGeneration" ] ''
        run ${codexPython}/bin/python3 ${./codex-defaults.py} ${./configs/codex}
    '';

    # Claude Code rewrites settings.json itself, so merge only the statusLine
    # key instead of linking a read-only file from the store.
    home.activation.claudeStatusLine = lib.hm.dag.entryAfter [ "linkGeneration" ] ''
        settings="$HOME/.claude/settings.json"
        statusLine='{"type":"command","command":"cat | bash ~/.claude/statusline.sh"}'
        run mkdir -p "$HOME/.claude"
        [ -s "$settings" ] || run sh -c 'echo "{}" > "$1"' _ "$settings"
        if ! ${pkgs.jq}/bin/jq -e --argjson s "$statusLine" '.statusLine == $s' "$settings" >/dev/null 2>&1; then
            tmp="$(${pkgs.coreutils}/bin/mktemp)"
            if ${pkgs.jq}/bin/jq --argjson s "$statusLine" '.statusLine = $s' "$settings" > "$tmp"; then
                run mv "$tmp" "$settings"
            else
                rm -f "$tmp"
                printf '%s\n' "Warning: could not merge statusLine into $settings (invalid JSON?)" >&2
            fi
        fi
    '';

    # Identity (user.name/email) is per profile: users/ryan/default.nix for
    # personal hosts; ~/.gitconfig on work hosts (see docs/wsl.md).
    programs.git = {
        enable = true;
        lfs.enable = true;
        settings.core.editor = "vim";
    };
}
