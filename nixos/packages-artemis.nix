{ pkgs, pkgs-unstable, ...}: {
    nixpkgs.config = {
        allowUnfree = true;
    };

    # Proper Steam module instead of the bare package: pulls in controller
    # udev rules (hardware.steam-hardware) and opens the ports Remote Play
    # and LAN game transfers need.
    programs.steam = {
        enable = true;
        remotePlay.openFirewall = true;
        localNetworkGameTransfers.openFirewall = true;
    };
    hardware.steam-hardware.enable = true;

    # Feral GameMode: add `gamemoderun %command%` as a Steam launch option
    # per-game to get the CPU governor/priority boost while it runs.
    programs.gamemode.enable = true;

    # Hyperline (hyperline.gg) is a Deadlock companion overlay distributed as
    # a raw prebuilt binary that self-installs into ~/.local/share and
    # self-updates from there, so it isn't packaged as a Nix derivation -
    # that would just fight its own updater. It only needs its dynamic
    # libraries available through nix-ld (already enabled in artemis.nix) to
    # run: libGL supplies libEGL via libglvnd, dispatching to the NVIDIA
    # driver already wired up by hardware.graphics/hardware.nvidia.
    programs.nix-ld.libraries = with pkgs; [
        libGL
        wayland
        libxkbcommon
        libx11
        libxcursor
        libxfixes
    ];

    environment.systemPackages = with pkgs; [
        btop-cuda
        openssl
        blanket
        jellyfin-tui
        parsec-bin
        cockatrice
    ];
}
