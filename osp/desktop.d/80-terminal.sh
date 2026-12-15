# 80-terminal.sh - app-novnc's desktop hook: a terminal in the working
# directory: xfce4-terminal if it is installed, otherwise xterm. A helper:
# closing it leaves the desktop, and the menu (or the Terminal icon) opens
# another. OSP_DESKTOP_TERMINAL=0 starts none.
if [ "${OSP_DESKTOP_TERMINAL:-1}" != 0 ]; then
    if command -v xfce4-terminal >/dev/null 2>&1; then
        # Right of PCManFM's icons, so they stay in view.
        osp_spawn helper terminal xfce4-terminal -- env -u OSP_APP_TOKEN xfce4-terminal --disable-server \
            --working-directory="$OSP_WORK_DIR" --geometry=100x30+160+60
    else
        osp_spawn helper xterm xterm -- env -u OSP_APP_TOKEN xterm -geometry 100x30+80+60
    fi
fi
