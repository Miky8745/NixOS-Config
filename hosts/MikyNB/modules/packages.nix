{ pkgs, ... }:

let
  arduino-ide-extracted = pkgs.appimageTools.extractType2 {
    pname = "arduino-ide";
    version = pkgs.arduino-ide.version;
    src = pkgs.arduino-ide.src;
  };
  # arduino-ide ships as a wrapped AppImage (pkgs/by-name/ar/arduino-ide) that
  # only bundles libsecret in its FHS sandbox. It also dlopen()s libxkbfile
  # for keyboard-layout handling, which isn't in that sandbox, so the app
  # fails to start with "libxkbfile.so.1: cannot open shared object file".
  # Rebuild the wrapper with libxkbfile added.
  arduino-ide-fixed = pkgs.appimageTools.wrapType2 {
    pname = "arduino-ide";
    version = pkgs.arduino-ide.version;
    src = pkgs.arduino-ide.src;
    extraPkgs = p: [ p.libsecret p.libxkbfile ];
    # Same NVIDIA-legacy-driver/native-Wayland GPU unreliability under niri
    # as Vivaldi (see its --ozone-platform=x11 above). Without this,
    # Electron's renderer/GPU process silently fails to create a window -
    # the Theia backend (main.js, arduino-cli daemon, ipc-bootstrap) comes
    # up and keeps running, but nothing ever appears, which then also wedges
    # every later launch attempt behind Electron's SingletonLock since that
    # orphaned backend is still holding it.
    runScript = "appimage-exec.sh -w ${arduino-ide-extracted} -- --ozone-platform=x11";
    extraInstallCommands = ''
      install -Dm444 ${arduino-ide-extracted}/arduino-ide.desktop -t $out/share/applications/
      install -Dm444 ${arduino-ide-extracted}/arduino-ide.png -t $out/share/icons/hicolor/512x512/apps
      substituteInPlace $out/share/applications/arduino-ide.desktop --replace-fail 'Exec=AppRun --no-sandbox %U' 'Exec=arduino-ide %U'
    '';
    meta = pkgs.arduino-ide.meta;
  };
