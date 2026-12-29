/*  */{
    description = "rbalch NixOS configurations";

    nixConfig = {
        allowUnfree = true;
        experimental-features = [ "nix-command" "flakes" ];
    };

    inputs = {
        nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
        home-manager = {
            url = "github:nix-community/home-manager";
            inputs.nixpkgs.follows = "nixpkgs";
        };
        hypr-persist = {
            url = "github:ngamber/hypr-persist/31836057e09b46d8d32645dbb75035f31164dd5f";
            flake = false;
        };
        nix-darwin = {
            url = "github:nix-darwin/nix-darwin";
            inputs.nixpkgs.follows = "nixpkgs";
        };
        nixos-hardware.url = "github:NixOS/nixos-hardware";
        nixos-wsl = {
            url = "github:nix-community/NixOS-WSL/main";
            inputs.nixpkgs.follows = "nixpkgs";
        };
        vscode-server.url = "github:nix-community/nixos-vscode-server";
        xremap-flake.url = "github:xremap/nix-flake";
        ouija = {
            url = "github:rbalch/ouija";
            inputs.nixpkgs.follows = "nixpkgs";
        };
        # Pin a release tag, never a branch: boxes build only released code.
        # No binary cache: every host compiles Usenaut when this pin moves.
        usenaut = {
            url = "github:rbalch/Usenaut/v2026.12.17";
            inputs.nixpkgs.follows = "nixpkgs";
        };
        brain-dongle = {
            url = "github:rbalch/brain-dongle/v2026.12.29";
            inputs.nixpkgs.follows = "nixpkgs";
            inputs.seshat = {
                url = "github:rbalch/seshat/5dfec6342e38330d81c6d4bd122aa5bb491d63b7";
                flake = false;
            };
        };
        tether = {
            url = "github:zackb/tether";
            inputs.nixpkgs.follows = "nixpkgs";
        };
        claude-desktop-repo = {
            # Anthropic's apt index includes every versioned .deb path and hash.
            # `nix flake update` refreshes this lock, then our package picks the newest.
            url = "file+https://downloads.claude.ai/claude-desktop/apt/stable/dists/stable/main/binary-amd64/Packages";
            flake = false;
        };
    };

    outputs = { self, nixpkgs, home-manager, nixos-hardware, vscode-server, nix-darwin, ... }@inputs:
    let
        mkHost = import ./lib/mkHost.nix { inherit inputs; };
    in {
        nixosConfigurations = {
            cortex = mkHost "cortex" {
                modules = [
                    inputs.tether.nixosModules.default
                    ({ ... }: {
                        programs.tether = {
                            enable = true;
                            bluetooth = {
                                enable = true;
                                adapters = [ "hci0" ];
                            };
                        };
                    })
                ];
            };

            brain-dongle = mkHost "brain-dongle" {
                modules = [
                    vscode-server.nixosModules.default
                    ({ ... }: { services.vscode-server.enable = true; })
                ];
            };

            nix1 = mkHost "nix1" {
                dir = "x1";
                modules = [
                    nixos-hardware.nixosModules.lenovo-thinkpad-x1-11th-gen
                ];
            };

            razor = mkHost "razor" {};

            sparq-lappy = mkHost "sparq-lappy" {
                homeModule = ./users/ryan/wsl.nix;
            };
        };

        # Managed work Mac. Build with:
        #   darwin-rebuild switch --flake .#hd-mac
        darwinConfigurations.hd-mac = nix-darwin.lib.darwinSystem {
            specialArgs = { inherit self inputs; hostName = "hd-mac"; };
            modules = [
                ./hosts/darwin/hd-mac.nix
                home-manager.darwinModules.home-manager
                {
                    home-manager.useGlobalPkgs = true;
                    home-manager.useUserPackages = true;
                    home-manager.backupFileExtension = "hm-backup";
                    home-manager.extraSpecialArgs = { inherit inputs; hostName = "hd-mac"; };
                    home-manager.users.GYA8FUD = import ./users/ryan/darwin.nix;
                }
            ];
        };
    };
}
