#!/bin/bash
# app-novnc's install step (run by /app/osp/install.sh with the image's
# folder): start.txt, the programs the desktop starts at every session, to
# /app/osp/start.txt, and a menu entry for each in fluxbox's menu
# (/etc/X11/fluxbox/menu.d/05-start). One program per line, its command words
# split on spaces and tabs, with no shell: quotes, $ and the like are passed
# as they are. '#' at the start of a line makes it a comment. Anything more
# (a setting, a working folder of its own) is a desktop.d hook.
set -eu
src="$1/start.txt"
[ -f "$src" ] || exit 0
warn() { printf 'install.sh: WARNING: start.txt: %s\n' "$*" >&2; }

lines=$(tr -d '\r' < "$src" | sed -e '/^[[:space:]]*#/d' -e '/^[[:space:]]*$/d')
printf '%s\n' "$lines" | while IFS= read -r line; do
    [ -n "$line" ] || continue
    case $line in
        *[\"\'\$\`\;\|\&\<\>\(\)\\]*)
            warn "'$line': start.txt is not read by a shell, so quotes and the characters \$ \` ; | & < > ( ) \\ are passed to the program as they are; use a desktop.d hook for a shell command" ;;
    esac
done
printf '%s\n' "$lines" > /app/osp/start.txt
chmod 0644 /app/osp/start.txt

mkdir -p /etc/X11/fluxbox/menu.d
{
    echo "# Made by app-novnc's install step from start.txt; replaced at each build."
    printf '%s\n' "$lines" | while IFS= read -r line; do
        read -r prog _ <<< "$line"
        [ -n "$prog" ] || continue
        printf '[exec] (%s) {%s}\n' "${prog##*/}" "$line"
    done
} > /etc/X11/fluxbox/menu.d/05-start
chmod 0644 /etc/X11/fluxbox/menu.d/05-start
echo "[install] start.txt: $(printf '%s\n' "$lines" | grep -c .) program(s), each with a menu entry"
