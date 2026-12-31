{ config, osConfig, inputs, lib, pkgs, hostName, ... }:

let
    hypr-persist = import ../../packages/hypr-persist {
        inherit pkgs;
        src = inputs.hypr-persist;
    };
    claude-desktop = import ../../packages/claude-desktop {
        inherit pkgs;
        packageIndex = inputs.claude-desktop-repo;
    };
    # appimage-run's custom entry point does not forward arguments. Pass them
    # as Bash-quoted words, then clear APPIMAGE so Grok leaves desktop setup
    # to Home Manager and removes its old direct-AppImage menu entry.
    grok-bot-entry = pkgs.writeShellScript "grok-bot-entry" ''
        eval "set -- $GROK_BOT_ARGS"
        unset APPIMAGE GROK_BOT_ARGS APPIMAGE_DEBUG_EXEC
        exec "$APPDIR/grok-bot" "$@"
    '';
    # Keep the official app writable under ~/.local; appimage-run supplies
    # its Linux runtime on NixOS. The script also handles verified updates.
    grok-bot = pkgs.writeShellScriptBin "grok-bot" ''
        export PATH=${lib.makeBinPath [ pkgs.coreutils pkgs.curl pkgs.jq pkgs.util-linux pkgs.appimage-run ]}:"$PATH"
        export APPIMAGE_DEBUG_EXEC=${grok-bot-entry}
        ${builtins.readFile ./configs/grok-bot.sh}
    '';
    # Text-to-speech client for the Kokoro server (hosts/common/optional/kokoro.nix).
    # Hyper+Backspace reads the selection. Installed wherever the host imports
    # that module, along with speak-watch and the let-me-know skill.
    hasKokoro = osConfig.virtualisation.oci-containers.containers ? kokoro;
    speak = pkgs.writeShellApplication {
        name = "speak";
        runtimeInputs = [ pkgs.curl pkgs.jq pkgs.pipewire pkgs.wl-clipboard pkgs.libnotify pkgs.procps pkgs.sox ];
        text = builtins.readFile ./configs/speak.sh;
    };
