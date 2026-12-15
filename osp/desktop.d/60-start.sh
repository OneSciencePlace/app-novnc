# 60-start.sh - app-novnc's desktop hook: the programs in /app/osp/start.txt
# (an image's start.txt, put there by app-novnc's install step), each started
# as a helper in the working directory: closing one leaves the desktop, and
# the desktop menu starts it again. One program per line, its words split on
# spaces and tabs, with no shell. The launch check expects the first word's
# file name (`octave` for /usr/bin/octave); a program that turns into another
# by that check's time is stopped, with a line in the log: start it from a
# desktop.d hook with the name it ends up with.
if [ -f /app/osp/start.txt ]; then
    while IFS= read -r _line || [ -n "$_line" ]; do
        read -r -a _argv <<< "$_line"
        [ "${#_argv[@]}" -gt 0 ] || continue
        case ${_argv[0]} in \#*) continue ;; esac
        _prog=${_argv[0]##*/}
        if ! command -v "${_argv[0]}" >/dev/null 2>&1; then
            echo "[desktop] start.txt: ${_argv[0]} is not installed" >&2
            continue
        fi
        osp_spawn helper "${_prog//[!A-Za-z0-9_.-]/_}" "$_prog" -- env -u OSP_APP_TOKEN "${_argv[@]}"
        echo "[desktop] started: ${_argv[*]}"
    done < /app/osp/start.txt
fi
