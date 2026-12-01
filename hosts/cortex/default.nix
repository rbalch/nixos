{ config, lib, pkgs, ... }:

{
  imports = [
    ./hardware-configuration.nix
    ../common
    ../common/optional/hyprland.nix
    ../common/optional/nvidia.nix
    ../common/optional/docker.nix
    ../common/optional/sshd.nix
    ../common/optional/vim.nix
    ../common/optional/bluetooth.nix
    ../common/optional/unas.nix
    ../common/optional/kokoro.nix
  ];

  # Windows dual-boot
  boot.loader.systemd-boot = {
    windows."windows" = {
      title = "Windows";
      efiDeviceHandle = "FS0";
      sortKey = "y_windows";
    };
    edk2-uefi-shell.enable = true;
    edk2-uefi-shell.sortKey = "z_edk2";
  };

  # compatability shim - so stuff like npx and vscode can work
  programs.nix-ld.enable = true;

  # Swap file on root disk — 62 GiB RAM is plenty for normal use, but heavy
  # parallel C++ builds (OrcaSlicer, NVIDIA kmod) spike memory hard enough
  # to trigger systemd-oomd kills. Without swap there's nowhere to spill,
  # so the OOM killer murders the build (or the compositor, or both) and
  # we end up with black-screen-and-coredumps. 16 GiB is overkill for a
  # safety net but cheap on disk.
  swapDevices = [
    { device = "/var/lib/swapfile"; size = 16 * 1024; }  # MiB
  ];

  # Logitech Lightspeed receiver (G502 X). The kernel binds it with
  # hid-generic, so battery level is only readable over HID++ via Solaar.
  # These udev rules let `solaar show` run without sudo; programs.solaar
  # adds the solaar GUI/tray app.
  hardware.logitech.wireless.enable = true;
  programs.solaar.enable = true;

  environment.systemPackages = with pkgs; [
    cmatrix
    dconf
    dig
    direnv
    fzf
    ghostty.terminfo
    git
    git-lfs
    gnumake
    killall
    lastpass-cli
    ngrok
    nodejs
    python3
    tmux
    wget
    unzip
    uv
    quickemu
    figma-linux
    # Battle.net (StarCraft 2) via Lutris's install script; winetricks for
    # occasional prefix fixes (corefonts, vcrun)
    # TODO: drop the lutris-unwrapped pin once nixpkgs-unstable ships 0.5.23
    # (nixos-unstable already has it); Lutris warns that 0.5.22 is unsupported.
    (lutris.override {
      extraPkgs = p: [ p.winetricks ];
      lutris-unwrapped = lutris-unwrapped.overrideAttrs (old: rec {
        version = "0.5.23";
        src = old.src.override {
          tag = "v${version}";
          hash = "sha256-3kR7I9vG7bWbuqn5luomn3f6nuJIc+9z90NLXRFolRY=";
        };
        # 0.5.23 already contains the GnomeDesktop fix nixpkgs patches in.
        patches = [ ];
      });
    })
  ];

  networking = {
    hostName = "cortex";
    networkmanager.enable = true;

    # PipeWire RAOP starts its AirPlay UDP control and timing sockets at 6001
    # and tries up to 128 ports when several sinks exist at once.
    firewall.allowedUDPPortRanges = [
      {
        from = 6001;
        to = 6129;
      }
    ];
  };

  services.pipewire = {
    enable = true;
    pulse.enable = true;

    # Find AirPlay speakers, including AirPlay-capable Sonos units, and expose
    # each one as a normal audio output for cliamp and other apps.
    extraConfig.pipewire-pulse."10-airplay-discovery" = {
      "pulse.cmd" = [
        {
          cmd = "load-module";
          args = "module-raop-discover";
          flags = [ "nofail" ];
        }
      ];
    };
  };

  # AirPlay discovery uses mDNS through Avahi. The firewall option opens only
  # the local mDNS discovery port (UDP 5353).
  services.avahi = {
    enable = true;
    openFirewall = true;
  };

  # Gaming
  programs.steam = {
    enable = true;
    gamescopeSession.enable = true;
    package = pkgs.steam.override {
      extraEnv = {
        STEAM_ENABLE_WAYLAND = true;
        STEAM_FORCE_DESKTOPUI_SCALING = 1.25;
      };
    };
  };
  programs.gamemode.enable = true;

  # Modern Proton/DXVK games (OW2 et al) blow past the default 65530 mmap
  # limit and crash silently. Steam Deck / Fedora / Arch-steam ship this
  # value; it's a ceiling, not an allocation.
  boot.kernel.sysctl."vm.max_map_count" = 2147483642;

  # Prevent USB controller from waking system immediately after suspend
  systemd.services.disable-usb-wakeup = {
    description = "Disable XHCI USB wakeup";
    wantedBy = [ "multi-user.target" ];
    serviceConfig = {
      Type = "oneshot";
      ExecStart = pkgs.writeShellScript "disable-usb-wakeup" ''
        grep -q "^XHCI.*enabled" /proc/acpi/wakeup && echo XHCI > /proc/acpi/wakeup || true
      '';
    };
  };

  # Power button: short press = suspend (default is poweroff, footgun), long press = poweroff
  services.logind.settings.Login = {
    HandlePowerKey = "suspend";
    HandlePowerKeyLongPress = "poweroff";
  };

  # Lock screen
  security.pam.services.hyprlock = {};

  # Keyring: unlock on SDDM login so libsecret clients (vscode, etc.) can store/retrieve secrets
  services.gnome.gnome-keyring.enable = true;
  security.pam.services.sddm.enableGnomeKeyring = true;

  # macOS VM via QEMU/KVM — kvm-intel already loaded in hardware-configuration.nix
  virtualisation.libvirtd.enable = true;

  system.stateVersion = "25.11";
}
