#!/bin/bash
# app-novnc - a desktop in a browser tab, and the base image of OSP's desktop
# apps. The nginx gate listens on the one TCP port, and everything behind it
# is a Unix socket in the session directory.
#
#   $OSP_APP_BIND:$OSP_APP_PORT     nginx gate
#   $OSP_APP_SOCK_DIR/app.sock      websockify + noVNC static files
#   $OSP_APP_SOCK_DIR/vnc.sock      Xvnc (RFB)
#   $OSP_APP_SOCK_DIR/dbus.sock     the desktop's session bus
#
# The session, in order: the session directory; the hooks in
# /app/osp/session.d; X; the session bus; fluxbox, the session leader; the
# hooks in /app/osp/desktop.d (this image's: PCManFM's desktop if it is
# installed, the programs in /app/osp/start.txt, a terminal); websockify and
# the gate. An image built on this one adds hooks and a start.txt rather than
# a copy of this file (/app/osp/app-novnc.md says what a hook may rely on).
#
# Several processes, so the entrypoint stays and supervises them
# (web/supervise.sh) rather than exec'ing any one of them. bash, not sh, for
# `wait -n`.
set -eu
umask 077

# Bulk scratch directory. The scheduler usually hands us a TMPDIR pointing at a
# host path like /scratch/$USER/job.12345 -- and Apptainer does not necessarily
# bind it. Inside the container that path may not exist and the root
# filesystem is read-only, so `mkdir -p "$TMPDIR"` would die with "Read-only
# file system". Try the candidates in order and use the first one we can
# actually write to. Under the OSP run profile the app definition sets
# TMPDIR=<job directory>/tmp, which is bound and writable.
#
# Only bulk data goes here. Sockets and session state go in
# $OSP_APP_SOCK_DIR (created by session-env.sh under /tmp).
_pick_tmpdir() {
    for _d in "${TMPDIR:-}" /tmp "${HOME:-}"; do
        [ -n "$_d" ] || continue
        mkdir -p "$_d" 2>/dev/null || continue
        [ -w "$_d" ] || continue
        printf '%s' "$_d"
        return 0
    done
    return 1
}
_tmpdir_was="${TMPDIR:-}"
TMPDIR="$(_pick_tmpdir)" || {
    echo "[app] no writable scratch directory (tried TMPDIR, /tmp, HOME)" >&2
    exit 1
}
export TMPDIR
if [ -n "$_tmpdir_was" ] && [ "$_tmpdir_was" != "$TMPDIR" ]; then
    echo "[app] TMPDIR=$_tmpdir_was is not writable in this container; using $TMPDIR" >&2
fi

. /app/web/session-env.sh       # OSP_APP_PORT, OSP_APP_BIND, OSP_APP_TOKEN*, OSP_APP_SOCK_DIR
. /app/web/supervise.sh         # installs the cleanup trap before anything starts

: "${VNC_GEOMETRY:=1920x1080}"
# What the gate's /healthz asks websockify for: noVNC's client page.
export OSP_APP_HEALTH_PATH="${OSP_APP_HEALTH_PATH:-vnc.html}"

VNC_SOCK="$OSP_APP_SOCK_DIR/vnc.sock"
APP_SOCK="$OSP_APP_SOCK_DIR/app.sock"
DBUS_SOCK="$OSP_APP_SOCK_DIR/dbus.sock"

# The working directory: where the user's data is, where the desktop's
# programs and the terminal start. Under the run profile it is the job
# directory; the home directory is a small private one that holds programs'
# settings and does not outlive the session.
OSP_WORK_DIR="$PWD"
export OSP_WORK_DIR

# dbus and friends put their sockets here; it belongs to this session only.
XDG_RUNTIME_DIR="$OSP_APP_SOCK_DIR/run"
mkdir -p "$XDG_RUNTIME_DIR"
export XDG_RUNTIME_DIR

# Threads Mesa's software renderer (llvmpipe) draws with: the cores this job
# may use (nproc follows the scheduler's CPU binding), not every core of the
# node. A value the job sets is kept.
_cores="$(nproc 2>/dev/null)" || _cores=1
: "${LP_NUM_THREADS:=$_cores}"
export LP_NUM_THREADS

# HOME and XDG_CACHE_HOME: web/session-env.sh has already moved them off the
# image's /tmp defaults, per session.

# Every service below starts without OSP_APP_TOKEN in its environment
# (env -u): only the gate needs it, so the desktop, its terminal and anything
# the user runs never hold it.