in {
    # Records when the primary selection and the clipboard last changed, so
    # `speak` reads whichever is newer. In Ghostty, herdr or Ghostty may own a
    # drag, so either one can hold the fresh text.
    systemd.user.services.speak-watch = lib.mkIf hasKokoro {
        Unit = {
            Description = "Track selection and clipboard changes for speak";
            PartOf = [ "graphical-session.target" ];
            After = [ "graphical-session.target" ];
        };
        Service = {
            ExecStart = "${speak}/bin/speak --watch";
            Restart = "on-failure";
            RestartSec = 2;
        };
        Install.WantedBy = [ "graphical-session.target" ];
    };

    home.stateVersion = "25.11";

    xdg.desktopEntries.grok-bot = lib.mkIf (lib.elem hostName [ "cortex" "nix1" ]) {
        name = "Grok Bot";
        comment = "Work with Grok agents on their cloud computer";
        exec = "${grok-bot}/bin/grok-bot %U";
        terminal = false;
        categories = [ "Development" ];
        mimeType = [ "x-scheme-handler/grokbot" "x-scheme-handler/sand" ];
        settings.StartupWMClass = "grok-bot";
    };

    imports = [
        ./cli.nix
        ./ghostty.nix
        ./nvim.nix
        ./ssh.nix
        ./vscode.nix
        ./waybar.nix
        ./wayle.nix
        ./zsh.nix
    ];

    # Keep one systemd-owned Hypridle process. The settings stay in the raw
    # config file below so its Hyprland Lua dispatch calls remain unchanged.
    services.hypridle.enable = true;
    systemd.user.services.hypridle.Unit.X-Restart-Triggers = [
        "${./configs/hypr/hypridle.conf}"
    ];

    home.packages = with pkgs; [
        pulseaudio # pactl: inspect and switch PipeWire/PulseAudio outputs
        code-cursor
        font-manager
        google-chrome
        google-cursor
        hyprlock
        hypr-persist
        nwg-look
        slack
        zoom-us
        nautilus
        cosmic-files
        udiskie
        wofi
        obsidian
        warp-terminal
        vlc
        grim
        slurp
        wl-clipboard
    ]
    # Wayle owns awww on Cortex. Keep the direct package for hosts that still
    # use the Waybar + Hyprland startup path.
    ++ lib.optionals (hostName != "cortex") [
        pkgs.awww
    ]
        # Handy: offline speech-to-text (Whisper/Parakeet), Wispr-Flow-style dictation.
        # Its GPU accel is Vulkan (works on NVIDIA w/o CUDA), but it links onnxruntime,
        # which the global `nixpkgs.config.cudaSupport = true` would otherwise rebuild
        # with the CUDA EP from source (huge, OOM-prone). Force it to CPU — Whisper
        # still runs on GPU via Vulkan, Parakeet is CPU-optimized anyway.
        # Scoped off brain-dongle: headless GPU server, never dictated to — skips its
        # ~1.4GB webkit+onnxruntime closure (and the from-source onnx build) there.
    ++ lib.optionals (hostName != "brain-dongle") [
        ((handy.override { onnxruntime = onnxruntime.override { cudaSupport = false; }; }).overrideAttrs (old: {
            # Handy 0.9.6 defaults to reasoning_effort=none for custom endpoints,
            # but the DGX vLLM gpt-oss server accepts only low, medium, or high.
            patches = (old.patches or [ ]) ++ [ ./patches/handy-vllm-reasoning-effort.patch ];
        }))
        wtype       # Wayland "type" tool — Handy's injection backend on wlroots
        pkgs.v4l-utils
        zed-editor
    ]
    # Official Linux .deb, wrapped for NixOS with Wayland and GNOME Keyring.
    # hostName is nix1 even though that host's config directory is x1.
    ++ lib.optionals (lib.elem hostName [ "cortex" "nix1" ]) [
        claude-desktop
        grok-bot
    ]
    ++ lib.optionals hasKokoro [ speak ]
    ++ [
        (pkgs.writeShellScriptBin "docker-stop" ''
            #!/bin/bash
            docker stop $(docker ps -q)
        '')

        (pkgs.writeShellScriptBin "copy-to-bd-movie" ''
          #!/usr/bin/env bash
          set -euo pipefail

          src="''${1:?usage: copy-to-bd-movie <file>}"

          host="bd"
          dest_dir="~/other/movies"
          dest_path="''${dest_dir}/$(basename "$src")"

          ssh -o BatchMode=yes "$host" "mkdir -p $dest_dir" >/dev/null 2>&1 || {
            echo "Failed to reach $host or create $dest_dir"
            exit 1
          }

          rsync -a --partial --append-verify --info=progress2 \
            "$src" "''${host}:''${dest_path}"
        '')
    ] ++ lib.optionals (hostName == "cortex") [
        # Plex desktop client. It direct-plays MPEG-2/AC3 that Plex Web must
        # transcode; a paused browser tab stops pinging and the server kills
        # that transcode, leaving playback stuck when resumed.
        # extraEnv is exported after the run script unsets QT_QPA_PLATFORM, so
        # these survive; a wrapper around the FHS env would lose that one.
        (pkgs.plex-desktop.override {
            extraEnv = {
                # The FHS sandbox replaces /etc and omits /etc/egl, so NVIDIA's
                # EGL finds no platform and Qt falls back to Mesa llvmpipe:
                # software rendering stutters, shows macroblock grids, or plays
                # audio over a black frame. Use the copy under /run/opengl-driver.
                __EGL_EXTERNAL_PLATFORM_CONFIG_DIRS = "/run/opengl-driver/share/egl/egl_external_platform.d";
                # On NVIDIA, bundled Qt 6.2 shows a black window on native
                # Wayland, and QtWebEngine fails with EGL_BAD_CONTEXT.
                # XWayland with NVIDIA GLX renders the UI and video correctly.
                # The bundle ignores DISABLE_WAYLAND.
                QT_QPA_PLATFORM = "xcb";
                # GoogleDot ships 28 and 32 but not the session's 30, and at 30
                # the dot renders about twice as large. 28 matches `hyprctl setcursor`.
                XCURSOR_SIZE = "28";
                # Qt 6.2's xcb backend dlopens libXcursor for themed cursors.
                # The bundle and FHS env lack it, so Qt falls back to X core
                # cursors (the hand) instead of GoogleDot. Plex.sh appends this.
                LD_LIBRARY_PATH = "${pkgs.libxcursor}/lib";
            };
        })
        # orca-slicer on the native Wayland backend. Forcing GDK_BACKEND=x11 was a
        # 2.3.x workaround for a blank wxGLCanvas, but 2.4.2 ships wxWidgets 3.3.2
        # (wxGLCanvasEGL), and on XWayland the forced GLX path makes NVIDIA raise an
        # X error inside MakeCurrent whenever the GL context is re-made after a
        # background job finishes — slice-complete and send-to-printer both abort,
        # since GDK escalates unhandled X errors to a fatal g_error.
        # symlinkJoin avoids re-triggering the (very long) orca-slicer compile.
        # Cortex-only: the other hosts are headless (brain-dongle) or GPU-less.
        (pkgs.symlinkJoin {
            name = "orca-slicer-${pkgs.orca-slicer.version}";
            paths = [ pkgs.orca-slicer ];
            nativeBuildInputs = [ pkgs.makeWrapper ];
            postBuild = ''
                wrapProgram $out/bin/orca-slicer \
                    --set-default __GL_THREADED_OPTIMIZATIONS 0
            '';
        })
    ];

    home.file = {
        # Claude Code skill: "let me know" requests end with a spoken summary via speak.
        ".claude/skills/let-me-know/SKILL.md" = lib.mkIf hasKokoro {
            source = configs/claude/skills/let-me-know/SKILL.md;
        };
        # Hyprland 0.56 prefers Lua at startup. Keep the legacy file during the
        # move so sessions that started with the old parser can still reload.
        # On Cortex with NVIDIA 620.85.02, backward drags missed the last
        # letter. Software cursors fixed it. Retest after the next upgrade (TODO.md).
        ".config/hypr/hyprland.lua".text = builtins.readFile ./configs/hyprland.lua
            # On the ThinkPad, center the master only once a stack exists.
            + lib.optionalString (hostName == "nix1") ''
                hl.config({ master = { slave_count_for_center_master = 1 } })
            ''
            + lib.optionalString (hostName == "cortex") ''
                hl.config({ cursor = { no_hardware_cursors = 1 } })
            '';
        ".config/hypr/hyprland.conf".text = builtins.readFile ./configs/hyprland.conf
            + lib.optionalString (hostName == "nix1") ''
                master {
                    slave_count_for_center_master = 1
                }
            ''
            + lib.optionalString (hostName == "cortex") ''
                cursor {
                    no_hardware_cursors = 1
                }
            '';
        ".pi/agent/models.json".source = configs/pi/models.json;
        "Pictures/backgrounds/earth.jpg".source = backgrounds/earth.jpg;
        # JWST Tarantula Nebula. The 32:9 strip is cropped for Cortex, where
        # the centered master hides the middle half; other hosts use 16:9.
        "Pictures/backgrounds/tarantula-nebula-32x9.jpg".source = backgrounds/tarantula-nebula-32x9.jpg;
        "Pictures/backgrounds/tarantula-nebula-16x9.jpg".source = backgrounds/tarantula-nebula-16x9.jpg;
        ".config/hypr/hypridle.conf".source = configs/hypr/hypridle.conf;
        ".config/hypr/hyprlock.conf".source = configs/hypr/hyprlock.conf;
        # Centered master is not handled by hypr-persist's layout restore.
        # Workspaces and floating geometry still restore.
        ".config/hypr/hypr-persist.toml".text = ''
            [general]
            restore_layout = false
        '';
        ".config/hypr/start-session.sh" = {
            executable = true;
            text = ''
                #!${pkgs.runtimeShell}
                # A fresh install has no saved session. Start the usual apps
                # once; after that the daemon restores the saved windows.
                if [ ! -s "$HOME/.local/share/hypr-persist/sessions/last.toml" ]; then
                    if [ "''${1:-}" = lua ]; then
                        hyprctl dispatch 'hl.dsp.exec_cmd("code", { workspace = "1 silent" })'
                        hyprctl dispatch 'hl.dsp.exec_cmd("google-chrome-stable", { workspace = "1 silent" })'
                    else
                        hyprctl dispatch exec '[workspace 1 silent] code'
                        hyprctl dispatch exec '[workspace 1 silent] google-chrome-stable'
                    fi
                fi
                exec ${hypr-persist}/bin/hypr-persist
            '';
        };
        ".config/hypr/snap.sh" = { source = configs/hypr/snap.sh; executable = true; };
        ".config/hypr/power-menu.sh" = { source = configs/hypr/power-menu.sh; executable = true; };
        ".config/hypr/lock-menu.sh" = { source = configs/hypr/lock-menu.sh; executable = true; };
        ".config/hypr/keybindings-menu.sh" = { source = configs/hypr/keybindings-menu.sh; executable = true; };
        ".config/hypr/portal-resize.sh" = { source = configs/hypr/portal-resize.sh; executable = true; };
        # Cortex lets Wayle own awww. Other hosts still start the same static
        # wallpaper from Hyprland until they move from Waybar.
        ".config/hypr/start-wallpaper.sh" = {
            executable = true;
            text = if hostName == "cortex" then ''
                #!/bin/sh
                exit 0
            '' else ''
                #!/bin/sh
                ${pkgs.awww}/bin/awww-daemon &
                sleep 1
                exec ${pkgs.awww}/bin/awww img /home/ryan/Pictures/backgrounds/tarantula-nebula-16x9.jpg
            '';
        };
        # Wayle has its own Bluetooth control on Cortex. Keep Blueman's tray
        # applet for the hosts that still use Waybar.
        ".config/hypr/start-blueman-applet.sh" = {
            executable = true;
            text = if hostName == "cortex" then ''
                #!/bin/sh
                exit 0
            '' else ''
                #!/bin/sh
                exec blueman-applet
            '';
        };
        ".config/Cursor/User/keybindings.json".source = configs/cursor/keybindings.json;
        ".config/zed/keymap.json".source = configs/zed/keymap.json;
        # Chrome opens the screencast portal TWICE per share: once for its own
        # source picker, then again for the real stream. Without a restore token
        # the second request logs "restore data invalid / missing, prompting" and
        # re-opens the xdph picker, so you must reselect the source mid-share.
        # Granting tokens by default lets the second request restore silently.
        ".config/hypr/xdph.conf".text = ''
            screencopy {
                allow_token_by_default = true
            }
        '';
        # Chrome's Auto Dark Mode has no user-facing per-site exception list.
        # This unpacked, CSS-only extension opts Google Docs/Slides out before
        # their page is rendered; load it once from chrome://extensions.
        ".config/chrome-extensions/google-docs-light".source = configs/chrome-extensions/google-docs-light;
        ".local/share/applications/figma-linux.desktop".text = ''
            [Desktop Entry]
            Name=Figma Linux
            Exec=env NIXOS_OZONE_WL="" GTK_THEME=Adwaita:dark figma-linux --ozone-platform=x11 --force-dark-mode %U
            Icon=figma-linux
            Comment=Unofficial Figma desktop application for Linux
            Terminal=false
            Type=Application
            MimeType=x-scheme-handler/figma;
        '';
        # vscode wayland font fix
        ".config/code-flags.conf".text = "--ozone-platform=wayland";
        # chrome wayland stability — prevent crash on DPMS off / suspend
        # --disable-gpu-compositing disabled: it tanks Netflix to 540p. Re-add if DPMS crashes return.
        ".config/chrome-flags.conf".text = ''
            --ozone-platform=wayland
            --enable-features=UseOzonePlatform
            --disable-features=WaylandWpColorManagerV1
        '';
    };

    # Desktop-wide dark preference. The settings portal passes this to GTK apps,
    # Chrome, and Electron, so sites see prefers-color-scheme: dark.
    dconf.settings."org/gnome/desktop/interface".color-scheme = "prefer-dark";

    # Qt menus and controls need a style as well as GNOME's dark preference.
    qt = {
        enable = true;
        style.name = "adwaita-dark";
    };

    home.pointerCursor = {
        enable = true;
        gtk.enable = true;
        package = pkgs.google-cursor;
        name = "GoogleDot-Blue";
        size = 28;
    };


    xdg.mimeApps = {
        enable = true;
        defaultApplications = {
            "inode/directory" = "com.system76.CosmicFiles.desktop";
            "application/x-gnome-saved-search" = "com.system76.CosmicFiles.desktop";
            "text/html" = "google-chrome.desktop";
            "x-scheme-handler/http" = "google-chrome.desktop";
            "x-scheme-handler/https" = "google-chrome.desktop";
            "x-scheme-handler/about" = "google-chrome.desktop";
            "x-scheme-handler/unknown" = "google-chrome.desktop";
            "x-scheme-handler/claude-cli" = "claude-code-url-handler.desktop";
            "x-scheme-handler/claude" = "claude.desktop";
            "x-scheme-handler/slack" = "slack.desktop";
            "x-scheme-handler/figma" = "figma-linux.desktop";
        } // lib.optionalAttrs (lib.elem hostName [ "cortex" "nix1" ]) {
            "x-scheme-handler/grokbot" = "grok-bot.desktop";
            "x-scheme-handler/sand" = "grok-bot.desktop";
        };
    };

    # Personal identity; enable/lfs/editor are shared in cli.nix.
    programs.git.settings = {
        user.email = "ryan@balch.io";
        user.name = "Ryan Balch";
    };

    # Personal Google Cloud project; kept out of the work (WSL) profile.
    programs.zsh.sessionVariables = {
        GOOGLE_CLOUD_PROJECT = "gemini-code-assist-466218";
    };

    programs.password-store = {
        enable = true;
        settings = {
        PASSWORD_STORE_DIR = "${config.xdg.dataHome}/password-store";
        };
    };

}
