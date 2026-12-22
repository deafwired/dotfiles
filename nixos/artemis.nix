{ config, lib, pkgs, pkgs-unstable, ... }:

{
    imports =
        [
            ./hardware-artemis.nix
            ./packages-artemis.nix
            ./modules/artemis-bundle.nix
        ];

    boot.loader.systemd-boot.enable = lib.mkForce false;
    boot.loader.efi.canTouchEfiVariables = true;
    boot.lanzaboote = {
        enable = true;
        pkiBundle = "/var/lib/sbctl";
    };
    environment.systemPackages = [ pkgs.sbctl ];

    nix.settings.experimental-features = ["nix-command" "flakes"];

    # Prebuilt CUDA packages (avoids building torch etc. from source)
    nix.settings.substituters = [
        "https://cache.nixos.org"
        "https://cache.nixos-cuda.org"
        "https://grimoire.cachix.org"
    ];
    nix.settings.trusted-public-keys = [
        "cache.nixos.org-1:6NCHdD59X431o0gWypbMrAURkbJ16ZPMQFGspcDShjY="
        "cache.nixos-cuda.org:74DUi4Ye579gUqzH4ziL9IyiJBlDpMRn9MBN8oNan9M="
        "grimoire.cachix.org-1:5Y9dQ9wk9z4BsOnkv9t8ULcsnnaJ1zSMnzOd1dV5QbA="
    ];

    networking.hostName = "artemis";
    networking.networkmanager.enable = true;

    # The onboard RTL8125 2.5GbE NIC's Energy-Efficient Ethernet causes
    # periodic latency spikes under gaming traffic (well-documented r8169
    # issue). ethtool settings don't survive a link reset, so a dispatcher
    # script re-applies this every time the interface comes up instead of
    # just running it once.
    networking.networkmanager.dispatcherScripts = [
        {
            type = "basic";
            source = pkgs.writeShellScript "disable-nic-eee" ''
                [ "$1" = "enp12s0" ] || exit 0
                case "$2" in up) ;; *) exit 0 ;; esac
                ${pkgs.ethtool}/bin/ethtool --set-eee enp12s0 eee off || true
            '';
        }
    ];

    networking.firewall = {
        enable = true;
        allowedTCPPorts = [ 8787 2005 36743 ];
        allowedUDPPorts = [ 36743 ];
        # wayvnc (remote desktop, see hyprland-artemis.nix) is only reachable
        # over this interface, never the LAN/WAN ones, so it's not in the
        # port lists above.
        trustedInterfaces = [ "tailscale0" ];
    };

    time.timeZone = "America/New_York";

    i18n.defaultLocale = "en_US.UTF-8";

    i18n.extraLocaleSettings = {
        LC_ADDRESS = "en_US.UTF-8";
        LC_IDENTIFICATION = "en_US.UTF-8";
        LC_MEASUREMENT = "en_US.UTF-8";
        LC_MONETARY = "en_US.UTF-8";
        LC_NAME = "en_US.UTF-8";
        LC_NUMERIC = "en_US.UTF-8";
        LC_PAPER = "en_US.UTF-8";
        LC_TELEPHONE = "en_US.UTF-8";
        LC_TIME = "en_US.UTF-8";
    };

    services = {
        desktopManager = {
            gnome.enable = true;
        };
        displayManager = {
            gdm.enable = true;
        };
    };

    services.gnome.gnome-remote-desktop.enable = true;
    programs.dconf = {
        enable = true;
        profiles.user.databases = [
            {
                settings = {
                    "org/gnome/desktop/interface" = {
                        color-scheme = "prefer-dark";
                    };
                };
            }
        ];
    };

    # boot.kernelParams = [
    #   "nvidia.NVreg_PreserveVideoMemoryAllocations=1"
    #   "nvidia.NVreg_TemporaryFilePath=/var/tmp"
    # ];

    services.xserver.xkb = {
        layout = "us";
        variant = "";
    };

    services.xserver.videoDrivers = [ "nvidia" ];

    hardware.graphics.enable = true;
    hardware.graphics.enable32Bit = true;
    hardware.nvidia = {
        modesetting.enable = true;
        open = true;
        nvidiaSettings = true;
        powerManagement.enable = true;
        powerManagement.finegrained = false;
        package = config.boot.kernelPackages.nvidiaPackages.stable;
    };


    # programs.hyprland.enable = true;
    programs.niri.enable = true;

    services.printing.enable = true;

    security.rtkit.enable = true;
    services.pipewire = {
        enable = true;
        alsa.enable = true;
        pulse.enable = true;
        jack.enable = true;
        wireplumber.extraConfig = {
            "microphone-volume" = {
                "monitor.alsa.rules" = [
                {
                    matches = [
                    { "node.name" = "alsa_input.usb-Generic_Blue_Microphones_LT_2417SQ00259862900046_111000-00.analog-stereo"; }
                    ];
                    actions = {
                        update-props = {
                            "node.volume" = 1.25;
                            "node.lock-volume" = true;
                        };
                    };
                }
                ];
            };
            "disable-flat-volumes" = {
                "pulse.properties" = {
                    "pulse.flat-volumes" = false;
                };
            };
        };

    };

    services.blueman.enable = true;
    hardware.bluetooth.enable = true;

    services.libinput.enable = true;

    # XDG Desktop Portal for screen sharing on Wayland
    xdg.portal = {
        enable = true;
        extraPortals = with pkgs; [
            xdg-desktop-portal-gnome
            xdg-desktop-portal-gtk
            xdg-desktop-portal-wlr
        ];
        config = {
            common.default = [ "gtk" ];
            hyprland.default = [ "hyprland" "gtk" ];
            gnome.default = [ "gnome" "gtk" ];
        };
    };

    # Vesktop screen share throws EGL_BAD_MATCH importing the PipeWire
    # DMA-BUF on NVIDIA/Hyprland (unresolved upstream), so share via OBS's
    # virtual camera instead: start OBS -> Start Virtual Camera, then pick
    # "OBS Virtual Camera" as your camera in Discord's voice/video settings.
    boot.extraModulePackages = [ config.boot.kernelPackages.v4l2loopback ];
    boot.kernelModules = [ "v4l2loopback" ];
    boot.extraModprobeConfig = ''
        options v4l2loopback exclusive_caps=1 card_label="OBS Virtual Camera"
    '';

    # Fingerprint shenanigans
    services.fwupd.enable = true;
    services.fwupd.package = (import (builtins.fetchTarball {
                url = "https://github.com/NixOS/nixpkgs/archive/bb2009ca185d97813e75736c2b8d1d8bb81bde05.tar.gz";
                sha256 = "sha256:003qcrsq5g5lggfrpq31gcvj82lb065xvr7bpfa8ddsw8x4dnysk";
    }) { system = pkgs.stdenv.hostPlatform.system; }).fwupd;

    security.pam.services.sudo.fprintAuth = false;
    security.pam.services.hyprlock.fprintAuth = false;
    security.pam.services.gdm-fingerprint.fprintAuth = false;

    users.users.matt = {
        isNormalUser = true;
        shell = pkgs.fish;
        description = "matt";
        extraGroups = [ "networkmanager" "wheel" ];
        packages = with pkgs; [
            piper
            spotify
            zoom-us
            screen
        ];
    };

    programs.firefox.enable = true;
    programs.fish.enable = true;

    programs.nix-ld.enable = true;
    nixpkgs.config.allowUnfree = true;

    programs.appimage = {
        enable = true;
        binfmt = true;
    };

    # trying to get drexel wifi to work
    nixpkgs.config.packageOverrides = pkgs: rec {
        wpa_supplicant = pkgs.wpa_supplicant.overrideAttrs (attrs: {patches = attrs.patches ++ [./dragonfly3.patch];});
    };

    # Garbage Collection
    nix.gc = {
      automatic = true;
      dates = "weekly";
      options = "--delete-older-than 30d";
    };

    services.flatpak.enable = true;
    services.ratbagd.enable = true;

    services.syncthing = {
        enable = true;
        user = "matt";
        dataDir = "/home/matt/syncthing";
        configDir = "/home/matt/.config/syncthing";
        settings = {
            devices = {
                "MattsPhone" = { id = "HJTHW5F-MXLEMOB-SBHOO2E-4PFDNU7-RM7DPXN-67MABS7-KB3CKWN-G25QEQI";};
                "laptop" = { id = "BKZMWUW-BUXL7Z5-MTJ4QDJ-DAZ43JX-QBKBJGQ-O6IQMR2-2TEDSW7-QTDZTA5";};
                "server" = { id = "T3F7QXJ-CETLFWQ-TAJATCU-TLHM2WC-VZVUXIP-MCZZNRT-4ASUBME-K73BPQT";};
            };
            folders = {
                "keepass" = {
                    path = "/home/matt/Documents/Passwords";
                    devices = ["MattsPhone" "laptop"];
                };
                "Notes" = {
                    path = "/home/matt/Documents/Notes";
                    devices = ["MattsPhone" "laptop"];
                };
                "Books" = {
                        path = "/home/matt/Books";
                        devices = ["MattsPhone" "laptop" "server"];
                };
                # LearnHarness learning data; see the matching folder in
                # laptop.nix for why only data/ is synced.
                "learnharness" = {
                    id = "learnharness";
                    path = "/home/matt/.config/LearnHarness/data";
                    devices = ["laptop"];
                };
            };
            gui = {
                user = "DeafWired";
                password = "D0Y0urW0rk!";
            };
        };
    };

    services.openssh = {
        enable = true;
        settings.PasswordAuthentication = false;
        ports = [ 8787 ];
    };

    services.tailscale = {
        enable = true;
        openFirewall = true;
    };

    programs.wayvnc.enable = true;

    system.stateVersion = "24.11";
}
