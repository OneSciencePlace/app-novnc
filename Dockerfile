# The shared session files (web/: the session contract, the token gate, the
# supervisor) and the build tools (osp/: install.sh, finish-build.sh) come
# from the kit image, app-kit, rather than copies kept in this repository: a
# fix to them reaches this image by bumping this line.
FROM ghcr.io/onescienceplace/app-kit:sha-8d20b55@sha256:952150d50f5ccf7701cb867aaf56e08e0a1e46bb6a7280989358959d6b7839df AS kit

FROM ubuntu:26.04@sha256:a8417def3fc37c2d8cf513fe69ef871d415a45a27847779fae461c5047710edd

ENV DEBIAN_FRONTEND=noninteractive

# Xvnc (the X server), noVNC (the browser client), websockify (the bridge
# between them), a small window manager, and the gate's two dependencies.
# bash is the entrypoint's shell (web/supervise.sh needs `wait -n`); it is in
# the base image already and listed so that stays true.
#
# feh is not optional scenery: fluxbox's default style carries a `background:`
# directive, which makes it shell out to fbsetbg, which needs one of feh /
# Esetroot / display / hsetroot to exist. With none of them installed fbsetbg
# pops its complaint up as an xmessage dialog ON THE DESKTOP -- the first
# thing a user sees through noVNC.
#
# For the programs images built on this one add:
#   - Mesa: OpenGL and EGL in software (llvmpipe), through Xvnc's GLX.
#   - dbus-daemon: the session bus, on a socket in the session directory (the
#     entrypoint). Not dbus-x11: the entrypoint starts the bus itself.
#   - wmctrl: for hooks that place or maximize a program's window.
RUN apt-get update && apt-get install -y --no-install-recommends \
        ca-certificates bash \
        tigervnc-standalone-server tigervnc-common xauth \
        novnc websockify \
        fluxbox xterm x11-utils feh wmctrl \
        nginx-light gettext-base \
        dbus-daemon \
        libgl1 libglx-mesa0 libgl1-mesa-dri libegl1 libegl-mesa0 libopengl0 \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /app

# noVNC's landing page is vnc.html and it needs query parameters to connect on
# its own. The gate strips the query string after the token exchange, so bake
# the parameters into an index page instead of relying on the URL.
RUN printf '%s\n' \
      '<!doctype html><title>Remote desktop</title>' \
      '<meta http-equiv="refresh" content="0; url=vnc.html?autoconnect=true&resize=remote&reconnect=true">' \
      > /usr/share/novnc/index.html

# The X server needs this to exist before it can create its socket, and it
# will not create it itself as a non-root user.
RUN mkdir -p /tmp/.X11-unix && chmod 1777 /tmp/.X11-unix

# The desktop, all of it system defaults, none of it copied into the home:
#   - fluxbox's menu: the programs of an image's start.txt and its own entries
#     (/etc/X11/fluxbox/menu.d), Terminal, Log out. A user's own
#     ~/.fluxbox/menu, made on first start, includes this file, so a change
#     here reaches persistent homes too.
#   - a left click on the background opens the menu too (fluxbox's default
#     only hides it): from a Mac trackpad, a right click often does not reach
#     the desktop through noVNC. And a right click, or Control and a click, on
#     the toolbar at the bottom opens it: a maximized window, or PCManFM's
#     desktop, hides the background, and the toolbar is always in view.
#     ~/.fluxbox/keys is a copy of this file made on first start, so a home
#     made before this change keeps its own bindings.
#   - end-session: Log out, after asking. osp-terminal: a terminal in the
#     working directory, for the menu and the Terminal icon.
#   - PCManFM's defaults, used only by images that install pcmanfm.
COPY config/fluxbox-menu /etc/X11/fluxbox/fluxbox-menu
COPY config/end-session config/osp-terminal /usr/local/bin/
COPY config/libfm.conf /etc/xdg/libfm/libfm.conf
COPY config/pcmanfm.conf /etc/xdg/pcmanfm/default/pcmanfm.conf
RUN sed -i 's/^OnDesktop Mouse1 :HideMenus$/OnDesktop Mouse1 :RootMenu\nOnDesktop Control Mouse1 :RootMenu/' /etc/X11/fluxbox/keys \
    && grep -qx 'OnDesktop Mouse1 :RootMenu' /etc/X11/fluxbox/keys \
    && printf '%s\n' 'OnToolbar Mouse3 :RootMenu' 'OnToolbar Control Mouse1 :RootMenu' >> /etc/X11/fluxbox/keys \
    && mkdir -p /etc/X11/fluxbox/menu.d \
    && chmod 0755 /etc/X11/fluxbox/menu.d /etc/xdg/libfm /etc/xdg/pcmanfm /etc/xdg/pcmanfm/default \
    && chmod 0644 /etc/X11/fluxbox/fluxbox-menu /etc/xdg/libfm/libfm.conf /etc/xdg/pcmanfm/default/pcmanfm.conf \
    && chmod 0755 /usr/local/bin/end-session /usr/local/bin/osp-terminal

