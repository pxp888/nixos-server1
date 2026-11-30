# NixOS configuration for "myserver"
# ============================================================
# 1. Copy to /etc/nixos/configuration.nix
# 2. Build with: sudo nixos-rebuild switch --rollback-on-failure
# 3. After boot, run: nvidia-smi && docker run ... && sudo tailscale up
# ============================================================

{ config, pkgs, lib, ... }:

{
  imports = [ ./hardware-configuration.nix ];

  # ====================
  # Bootloader
  # ====================
  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;

  # ====================
  # System identification
  # ====================
  networking.hostName = "myserver";

  # CRITICAL FOR ZFS: Generate yours via `head -c 8 /etc/machine-id`
  networking.hostId = "abcdef12";

  system.stateVersion = "26.05";

  # ====================
  # Timezone & locale
  # ====================
  time.timeZone = "Europe/Stockholm";
  i18n.defaultLocale = "en_US.UTF-8";
  i18n.extraLocaleSettings = {
    LC_ADDRESS        = "sv_SE.UTF-8";
    LC_IDENTIFICATION = "sv_SE.UTF-8";
    LC_MEASUREMENT    = "sv_SE.UTF-8";
    LC_MONETARY       = "sv_SE.UTF-8";
    LC_NAME           = "sv_SE.UTF-8";
    LC_NUMERIC        = "sv_SE.UTF-8";
    LC_PAPER          = "sv_SE.UTF-8";
    LC_TELEPHONE      = "sv_SE.UTF-8";
    LC_TIME           = "sv_SE.UTF-8";
  };

  # ====================
  # X11 + GNOME
  # ====================
  services.xserver.enable = true;
  services.displayManager.gdm.enable = true;
  services.desktopManager.gnome.enable = true;
  services.xserver.xkb = { layout = "us"; variant = ""; };

  services.pulseaudio.enable = false;
  security.rtkit.enable = true;
  services.pipewire = {
    enable        = true;
    alsa.enable   = true;
    alsa.support32Bit = true;
    pulse.enable  = true;
  };

  services.printing.enable = true;

  # ====================
  # Powers & Never suspend
  # ====================
  powerManagement.enable = false;

  # Disable idle-based suspend via modern systemd-logind settings
  services.logind.settings.Login = {
    IdleAction = "none";
  };

  # HARD LOCKDOWN: Prevent systemd from ever invoking sleep/suspend states
  systemd.targets.sleep.enable = false;
  systemd.targets.suspend.enable = false;
  systemd.targets.hibernate.enable = false;
  systemd.targets.hybrid-sleep.enable = false;

  # Clean built-in shortcut to stop GDM login screen from suspending the server
  services.displayManager.gdm.autoSuspend = false;

  # Native NixOS system-level overrides for GNOME desktop environment
  services.xserver.desktopManager.gnome.extraGSettingsOverrides = ''
    [org.gnome.desktop.session]
    idle-delay=uint32 0

    [org.gnome.settings-daemon/plugins/power]
    sleep-inactive-ac-type='nothing'
    sleep-inactive-battery-type='nothing'
  '';

  # ====================
  # Unfree
  # ====================
  nix.settings.experimental-features = [ "nix-command" "flakes" ];
  nixpkgs.config.allowUnfree = true;

  # ====================
  # USER & Shells
  # ====================
  programs.zsh.enable = true;
  users.defaultUserShell = pkgs.zsh;
  users.users."pxp" = {
    isNormalUser = true;
    description  = "paul perrine";
    extraGroups  = [ "networkmanager" "wheel" "docker" ];
  };

  # =============================================
  # Python 3 + venv (venv included in stdlib)
  # =============================================
  # For per-project environments, create one with:
  #   python -m venv .venv && source .venv/bin/activate
  environment.systemPackages = with pkgs; [
    python3               # Python interpreter + venv module
    python312.pkgs.pip    # pip for installing packages into venvs
    python312.pkgs.virtualenv
    uv                    # fast Python package installer & resolver

    git                   # version control
    htop                  # process viewer
    btop
    nvtopPackages.nvidia  # Correct package for NVIDIA GPU monitoring
    pv                    # pipe visualization
    mbuffer               # network throughput tool
    tmux                  # terminal multiplexer
    ncdu                  # disk usage analyzer
    yt-dlp                # video/audio downloader
    fzf                   # fuzzy finder
    jq
    bat
    veracrypt             # Encryption (package)
    p7zip                 # 7-Zip compression tool (7z)
    zfs                   # ZFS CLI tools (zpool, zfs, etc.)
    sqlite                # SQLite command line client
    gcc
    cloudflared
    google-chrome          # Web Serial (ESP32 flashing); 26.05 has no programs.google-chrome module
  ];

  programs.firefox.enable = true;
  programs.neovim.enable  = true;   # nvim + default config in /etc/nvim
  programs.nix-ld.enable = true;
  # Prebuilt binaries (Strata's engine, pip wheels, AppImages) ask for /lib64/ld-linux, and
  # nix-ld answers that with its own library path. NixOS has no ld.so.cache and the NVIDIA
  # driver's userspace lives only in /run/opengl-driver/lib, so such a binary says
  # "libcuda.so.1: cannot open shared object file". This is the same package the kernel module
  # comes from, and nix-ld appends its path after LD_LIBRARY_PATH, so a bundled CUDA of another
  # version still wins.
  programs.nix-ld.libraries = lib.mkAfter [ config.hardware.nvidia.package ];

  # ============================================================
  # Graphics Support (CRITICAL for GDM/GNOME to launch)
  # ============================================================
  hardware.graphics = {
    enable      = true;
    enable32Bit = true; # Highly recommended for steam/compatibility
  };

  boot.kernelParams                 = [ "nvidia-drm.modeset=1" ];
  hardware.nvidia                   = {
    modesetting.enable      = true;
    open                    = true;
    powerManagement.enable  = false;
    powerManagement.finegrained = false;
    nvidiaSettings          = true;
    package                 = config.boot.kernelPackages.nvidiaPackages.stable;
  };

  services.xserver.videoDrivers = [ "nvidia" ];
  hardware.nvidia-container-toolkit.enable = true;

  # =============================================
  # Docker & Podman
  # =============================================
  virtualisation.docker.enable   = true;
  virtualisation.podman.enable   = true;

  # =============================================
  # Tailscale
  # =============================================
  services.tailscale.enable = true;

  # =============================================
  # ZFS — import existing pool "tank"
  # =============================================
  boot.supportedFilesystems = [ "zfs" ];

  # This tells NixOS to find and auto-import "tank" at boot
  boot.zfs.extraPools       = [ "tank" ];

  services.zfs = {
    autoScrub.enable = true;   # monthly scrub to catch bit-rot
    trim.enable      = true;
  };

  # NOTE: If your pool uses native ZFS mounting (default), leave this
  # block commented out. If you want NixOS to mount it, uncomment this
  # and run `sudo zfs set mountpoint=legacy tank` first.
  #
  # fileSystems = {
  #   "/tank" = {
  #     device     = "tank";
  #     fsType     = "zfs";
  #     neededForBoot = true;
  #   };
  # };

  # =============================================
  # Firewall — fully disabled
    # =============================================
  # Firewall — fully disabled
  # =============================================
  networking.firewall.enable = false;

  # ==============================================
  # SSH server (key-only, cert-based)
  # ==============================================
  services.openssh.enable = true;
  services.openssh.settings = {
    PermitRootLogin         = "no";
    PasswordAuthentication  = false;
    KbdInteractiveAuthentication = false;
  };

  services.openssh.extraConfig = ''
    TrustedUserCAKeys /etc/ssh/ca.pub
  '';

  # =============================================
  # Security configuration for VeraCrypt
  # =============================================
  security.sudo.extraConfig = ''
    # Allows users in the wheel group (like pxp) to run the veracrypt binary
    # without a sudo password prompt during volume mounts.
    %wheel ALL=(ALL) NOPASSWD: /run/current-system/sw/bin/veracrypt
  '';
}