in
{
  # openhantek6022 ships udev rules (lib/udev/rules.d/60-openhantek.rules)
  # granting non-root access to the Hantek 6022BL's USB vendor/product IDs -
  # without this they're only installed into the package's own store path,
  # never read by the running udev daemon, so the scope stays root-only.
  services.udev.packages = [ pkgs.openhantek6022 ];

  # ---------- Packages ----------
  environment.systemPackages = with pkgs; [
    # Cursor theme for everything that runs before home-manager's session
    # env vars exist (regreet greeter) - see environment.variables.XCURSOR_THEME
    # above.
    adwaita-icon-theme

    # niri desktop (bar, launcher, notifications, lock, wallpaper, polkit, XWayland compat)
    waybar
    fuzzel
    swaybg
    waypaper
    polkit_gnome
    libnotify
    # GUI for dragging monitor positions/scale/rotation into place - an
    # alternative to hand-editing the `output` blocks in
    # home/modules/niri/default.nix (which it also understands/writes to,
    # it has native Niri support unlike most wlroots output tools).
    nwg-displays
    brightnessctl
    playerctl
    xwayland-satellite
    alacritty
    # nm-applet: tray icon (docks in waybar's tray module) with a clickable
    # menu to list/switch Wi-Fi networks and enter passwords - the waybar
    # "network" module itself is read-only status, no click handling.
    networkmanagerapplet

    # Replacements for the former KDE apps (Kate/Ark/Gwenview/Okular/...).
    # Dolphin itself is kept (GTK file managers were worse to live with day to
    # day) - it pulls in KDE Frameworks (KIO, Breeze icons) as runtime libs,
    # same category as kdeconnect, but needs no Plasma session/desktop manager.
    kdePackages.dolphin
    # Dolphin has no built-in smb://, sftp://, etc. support - those protocol
    # workers are a separate KIO plugin package. Another incremental
    # KDE-stack dependency, same tradeoff as Dolphin itself.
    kdePackages.kio-extras
    # kservice is already pulled in as a runtime lib of Dolphin, but a
    # library dependency's own bin/ output doesn't land on $PATH - only
    # explicitly listed packages do. Without this, neither we nor Dolphin
    # itself can find kbuildsycoca6 (see desktop.nix's applications.menu
    # comment) to rebuild the app cache, by hand or automatically when KDE
    # Frameworks notices it's stale.
    kdePackages.kservice
    papers # PDF/document viewer, replaces Okular
    gnome-calculator
    file-roller # archive manager, replaces Ark
    loupe # image viewer, replaces Gwenview
    gparted # replaces KDE Partition Manager
    ffmpegthumbnailer # generic video thumbnailer, replaces ffmpegthumbs

    # Internet / communication
    # Vivaldi's native-Wayland GPU path is unreliable on niri with this
    # NVIDIA legacy driver, so force it through XWayland (--ozone-platform=x11).
    # Also: Vivaldi auto-picks its OS keystore backend (gnome-libsecret vs
    # kwallet vs basic) by sniffing $XDG_CURRENT_DESKTOP, and niri isn't a
    # desktop Chromium's detection recognizes - it was landing somewhere
    # inconsistent instead of reliably hitting gnome-keyring, which is what
    # the sync-encryption key (and saved passwords/cookies) live in. Pin it
    # explicitly so it's always the same, correctly-PAM-unlocked keyring.
    (vivaldi.override { commandLineArgs = "--ozone-platform=x11 --password-store=gnome-libsecret"; })
    discord
    # Same root cause as the Vivaldi fix above: Electron auto-picks a
    # keyring backend by sniffing $XDG_CURRENT_DESKTOP, doesn't recognize
    # niri, and ends up somewhere broken - hence "Unsupported keyring".
    # Element treats this as fatal (it's guarding E2EE key storage, not
    # just saved passwords), so pin it explicitly to gnome-keyring too.
    #
    # Unlike Vivaldi, `element-desktop.override { commandLineArgs = ...; }`
    # changes the derivation hash to one Hydra never built, forcing a full
    # local rebuild through Electron's own pnpm/node-gyp/seshat toolchain -
    # genuinely expensive, unlike Vivaldi's cheap unpack-and-patch. Instead,
    # leave the real `element-desktop` alone (stays prebuilt, fetched from
    # cache) and just wrap its binary in a second, tiny derivation - its
    # .desktop file execs the bare command "element-desktop", so this wrapper
    # being the only one of that name on PATH is enough for launcher icons
    # to pick it up too, not just terminal/niri-bound launches.
    (symlinkJoin {
      name = "element-desktop-wrapped";
      paths = [ element-desktop ];
      nativeBuildInputs = [ makeWrapper ];
      postBuild = ''
        rm $out/bin/element-desktop
        makeWrapper ${element-desktop}/bin/element-desktop $out/bin/element-desktop \
          --add-flags "--password-store=gnome-libsecret"
      '';
    })
    filezilla
    remmina
    freerdp
    parsec-bin

    # Media / creative
    vlc
    obs-studio
    audacity
    lmms
    blender
    davinci-resolve
    vcv-rack
    cava
    yt-dlp
    ffmpeg

    # Office
    libreoffice-qt
    meld
    texlive.combined.scheme-medium
    simple-scan

    # Engineering / making
    freecad
    kicad
    prusa-slicer
    arduino-ide-fixed
    arduino-cli
    rpi-imager
    openhantek6022 # GUI for the Hantek 6022BL USB oscilloscope

    # Games
    osu-lazer-bin
    gdlauncher-carbon

    # Development
    # VSCodium: same editor, built from the same Code - OSS source, but
    # fully open-source - no MS telemetry, no Copilot, Open VSX marketplace
    # instead of the proprietary MS one. Settings/extensions/keybindings
    # are compatible with VS Code, just stored under ~/.config/VSCodium.
    vscodium
    zed-editor
    git
    lazygit
    godot
    unityhub
    android-studio
    android-tools
    gcc
    gnumake
    cmake
    rustup
    nodejs
    pnpm
    yarn
    claude-code
    uv
    pipx
    (python3.withPackages (ps: with ps; [ numpy pyqt6 shapely tqdm jinja2 matplotlib ]))
    dotnetCorePackages.sdk_9_0
    jdk21

    # CLI tools
    wget
    tree
    tldr
    btop
    glances
    nvtopPackages.nvidia
    fastfetch
    cmatrix
    pv
    pigz
    zip
    unzip
    unrar
    p7zip
    rsync
    lftp
    nmap
    nethogs
    traceroute
    netcat-openbsd
    wireguard-tools
    wl-clipboard

    # Disks / hardware
    compsize # real disk usage with btrfs compression: sudo compsize /home
    ntfs3g
    exfatprogs
    cifs-utils # mount Windows shares (restoring the backup)
    ddrescue
    testdisk
    smartmontools
    usbutils
    pciutils
    inxi
    hwinfo
    qdirstat
    pavucontrol
  ];
}