# Read-only .sif, run as the invoking user: everything writable lives in /tmp
# or the working directory. XDG_RUNTIME_DIR is not set here: the entrypoint
# puts it inside the session directory. LANG: GTK and Qt programs want a
# UTF-8 locale.
ENV HOME=/tmp \
    XDG_CACHE_HOME=/tmp/.cache \
    LANG=C.UTF-8

# The nginx gate listens on OSP_APP_PORT, and websockify behind it on a Unix
# socket.
# OSP_APP_TOKEN_NAME is deliberately NOT an ENV here. Its value is a parameter
# name, not a secret, but BuildKit's SecretsUsedInArgOrEnv check matches on
# the word TOKEN and warns. web/session-env.sh already defaults it to `token`.
# OSP_APP_BIND defaults to 127.0.0.1 in web/session-env.sh; a local
# `docker run -p` needs -e OSP_APP_BIND=0.0.0.0.
ENV OSP_APP_PORT=6080 \
    VNC_GEOMETRY=1920x1080
# VNC_DISPLAY is deliberately unset: entrypoint.sh walks :1, :2, ... for a
# free one, because display numbers are global to the node when /tmp is
# shared. Set it at run time only to demand a specific number.
EXPOSE 6080

# /etc/passwd group-writable so entrypoint can add an entry for the runtime uid
# when run as `--user "$(id -u):0"`. Harmless otherwise, and read-only under
# Apptainer, which supplies the entry itself.
RUN chmod g=u /etc/passwd /etc/group

# The kit: the session files, and the build tools that this image's last line
# and every image built on it run (/app/osp/README.md). Then this image's own
# parts of /app/osp (/app/osp/app-novnc.md): its hook folders (hook-dirs), its
# install step (start.txt) and checks, its desktop hooks (PCManFM's desktop,
# the start.txt programs, a terminal) and the desktop's icons.
COPY --from=kit /app/web/ /app/web/
COPY --from=kit /app/osp/ /app/osp/
COPY osp/ /app/osp/
COPY entrypoint.sh /app/entrypoint.sh
# Explicit modes. COPY preserves the build context's permissions, so a checkout
# made under a restrictive umask yields 0600/0700 files that the runtime user --
# `docker run --user`, or any user at all under Apptainer -- cannot even read.
# Git only tracks the exec bit, so this is not something the repo can guarantee.
# The kit's files arrive with their modes set.
RUN mkdir -p /app/osp/session.d \
    && chmod -R a+rX /app \
    && chmod 0755 /app/entrypoint.sh /app/osp/icons.d/*.desktop

# /data is a mount point. Make it writable by whoever runs the container, so a
# run without a bind mount still works for a non-root user.
RUN mkdir -p /data && chmod 1777 /data

# Last: this image's checks (Xvnc, websockify, the session bus, Mesa) and the
# kit's, the hooks parse, the record of this image's own files
# (/app/osp/manifest.sha256), and setuid and setgid bits stripped. Warnings
# only, never a failed build.
RUN /app/osp/finish-build.sh --record-base

WORKDIR /data

ENTRYPOINT ["/app/entrypoint.sh"]
