#!/bin/bash
# app-novnc's install step: the desktop icons (/app/osp/icons.d, launchers
# for PCManFM's desktop) executable, as PCManFM wants a launcher it starts
# without asking.
set -eu
for f in /app/osp/icons.d/*.desktop; do
    [ -f "$f" ] && chmod 0755 "$f"
done
exit 0
