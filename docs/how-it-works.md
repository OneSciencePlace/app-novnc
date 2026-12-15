# How app-novnc works

The design of the image, for people changing it or building a desktop app from
it. The shared session files it uses (the gate, the session directory, the
supervisor) are described in
[app-kit's `web/README.md`](https://github.com/OneSciencePlace/app-kit/blob/main/web/README.md),
which is also in the image at `/app/web/README.md`.

## The shape

The nginx gate listens on the session's one TCP port; behind it, everything is
a Unix socket in the session directory, `$OSP_APP_SOCK_DIR`:

```
browser ──▶ $OSP_APP_BIND:$OSP_APP_PORT     the gate (nginx)
                       │
                       ▼
            $OSP_APP_SOCK_DIR/app.sock      websockify, and noVNC's web pages
                       │
                       ▼
            $OSP_APP_SOCK_DIR/vnc.sock      Xvnc (the X server), with fluxbox and xterm on it

            $OSP_APP_SOCK_DIR/dbus.sock     the desktop's session bus
```

## The session's processes

The session is several processes, so `entrypoint.sh` does not `exec` any of
them. It stays and watches them through the kit's `web/supervise.sh`:

| Process | Role | If it exits |
|---|---|---|
| Xvnc | the X server and VNC server, on `vnc.sock` | the session ends (`1`) |
| dbus-daemon | the session bus, on `dbus.sock`; a *helper* | nothing: the desktop works without it |
| fluxbox | the window manager; the session *leader* | logging out ends the session with `0`; dying, with `1` |
| websockify | serves noVNC and bridges its websocket to `vnc.sock` | the session ends (`1`) |
| nginx | the gate | the session ends (`1`) |
| xterm | a terminal; a *helper* | nothing: closing it is allowed |

An image built on this one adds its programs, as helpers, through
`start.txt` or its hooks, and with `pcmanfm` installed, PCManFM's desktop
(`osp/app-novnc.md`).

**The order of a session**: the session directory; the hooks in
`/app/osp/session.d`; X; the session bus; fluxbox; the hooks in
`/app/osp/desktop.d` (this image's: `40-pcmanfm.sh`, `60-start.sh`,
`80-terminal.sh`); websockify; the gate. Hooks are sourced, from the working
directory, under `set -eu`.

Each runs in its own process group, so stopping it stops whatever it started.
On SIGTERM the session ends `143` (SIGINT, `130`). Cleanup stops everything in
reverse order of starting, Xvnc last, then removes the session directory.
Output from each process reaches the job's stderr with a `[name] ` prefix;
fluxbox's own messages go to `fluxbox.log` in the session directory (about 150
lines on every start, as it fills in a fresh home's defaults).

## Design notes

**Unix sockets behind the gate.** Xvnc listens for VNC on
`$OSP_APP_SOCK_DIR/vnc.sock` (`-rfbunixpath`, and `-rfbport -1` for no TCP
port); websockify on `$OSP_APP_SOCK_DIR/app.sock` (`--unix-listen`). Xvnc
also runs `-nolisten tcp -nolisten local`, so X programs use the file socket
`/tmp/.X11-unix/X<n>` and the cookie in `$OSP_APP_SOCK_DIR/Xauthority`.

**The session directory.** `$OSP_APP_SOCK_DIR` is made by the kit's
`session-env.sh` with `mktemp -d` under `/tmp`. The gate's rendered
`nginx.conf`, the X cookie, the sockets and `XDG_RUNTIME_DIR` are all there;
large files go under `$TMPDIR` instead.

**websockify's temporary files** also go in the session directory (`TMPDIR`
for websockify only). It is written in Python, and since Python 3.14 its
multiprocessing starts a "forkserver" that listens on a Unix socket in the
temporary directory.

**No VNC password.** Xvnc runs `-SecurityTypes None`; the browser reaches it
through the gate.

**Readiness.** The gate's `/healthz` needs no token and answers `ok` (200)
once websockify answers on its socket, 503 before; nothing from the desktop
comes back through it. `OSP_APP_HEALTH_PATH=vnc.html` is what the gate asks
websockify for.

