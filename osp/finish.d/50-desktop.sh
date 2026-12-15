#!/bin/bash
# app-novnc's checks (run by /app/osp/finish-build.sh): what its entrypoint
# needs from the image, and the programs start.txt names. Prints what it
# finds; exits 1 when something is missing (finish-build.sh then counts a
# warning).
set -u
rc=0
miss() { printf '  missing: %s\n' "$*" >&2; rc=1; }
Xvnc -help 2>&1 | grep -q rfbunixpath \
    || miss "Xvnc with the rfbunixpath option (TigerVNC): no session will start"
websockify --help 2>&1 | grep -q -- '--unix-listen' \
    || miss "websockify with --unix-listen: no session will start"
for p in fluxbox xauth xdpyinfo python3; do
    command -v "$p" >/dev/null 2>&1 || miss "$p: no session will start"
done
command -v dbus-daemon >/dev/null 2>&1 || miss "dbus-daemon: the desktop's session bus will not start"
command -v xterm >/dev/null 2>&1 || command -v xfce4-terminal >/dev/null 2>&1 \
    || miss "a terminal (xterm or xfce4-terminal)"
ldconfig -p 2>/dev/null | grep -q 'libGLX_mesa\.so\.0' \
    || miss "Mesa's OpenGL (libglx-mesa0): programs that draw with OpenGL will not start"
ldconfig -p 2>/dev/null | grep -q 'libEGL_mesa\.so\.0' \
    || miss "Mesa's EGL (libegl-mesa0)"
if [ -f /app/osp/start.txt ]; then
    while read -r prog _; do
        [ -n "$prog" ] || continue
        command -v "$prog" >/dev/null 2>&1 || miss "start.txt: $prog is not installed: the desktop will not start it"
    done < /app/osp/start.txt
fi
for f in /app/osp/icons.d/*.desktop; do
    [ -f "$f" ] || continue
    grep -q '^Exec=' "$f" || miss "icons.d/${f##*/} has no Exec= line"
done
[ "$rc" = 0 ] && echo "[finish]      Xvnc, websockify, fluxbox, dbus-daemon, a terminal, Mesa"
exit "$rc"
