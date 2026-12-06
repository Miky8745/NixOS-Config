# Power menu launched by waybar's power button and by the hardware power
# key (home/modules/waybar.nix, home/modules/niri.nix's XF86PowerOff bind),
# so both open this instead of shutting the machine down directly.
#
# Layout adapted from mylinuxforwork/dotfiles' wlogout config
# (https://github.com/mylinuxforwork/dotfiles/tree/main/dotfiles/.config/wlogout):
# same five actions (lock/suspend/logout/reboot/shutdown, no hibernate),
# plus a sixth "cancel" button (action is a no-op - wlogout always closes
# itself and runs the clicked button's action, in that order, so a no-op
# action is all "just close the menu" needs) to fill the 2x3 grid's
# otherwise-empty last slot. That slot being empty also wasn't just a
# cosmetic gap: wlogout has a bug where an incomplete last grid row causes
# one GTK_IS_LABEL assertion failure per missing slot (verified directly -
# 5 buttons at 3-per-row logs one, 4 at 2-per-row or 6 at 3-per-row logs
# none) since it iterates the full rectangular grid including slots with
# no real button. Harmless (GTK assertions don't crash wlogout, they just
# skip that call), but six buttons sidesteps it entirely too.
#
# The module is invoked with `-b 3` (buttons-per-row) wherever it's
# launched, so these six lay out as two clean rows of three rather than
# whatever wlogout's own automatic column count would have picked.
#
# Icons/CSS theme live in style.nix.
{ pkgs, ... }:

let
  # Same guarded lock command as niri/binds.nix's Mod+L bind and
  # swayidle.nix's idle-timeout/after-resume hooks - duplicated here
  # (rather than imported) because wlogout's layout actions are plain
  # shell strings with no access to niri/binds.nix's `let`. See
  # niri/binds.nix for why pgrep must match by process name (-x), not
  # command line.
  # Themed to match this module's own wlogout look (style.nix's dark slate
  # #1a1a1e/#383c4a palette) instead of --screenshots: see niri/binds.nix's
  # copy of this lockCmd for why that flag got dropped (it showed the live
  # desktop behind the lock surface instead of hiding it) and why no
  # --font/--timestr/--datestr overrides are set here either (those need
  # spaces, which this duplicated string can't carry safely across every
  # call site it's copied into).
  lockCmd = "${pkgs.procps}/bin/pgrep -x swaylock"
    + " || ${pkgs.swaylock-effects}/bin/swaylock -f --clock --indicator"
    + " --indicator-radius 120 --indicator-thickness 10 --fade-in 0.3"
    + " --color 1a1a1e"
    + " --ring-color 383c4a --ring-clear-color 383c4a --ring-ver-color 7cafc2 --ring-wrong-color e06c75"
    + " --inside-color 383c4acc --inside-clear-color 383c4acc --inside-ver-color 2d3f4acc --inside-wrong-color 4a2e32cc"
    + " --line-color 00000000 --separator-color 00000000"
    + " --text-color ffffff --text-caps-lock-color e06c75"
    + " --key-hl-color 7cafc2 --bs-hl-color e06c75";
in
{
  imports = [ ./style.nix ];

  programs.wlogout = {
    enable = true;

    layout = [
      { label = "lock"; action = lockCmd; text = "Lock"; keybind = "l"; }
      # Was briefly repointed to poweroff while suspend appeared to hang
      # unrecoverably - root cause turned out to be swayidle.nix's
      # before-sleep hook racing the kernel suspend call with GPU work
      # (see that file's comment), now fixed at the source. Real suspend
      # restored.
      { label = "suspend"; action = "${pkgs.systemd}/bin/systemctl suspend"; text = "Sleep"; keybind = "u"; }
      { label = "logout"; action = "${pkgs.niri}/bin/niri msg action quit -s"; text = "Log Out"; keybind = "e"; }
      { label = "reboot"; action = "${pkgs.systemd}/bin/systemctl reboot"; text = "Restart"; keybind = "r"; }
      { label = "shutdown"; action = "${pkgs.systemd}/bin/systemctl poweroff"; text = "Shut Down"; keybind = "s"; }
      { label = "cancel"; action = "${pkgs.coreutils}/bin/true"; text = "Cancel"; keybind = "c"; }
    ];
  };
}