**Display numbers.** Under the run profile `/tmp` is the session's own and
display `:1` is always free. Without it, the X lock (`/tmp/.X<n>-lock`) and
socket (`/tmp/.X11-unix/X<n>`) are shared with every user of the machine, so
the entrypoint tries `:1`, `:2`, … up to `:64` until one works. Set
`VNC_DISPLAY` only to demand a particular number.

**The page that connects by itself.** noVNC's client is `vnc.html`, which
needs URL parameters to connect on its own, but the gate's first redirect
drops the URL's query. So the image has an `index.html` that redirects to
`vnc.html?autoconnect=true&resize=remote&reconnect=true`.

**`/tmp/.X11-unix`.** X makes this folder only when it runs as root, which it
never does here. The `Dockerfile` makes it for Docker; the entrypoint makes it
for Apptainer, with mode `1777` so that every user's X server can use it on a
shared `/tmp`. If it exists and is not writable, the entrypoint stops and says
so, rather than trying every display number and ending with a misleading "no
free X display".

**`HOME` and `XDG_CACHE_HOME`.** The image sets them to `/tmp` and
`/tmp/.cache`. Where those are still in effect, the kit's `session-env.sh`
moves them into the session (`HOME` into the session directory, the cache
under `$TMPDIR`), because on a shared `/tmp` they would belong to whichever
user ran first. A value the job sets itself is kept.

**The session bus on a file socket.** GTK and Qt programs look for a session
bus. The entrypoint starts `dbus-daemon` on `$OSP_APP_SOCK_DIR/dbus.sock` and
always exports `DBUS_SESSION_BUS_ADDRESS`; the image has no `dbus-launch` (no
`dbus-x11`). dbus-daemon needs a passwd entry for the session's account:
Apptainer makes one; under `docker run --user <uid>:<gid>` there is none
unless the group is `0` ([local-testing.md](local-testing.md#why---user)),
and the desktop then runs without a bus.

**Mesa.** OpenGL and EGL in software (llvmpipe), through Xvnc's GLX, for the
programs images built on this one add. `LP_NUM_THREADS` defaults to the cores
the job may use (`nproc`), not the node's.

**Websockets.** The gate uses HTTP/1.1 with the `Upgrade` and `Connection`
headers and a 24-hour read timeout. Without these, the noVNC page loads and
stays black.

**Scratch.** Large temporary files go to `$TMPDIR`, which the run profile
points at the job directory. A scheduler's `/scratch/$USER/job.N` may not be
bound into the container, so the entrypoint tries `$TMPDIR`, `/tmp` and
`$HOME` in turn and says on stderr which it used.

## Variables

| Variable | Default | Meaning |
|---|---|---|
| `OSP_APP_PORT` | `6080` | the one TCP port: the gate's |
| `OSP_APP_BIND` | `127.0.0.1` | the address the gate listens on; `0.0.0.0` only for a local `docker run -p`, or inside a Docker job's own network |
| `OSP_APP_TOKEN` | made up, and printed | the session's token, from the environment |
| `OSP_APP_TOKEN_NAME` | `token` | the URL parameter the token arrives in (`A-Z a-z 0-9 _`) |
| `OSP_APP_HEALTH_PATH` | `vnc.html` | what the gate's `/healthz` asks websockify for |
| `VNC_GEOMETRY` | `1920x1080` | the desktop's size |
| `VNC_DISPLAY` | not set | the X display number; not set, the entrypoint finds a free one |
| `OSP_APP_USER` | `ospuser` | the user name added under `docker run --user <uid>:0` ([local-testing.md](local-testing.md#why---user)) |
| `OSP_DESKTOP_NAME` | `app-novnc` | the desktop's name, shown by noVNC (an image built on this one sets it with `ENV`) |
| `OSP_DESKTOP_TERMINAL` | `1` | `0`: no terminal at the start |
| `OSP_SEED_DESKTOP` | `1` | with PCManFM: `0` leaves `~/Desktop` alone |
| `LP_NUM_THREADS` | the job's cores (`nproc`) | threads Mesa's software OpenGL draws with |

`OSP_APP_SOCK_DIR` is set by `session-env.sh`.
