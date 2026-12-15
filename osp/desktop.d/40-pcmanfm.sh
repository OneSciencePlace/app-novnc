# 40-pcmanfm.sh - app-novnc's desktop hook: PCManFM's desktop, if pcmanfm is
# installed (an image's apt.txt; with an icon theme such as
# adwaita-icon-theme). Without pcmanfm it does nothing, and fluxbox's plain
# background and menu are the desktop.
#
# PCManFM draws the background and the icons, and is the single instance
# that every later `pcmanfm` (a file window) hands its window to, over a
# socket in $XDG_RUNTIME_DIR. Its defaults are system files
# (/etc/xdg/libfm/libfm.conf, /etc/xdg/pcmanfm/default/pcmanfm.conf), never
# copied into the home.
#
# The icons: links in ~/Desktop to the launchers in /app/osp/icons.d (this
# image's Files, Terminal and Log out, and an image's own), in the order of
# their numbers. Links, so they follow the image (a persistent home keeps
# links, not old copies); only missing ones are made, so a file of the user's
# with the same name is kept, and a deleted icon comes back next session.
# OSP_SEED_DESKTOP=0 leaves ~/Desktop alone.
if command -v pcmanfm >/dev/null 2>&1; then
    if [ "${OSP_SEED_DESKTOP:-1}" != 0 ]; then
        if mkdir -p "$HOME/Desktop" 2>/dev/null; then
            _n=0
            for _f in /app/osp/icons.d/*.desktop; do
                [ -f "$_f" ] || continue
                _n=$((_n + 1))
                _l=${_f##*/}
                _l="$HOME/Desktop/osp-${_l#[0-9][0-9]-}"
                if [ ! -e "$_l" ] && [ ! -L "$_l" ]; then
                    # PCManFM orders the icons by date (pcmanfm.conf): each
                    # link gets a date of its own, in the launchers' order.
                    ln -s "$_f" "$_l" 2>/dev/null \
                        && touch -h -d "@$((946684800 + _n * 60))" "$_l" 2>/dev/null || true
                fi
            done
        else
            echo "[desktop] $HOME/Desktop cannot be made; no icons on the desktop" >&2
        fi
    fi
    osp_spawn helper desktop pcmanfm -- env -u OSP_APP_TOKEN pcmanfm --desktop --profile default
    for (( _i = 0; _i < 50; _i++ )); do
        compgen -G "$XDG_RUNTIME_DIR/pcmanfm-socket-*" >/dev/null && break
        sleep 0.1
    done
    echo "[desktop] PCManFM's desktop"
fi
