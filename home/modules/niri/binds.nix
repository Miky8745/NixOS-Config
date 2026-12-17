{ pkgs, ... }:

let
  # Guard against stacking a second lock surface if this fires while
  # already locked. Must match by process name (-x), not full command line
  # (-f): see swayidle.nix for why (swayidle's own argv contains this same
  # lockCmd text as its command argument, so a -f match would match
  # swayidle itself, not the lock).
  #
  # -f (--daemonize) makes swaylock detach into the background only once
  # the lock surface is actually up (ext-session-lock-v1 acquired), so this
  # command returns promptly rather than blocking until unlock - no
  # busy-wait loop needed (unlike qylock's old Quickshell-based lock, which
  # started up asynchronously).
  # Retries for a couple seconds instead of firing swaylock once - niri can
  # transiently reject a new lock as "already locked with an active
  # client" even once the old client is actually dead; see swayidle.nix's
  # copy of this lockCmd for the confirmed failure mode and why a single
  # attempt (and swaylock's own exit status) isn't enough to detect it.
  #
  # --image points at the same static wallpaper niri/default.nix's swaybg
  # line sets on the desktop (~/Background), so the lock screen looks like
  # a continuation of the desktop rather than a different surface - not
  # swaylock's old --screenshots, which grabbed a live screenshot of
  # whatever was on screen at lock time, leaving it fully readable (just
  # un-clickable) behind the lock surface. The --color/--ring-*/--inside-*
  # palette (wlogout's look, home/modules/wlogout/style.nix's dark slate
  # #1a1a1e/#383c4a) is still the fallback fill if the image fails to
  # load, and remains the indicator/ring/text theme regardless. No
  # --font/--timestr/--datestr overrides here: those need spaces (font
  # names, "%a, %x"-style formats), and this exact lockCmd string also sits
  # inside swayidle.nix's `command`, which home-manager wraps in single
  # quotes in its generated config - an unescaped quote of either kind
  # would truncate one copy or the other. Colors/geometry/the image path
  # are single-token arguments, so they're safe in both places.
  lockCmd = "for _ in 1 2 3 4 5; do "
    + "${pkgs.procps}/bin/pgrep -x swaylock >/dev/null && break; "
    + "${pkgs.swaylock-effects}/bin/swaylock -f --clock --indicator "
    + "--indicator-radius 120 --indicator-thickness 10 --fade-in 0.3 "
    + "--image ~/Background/gargantua-black-5200x3250-9621.jpg --scaling fill "
    + "--color 1a1a1e "
    + "--ring-color 383c4a --ring-clear-color 383c4a --ring-ver-color 7cafc2 --ring-wrong-color e06c75 "
    + "--inside-color 383c4acc --inside-clear-color 383c4acc --inside-ver-color 2d3f4acc --inside-wrong-color 4a2e32cc "
    + "--line-color 00000000 --separator-color 00000000 "
    + "--text-color ffffff --text-caps-lock-color e06c75 "
    + "--key-hl-color 7cafc2 --bs-hl-color e06c75; "
    + "${pkgs.coreutils}/bin/sleep 0.4; done";

  # Volume/mic/brightness binds below call this instead of wpctl/
  # brightnessctl directly - it performs the same change but also pops up
  # the on-screen display (home/modules/swayosd.nix runs the server side).
  swayosdClient = "${pkgs.swayosd}/bin/swayosd-client";

  # Plays a short "beep" right after a volume change so you can hear how
  # loud the new level actually is, instead of just seeing the OSD bar
  # move. The clip goes out through the same default sink swayosd-client
  # just changed the volume of, so its loudness tracks the new setting.
  # canberra-gtk-play -f sidesteps the XDG sound-theme lookup (by id)
  # entirely - just plays the given file - so no package needs adding to
  # XDG_DATA_DIRS for this to resolve it.
  #
  # Uses KDE Plasma's own "ocean" sound theme (its current default, same
  # package Dolphin/kio-extras already pull in - see
  # hosts/MikyNB/modules/packages.nix) instead of sound-theme-freedesktop's
  # version of this same clip - the freedesktop one is a flatter, more
  # synthetic-sounding beep.
  volumePreviewCmd = "${pkgs.libcanberra-gtk3}/bin/canberra-gtk-play -f "
    + "${pkgs.kdePackages.ocean-sound-theme}/share/sounds/ocean/stereo/audio-volume-change.oga";

  # No swayosd OSD for keyboard-layout switches exists as a built-in flag
  # (only volume/brightness/caps-lock/etc.), so this builds one from
  # `--custom-message`: switch layout, then read back whichever layout
  # `niri msg keyboard-layouts` now marks with "*" (its non-JSON output -
  # avoids pulling in jq just to read one field out of --json) and show
  # that as the message.
  switchLayoutCmd = "${pkgs.niri}/bin/niri msg action switch-layout next; "
    + "name=$(${pkgs.niri}/bin/niri msg keyboard-layouts | ${pkgs.gnugrep}/bin/grep '\\*' | "
    + "${pkgs.gnused}/bin/sed -E 's/^[^0-9]*[0-9]+ //'); "
    + "${swayosdClient} --custom-message \"$name\" --custom-icon input-keyboard";

  # cliphist's own watcher services live in home/modules/clipboard.nix; this
  # is just the picker, reusing fuzzel (already the app launcher, see
  # fuzzel.nix) in its dmenu mode instead of adding a second picker UI.
  # `cliphist decode` turns the picked line back into the original bytes
  # (needed for images, which `cliphist list` only shows as a text preview),
  # and wl-copy puts that back on the clipboard for a normal paste.
  clipboardPickerCmd = "${pkgs.cliphist}/bin/cliphist list | ${pkgs.fuzzel}/bin/fuzzel --dmenu | "
    + "${pkgs.cliphist}/bin/cliphist decode | ${pkgs.wl-clipboard}/bin/wl-copy";