# Session hooks: /app/osp/session.d/*.sh, sourced in name order, before
# anything starts: settings, files seeded into the working directory or the
# home. Whatever a hook exports reaches every program of the session.
for _osp_hook in /app/osp/session.d/*.sh; do
    [ -f "$_osp_hook" ] || continue
    cd "$OSP_WORK_DIR"
    # shellcheck source=/dev/null
    . "$_osp_hook"
done
cd "$OSP_WORK_DIR"

# X only creates /tmp/.X11-unix when it is running as root, which we never
# are. Under Docker the Dockerfile pre-creates it; under Apptainer /tmp is the
# session's own (with the run profile) or the node's (without), and this is
# the line that matters. 1777 explicitly: umask 077 would otherwise make it
# 0700, and on a node-shared /tmp every other user's X server needs it too.
[ -d /tmp/.X11-unix ] || mkdir -m 1777 /tmp/.X11-unix 2>/dev/null || true
# If another user made it with a narrower mode, every display would fail and
# the walk below would end in a misleading "no free X display". Say why now.
if [ ! -w /tmp/.X11-unix ]; then
    echo "[novnc] /tmp/.X11-unix is not writable for uid $(id -u); the X server cannot start." >&2
    ls -ld /tmp/.X11-unix >&2 2>/dev/null || true
    exit 1
fi

# The MIT-MAGIC-COOKIE, in the session directory (0600 under umask 077).
XAUTHORITY="$OSP_APP_SOCK_DIR/Xauthority"
export XAUTHORITY
: > "$XAUTHORITY"
XAUTH_COOKIE="$(od -An -tx1 -N16 /dev/urandom | tr -d ' \n')"

# Try one display number. Returns 0 and sets VNC_DISPLAY on success, with Xvnc
# registered as the first (stopped-last) critical service.
#
# Xvnc listens for RFB only on $VNC_SOCK (0600, in a 0700 directory):
# -rfbport -1 turns the TCP listener off. -nolisten tcp and -nolisten local:
# X clients use the filesystem socket /tmp/.X11-unix/X<n> and the cookie.
#
# -SecurityTypes None: no VNC password; the browser reaches Xvnc through the
# gate.
try_display() {
    local d=":$1" i
    xauth -f "$XAUTHORITY" add "$d" . "$XAUTH_COOKIE" 2>/dev/null || return 1
    rm -f "$VNC_SOCK"

    osp_start Xvnc -- env -u OSP_APP_TOKEN Xvnc "$d" \
        -rfbunixpath "$VNC_SOCK" -rfbunixmode 0600 \
        -rfbport -1 \
        -nolisten tcp -nolisten local \
        -SecurityTypes None \
        -geometry "$VNC_GEOMETRY" \
        -depth 24 \
        -auth "$XAUTHORITY" \
        -AlwaysShared \
        -desktop "${OSP_DESKTOP_NAME:-app-novnc}"
    local pid=$OSP_PID

    # Wait for the display and the RFB socket rather than sleeping and hoping.
    # Bail out early if Xvnc has already died -- the "display taken" case.
    for (( i = 0; i < 100; i++ )); do
        if DISPLAY="$d" xdpyinfo >/dev/null 2>&1 && [ -S "$VNC_SOCK" ]; then
            VNC_DISPLAY="$d"
            osp_register critical Xvnc "$pid" Xvnc
            return 0
        fi
        osp_alive "$pid" || break
        sleep 0.1
    done
    kill -TERM -- "-$pid" 2>/dev/null || true
    wait "$pid" 2>/dev/null || true
    return 1
}

# X display numbers are global to the node unless /tmp is private: the lock
# (/tmp/.X<n>-lock) and the socket (/tmp/.X11-unix/X<n>) live in /tmp. Walk
# :1, :2, ... until one takes. Under the run profile the first one always
# does. Setting VNC_DISPLAY explicitly demands that exact number.
if [ -n "${VNC_DISPLAY:-}" ]; then
    try_display "${VNC_DISPLAY#:}" || {
        echo "[novnc] display ${VNC_DISPLAY} is not available" >&2
        exit 1
    }
else
    _n=1
    until try_display "$_n"; do
        _n=$((_n + 1))
        [ "$_n" -le 64 ] || {
            echo "[novnc] no free X display between :1 and :64" >&2
            exit 1
        }
    done
fi

export DISPLAY="$VNC_DISPLAY"
echo "[novnc] Xvnc ready on $VNC_DISPLAY (rfb unix:$VNC_SOCK)"

# The session bus. GTK and Qt programs look for one, so the bus runs on a
# filesystem socket in the session directory (the image has no dbus-launch: no
# dbus-x11). Started after DISPLAY is set, because services
# it activates take their environment from it. A helper: without it the
# desktop still works.
osp_spawn helper dbus dbus-daemon -- env -u OSP_APP_TOKEN dbus-daemon --session --nofork \
    --address="unix:path=$DBUS_SOCK"
for (( _i = 0; _i < 50; _i++ )); do
    [ -S "$DBUS_SOCK" ] && break
    sleep 0.1
done
# The address is exported even if the bus did not come up: with no address at
# all, libdbus would try to autolaunch one, as above.
DBUS_SESSION_BUS_ADDRESS="unix:path=$DBUS_SOCK"
export DBUS_SESSION_BUS_ADDRESS
if [ -S "$DBUS_SOCK" ]; then
    echo "[desktop] session bus on unix:$DBUS_SOCK"
else
    echo "[desktop] no session bus; the desktop works without it" >&2
fi

# The window manager. fluxbox is the session leader: quitting it -- the menu's
# Log out (end-session), Exit, Ctrl+Alt+Delete -- is a normal log-out and ends
# the session with status 0. end-session finds it through leader.pid. Its own
# chatter (on a fresh home it lists every default it fills in, about 150
# lines, every session under the run profile) goes to a file in the session
# directory, not the job log.
osp_spawn leader fluxbox fluxbox -- env -u OSP_APP_TOKEN fluxbox -log "$OSP_APP_SOCK_DIR/fluxbox.log"
printf '%s\n' "$OSP_PID" > "$OSP_APP_SOCK_DIR/leader.pid"

# Desktop hooks: /app/osp/desktop.d/*.sh, sourced in name order, with
# DISPLAY, the session bus and the window manager running, each from the
# working directory. This image's own: 40-pcmanfm.sh (PCManFM's desktop, only
# if pcmanfm is installed), 60-start.sh (the programs in /app/osp/start.txt),
# 80-terminal.sh (a terminal). An image built on this one adds its own in
# 50-79.
for _osp_hook in /app/osp/desktop.d/*.sh; do
    [ -f "$_osp_hook" ] || continue
    cd "$OSP_WORK_DIR"
    # shellcheck source=/dev/null
    . "$_osp_hook"
done
cd "$OSP_WORK_DIR"

echo "[desktop] working directory: $OSP_WORK_DIR (save your work here)"
echo "[desktop] home             : $HOME (programs' settings; under the run profile it is"
echo "[desktop]                    private to this session and empty at the next start)"

# websockify serves the noVNC client AND bridges the websocket to Xvnc, Unix
# socket to Unix socket. Everything the browser fetches comes through the gate.
#
# Its TMPDIR is the session directory, not the job directory: websockify is
# Python and uses multiprocessing, whose default start method since Python
# 3.14 is a "forkserver" listening on a Unix socket in Python's temporary
# directory -- which follows TMPDIR, the job directory on shared storage under
# the run profile. websockify keeps no bulk data, so nothing is lost by keeping
# its temporary files in /tmp.
osp_spawn critical websockify websockify -- env -u OSP_APP_TOKEN TMPDIR="$OSP_APP_SOCK_DIR" websockify \
    --web=/usr/share/novnc \
    --unix-listen="$APP_SOCK" --unix-listen-mode=0600 \
    --unix-target="$VNC_SOCK"

# Do not start the gate until websockify is accepting connections, or the first
# request gets a 502.
_osp_i=0
until [ -S "$APP_SOCK" ] && python3 -c '
import socket, sys
s = socket.socket(socket.AF_UNIX)
s.settimeout(1)
s.connect(sys.argv[1])' "$APP_SOCK" 2>/dev/null; do
    _osp_i=$((_osp_i + 1))
    [ "$_osp_i" -lt 100 ] || { echo "[novnc] websockify did not start" >&2; exit 1; }
    sleep 0.1
done
echo "[novnc] websockify on unix:$APP_SOCK -> unix:$VNC_SOCK"

# The gate. token-gate.sh execs nginx, so the registered pid is nginx's.
osp_spawn critical gate nginx -- /app/web/token-gate.sh

osp_supervise
