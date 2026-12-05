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
  lockCmd = "for _ in 1 2 3 4 5; do "
    + "${pkgs.procps}/bin/pgrep -x swaylock >/dev/null && break; "
    + "${pkgs.swaylock-effects}/bin/swaylock -f --screenshots --clock --indicator; "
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
      # mid-commit. swaylock's --screenshots is a cheap static capture with
      # no such GPU work, but there's no upside to re-adding lockCmd here:
      # after-resume below already re-asserts the lock as soon as the
      # screen comes back on. Blanking the
      # outputs is instant (no decode, no scene load) and after-resume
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
