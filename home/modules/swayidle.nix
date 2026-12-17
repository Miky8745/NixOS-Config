# Idle handling that Plasma's powerdevil used to provide: lock the session
# after inactivity, then turn the screens off, and always lock before suspend.
{ pkgs, ... }:

let
  # Guard against stacking a second lock surface if this fires while already
  # locked (e.g. idle timeout right after a manual lock). Must match by
  # process name (-x swaylock), not full command line (-f) - this swayidle
  # process's own argv contains the literal text "swaylock" (it's quoting
  # this very lockCmd as its own command argument), so `-f` would match
  # swayidle itself and always skip the lock. See niri/binds.nix's copy of
  # this lockCmd for the detailed story (that bug is what actually caused
  # "Super+L doesn't lock" under qylock).
  #
  # swaylock's -f (--daemonize) detaches into the background only once the
  # lock surface is actually up, so this returns promptly rather than
  # blocking until unlock - swayidle's unit uses `-w` (wait for command to
  # finish), a single-threaded wait, so any invocation that never returns
  # wedges swayidle's whole event loop, including its D-Bus listening,
  # until unlock. Relevant to every call site below that still uses this
  # (idle-timeout, after-resume) - before-sleep doesn't, see that event's
  # own comment for why.
  #
  # Retries for a couple seconds instead of firing swaylock once: niri's
  # ext-session-lock-v1 handling can reject a *new* lock request as "already
  # locked with an active client" for a brief moment after resume, even
  # though the old client is actually dead (confirmed via journalctl -
  # "Failed to lock session -- is another lockscreen running?" right after
  # an after-resume firing, with no swaylock process left for pgrep to have
  # matched beforehand). swaylock-effects treats that rejection as fatal
  # (exit(2), no retry of its own - see its main.c
  # ext_session_lock_v1_handle_finished), so a single attempt can silently
  # fail and leave the session fully unlocked right after resume - the
  # exact bug this file exists to prevent. `-f` returns as soon as the
  # child forks, before the async lock handshake with niri completes, so
  # its own exit status can't be used to detect that failure - only
  # whether a swaylock process is still alive a moment later can.
  # --image points at the same static wallpaper niri/default.nix's swaybg
  # line sets on the desktop (~/Background), so the lock screen looks like
  # a continuation of the desktop rather than a different surface - not
  # swaylock's old --screenshots, which grabbed a live screenshot of
  # whatever was on screen at lock time, leaving it fully readable (just
  # un-clickable) behind the lock surface. The --color/--ring-*/--inside-*
  # palette (wlogout's look, home/modules/wlogout/style.nix's dark slate
  # #1a1a1e/#383c4a) is still the fallback fill if the image fails to
  # load, and remains the indicator/ring/text theme regardless. No
  # --font/--timestr/--datestr overrides: those values need spaces (font
  # names, "%a, %x"-style formats), which this same lockCmd string can't
  # carry safely across all three call sites it's duplicated into -
  # home-manager's swayidle module wraps `command` in single quotes in its
  # generated config, niri/binds.nix's copy sits inside a double-quoted
  # KDL string, and either would truncate on an unescaped quote of the
  # same kind. Colors/geometry/the image path are plain single-token
  # arguments, so they're safe everywhere.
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
in
{
  services.swayidle = {
    enable = true;
    timeouts = [
      { timeout = 300; command = lockCmd; }
      { timeout = 600; command = "${pkgs.niri}/bin/niri msg action power-off-monitors"; }
    ];
    events = {
      # Deliberately NOT lockCmd. Historically (under qylock's old
      # Quickshell-based lock) this slot launching the lock screen raced the
      # kernel suspend call - GPU work from the lock screen's own video
      # background was still in flight when suspend froze the GPU
      # mid-commit. swaylock's solid-color background is cheap and does no
      # such GPU work, but there's no upside to re-adding lockCmd here:
      # after-resume below already re-asserts the lock as soon as the
      # screen comes back on. Blanking the
      # outputs is instant (no color fill, no scene load) and after-resume
      # below already re-asserts the real lock as soon as the screen comes
      # back on, so the screen is never left actually unlocked - just
      # briefly not-yet-relocked while the display itself is still off.
      before-sleep = "${pkgs.niri}/bin/niri msg action power-off-monitors";
      # Without this, resuming from suspend can leave the outputs in
      # whatever DPMS state they were last in instead of actually waking
      # up, so the (correctly locked) screen just stays dark/unresponsive.
      # Force the monitors back on and re-assert the lock (idempotent via
      # the pgrep guard, in case the lock surface itself didn't survive
      # the suspend/resume cycle) every time the system wakes up.
      after-resume = "${pkgs.niri}/bin/niri msg action power-on-monitors && " + lockCmd;
    };
  };
}