in
{
  xdg.configFile."niri/config.kdl".text = ''
    binds {
        // Grave (the ` key) rather than Shift+Slash: with "cz(qwerty)"
        // active (see the `input.keyboard.xkb.layout` line above),
        // Shift+Slash also fires from the physical "[" key - cz(qwerty)
        // produces the literal "slash" character there at its shifted
        // level, which collides with how niri resolves ASCII binds
        // across layouts. Grave has no such collision: cz(qwerty) only
        // reaches "grave" via AltGr, which this bind doesn't involve, so
        // it stays anchored to this one physical key either way.
        Mod+Grave { show-hotkey-overlay; }

        Mod+T hotkey-overlay-title="Open a Terminal: alacritty" { spawn "alacritty"; }
        Mod+D hotkey-overlay-title="Run an Application: fuzzel" { spawn "fuzzel"; }
        Mod+L hotkey-overlay-title="Lock the Screen: swaylock" { spawn-sh "${lockCmd}"; }
        // Raw string (r#"..."#) because switchLayoutCmd itself needs real
        // "quotes" around $name for the shell - a plain KDL "..." string
        // would end at the first one of those instead of at the end of
        // the command.
        Mod+Space hotkey-overlay-title="Switch Keyboard Layout" { spawn-sh r#"${switchLayoutCmd}"#; }
        Mod+Shift+C hotkey-overlay-title="Clipboard History" { spawn-sh r#"${clipboardPickerCmd}"#; }

        // swayosd-client both makes the change and pops up the OSD (see
        // home/modules/swayosd.nix) - replaces the old direct wpctl/
        // brightnessctl calls, which changed things silently.
        XF86AudioRaiseVolume allow-when-locked=true { spawn-sh "${swayosdClient} --output-volume +5 --max-volume 100 && ${volumePreviewCmd}"; }
        XF86AudioLowerVolume allow-when-locked=true { spawn-sh "${swayosdClient} --output-volume -5 && ${volumePreviewCmd}"; }
        XF86AudioMute        allow-when-locked=true { spawn-sh "${swayosdClient} --output-volume mute-toggle"; }
        XF86AudioMicMute     allow-when-locked=true { spawn-sh "${swayosdClient} --input-volume mute-toggle"; }

        XF86AudioPlay  allow-when-locked=true { spawn-sh "playerctl play-pause"; }
        XF86AudioPause allow-when-locked=true { spawn-sh "playerctl play-pause"; }
        XF86AudioStop  allow-when-locked=true { spawn-sh "playerctl stop"; }
        XF86AudioPrev  allow-when-locked=true { spawn-sh "playerctl previous"; }
        XF86AudioNext  allow-when-locked=true { spawn-sh "playerctl next"; }

        XF86MonBrightnessUp   allow-when-locked=true { spawn-sh "${swayosdClient} --brightness +10"; }
        XF86MonBrightnessDown allow-when-locked=true { spawn-sh "${swayosdClient} --brightness -10"; }

        // The hardware power button never reaches niri at all - it has no
        // real ACPI device behind it, only a "fixed hardware" event that
        // the kernel's tiny_power_button driver turns into a raw signal
        // straight to systemd (PID 1), bypassing libinput/niri entirely.
        // See hosts/MikyNB/configuration.nix's boot.extraModprobeConfig
        // comment for the actual wiring (short press -> suspend via a
        // systemd target hook; a real long hold is a hardware/EC-level
        // forced power-off below the OS, nothing to bind here either way).


        Mod+O repeat=false { toggle-overview; }

        Mod+Q repeat=false { close-window; }

        Mod+Left  { focus-column-left; }
        Mod+Down  { focus-window-down; }
        Mod+Up    { focus-window-up; }
        Mod+Right { focus-column-right; }
        Mod+H     { focus-column-left; }
        Mod+J     { focus-window-down; }
        Mod+K     { focus-window-up; }
        // Mod+L is taken by the lock bind above; use Mod+Right for this.

        Mod+Ctrl+Left  { move-column-left; }
        Mod+Ctrl+Down  { move-window-down; }
        Mod+Ctrl+Up    { move-window-up; }
        Mod+Ctrl+Right { move-column-right; }
        Mod+Ctrl+H     { move-column-left; }
        Mod+Ctrl+J     { move-window-down; }
        Mod+Ctrl+K     { move-window-up; }
        Mod+Ctrl+L     { move-column-right; }

        Mod+Home { focus-column-first; }
        Mod+End  { focus-column-last; }

        Mod+Page_Down { focus-workspace-down; }
        Mod+Page_Up   { focus-workspace-up; }
        Mod+U         { focus-workspace-down; }
        Mod+I         { focus-workspace-up; }

        Mod+Ctrl+Page_Down { move-column-to-workspace-down; }
        Mod+Ctrl+Page_Up   { move-column-to-workspace-up; }

        Mod+Shift+Page_Down { focus-monitor-down; }
        Mod+Shift+Page_Up   { focus-monitor-up; }

        Mod+Ctrl+Shift+Page_Down { move-column-to-monitor-down; }
        Mod+Ctrl+Shift+Page_Up   { move-column-to-monitor-up; }

        Mod+1 { focus-workspace 1; }
        Mod+2 { focus-workspace 2; }
        Mod+3 { focus-workspace 3; }
        Mod+4 { focus-workspace 4; }
        Mod+5 { focus-workspace 5; }
        Mod+6 { focus-workspace 6; }
        Mod+7 { focus-workspace 7; }
        Mod+8 { focus-workspace 8; }
        Mod+9 { focus-workspace 9; }
        Mod+Ctrl+1 { move-column-to-workspace 1; }
        Mod+Ctrl+2 { move-column-to-workspace 2; }
        Mod+Ctrl+3 { move-column-to-workspace 3; }
        Mod+Ctrl+4 { move-column-to-workspace 4; }
        Mod+Ctrl+5 { move-column-to-workspace 5; }
        Mod+Ctrl+6 { move-column-to-workspace 6; }
        Mod+Ctrl+7 { move-column-to-workspace 7; }
        Mod+Ctrl+8 { move-column-to-workspace 8; }
        Mod+Ctrl+9 { move-column-to-workspace 9; }

        Mod+BracketLeft  { consume-or-expel-window-left; }
        Mod+BracketRight { consume-or-expel-window-right; }
        Mod+Comma  { consume-window-into-column; }
        Mod+Period { expel-window-from-column; }

        Mod+R       { switch-preset-column-width; }
        Mod+Shift+R { switch-preset-column-width-back; }
        Mod+F       { maximize-column; }
        Mod+Shift+F { fullscreen-window; }
        Mod+M       { maximize-window-to-edges; }
        Mod+Ctrl+F  { expand-column-to-available-width; }
        Mod+C       { center-column; }

        // Numpad rather than Minus/Equal: cz(qwerty) (see
        // input.keyboard.xkb.layout above) produces literal "minus" and
        // "equal" on different physical keys than "us" does (the "/" and
        // "-" keys respectively), which collides with niri's cross-layout
        // ASCII bind resolution and makes these jump around when
        // switching layouts. The numpad's own +/- keys have fixed
        // KP_Add/KP_Subtract keysyms that don't depend on the active
        // letter-layout at all - and the numpad otherwise goes unused.
        Mod+KP_Subtract { set-column-width "-10%"; }
        Mod+KP_Add      { set-column-width "+10%"; }

        Mod+V       { toggle-window-floating; }
        Mod+Shift+V { switch-focus-between-floating-and-tiling; }
        Mod+W       { toggle-column-tabbed-display; }

        Print      { screenshot; }
        Ctrl+Print { screenshot-screen; }
        Alt+Print  { screenshot-window; }

        Mod+Escape allow-inhibiting=false { toggle-keyboard-shortcuts-inhibit; }

        Mod+Shift+E     { quit; }
        Ctrl+Alt+Delete { quit; }

        Mod+Shift+P { power-off-monitors; }
    }
  '';
}
