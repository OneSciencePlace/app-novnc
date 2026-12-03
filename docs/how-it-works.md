# How app-novnc works

The design of the image, for people changing it or building a desktop app from
it. The shared session files it uses (the gate, the session directory, the
supervisor) are described in
[app-template's `web/README.md`](https://github.com/OneSciencePlace/app-template/blob/main/web/README.md),
which is also in the image at `/app/web/README.md`.

## The shape

VNC has no way to check a token in a URL, so the nginx gate in front of it
owns the one TCP port, and everything behind the gate is a Unix socket in the
session's private directory, `$OSP_APP_SOCK_DIR`:

```
browser ──▶ $OSP_APP_BIND:$OSP_APP_PORT     nginx gate: token → cookie, or 403
                       │
                       ▼
            $OSP_APP_SOCK_DIR/app.sock      websockify, and noVNC's web pages
                       │
                       ▼
            $OSP_APP_SOCK_DIR/vnc.sock      Xvnc (the X server), with fluxbox and xterm on it
```

Every interactive OSP app has this shape: the app on a Unix socket, the gate
in front.

## The session's processes

The session is five processes, so `entrypoint.sh` does not `exec` any of them.
It stays and watches them through the kit's `web/supervise.sh`:

| Process | Role | If it exits |
|---|---|---|
| Xvnc | the X server and VNC server, on `vnc.sock` | the session ends (`1`) |
| fluxbox | the window manager; the session *leader* | logging out ends the session with `0`; dying, with `1` |
| websockify | serves noVNC and bridges its websocket to `vnc.sock` | the session ends (`1`) |
| nginx | the gate | the session ends (`1`) |
| xterm | a terminal; a *helper* | nothing: closing it is allowed |

Each runs in its own process group, so stopping it stops whatever it started.
On SIGTERM the session ends `143` (SIGINT, `130`). Cleanup stops everything in
reverse order of starting, Xvnc last, then removes the session directory.
Output from each process reaches the job's stderr with a `[name] ` prefix;
fluxbox's own messages go to `fluxbox.log` in the session directory (about 150
lines on every start, as it fills in a fresh home's defaults).

Every process except the gate starts with `env -u OSP_APP_TOKEN`, so the
desktop, its terminal and whatever the user runs never hold the token.

## Design notes

**One TCP listener, on loopback.** Only the gate has a TCP port, and it binds
`127.0.0.1`, where the launcher's reverse SSH tunnel connects. websockify and
Xvnc have no TCP port at all: under Apptainer the container shares the node's
network, so a port on loopback would be reachable by every other process on
the node, token or no token.

**Behind the gate, Unix sockets only.** Xvnc listens for VNC on
`$OSP_APP_SOCK_DIR/vnc.sock` (`-rfbunixpath`, and `-rfbport -1` for no TCP
port); websockify on `$OSP_APP_SOCK_DIR/app.sock` (`--unix-listen`). Both are
`0600` in a `0700` directory. Xvnc also runs `-nolisten tcp -nolisten local`.
The second removes the X server's *abstract* socket, which lives in the shared
network namespace, not in `/tmp`, and would be reachable from other sessions
even with a private `/tmp`. X programs use the file socket
`/tmp/.X11-unix/X<n>` and the cookie in `$OSP_APP_SOCK_DIR/Xauthority`.

**The session directory.** `$OSP_APP_SOCK_DIR` is made by the kit's
`session-env.sh` with `mktemp -d` under `/tmp`, never under `$TMPDIR`: under
the run profile `/tmp` is private to the session, while `$TMPDIR` is the job
directory on shared storage. The gate's rendered `nginx.conf` (which holds the
token), the X cookie, the sockets and `XDG_RUNTIME_DIR` are all there.

**websockify's temporary files** also go in the session directory (`TMPDIR`
for websockify only). It is written in Python, and since Python 3.14 its
multiprocessing starts a "forkserver" that listens on a Unix socket in the
temporary directory, which must not be the job directory.

**No VNC password, on purpose.** Xvnc runs `-SecurityTypes None`. No one
outside the session can reach its socket, and a password file would be
readable by the same account that could read the token anyway. The gate is the
authentication.

**Readiness.** The gate's `/healthz` needs no token and answers `ok` (200)
once websockify answers on its socket, 503 before; nothing from the desktop
comes back through it. `OSP_APP_HEALTH_PATH=vnc.html` is what the gate asks
websockify for.

**Display numbers.** Under the run profile `/tmp` is private and display `:1`
is always free. Without it, the X lock (`/tmp/.X<n>-lock`) and socket
(`/tmp/.X11-unix/X<n>`) are shared with every user of the machine, so the
entrypoint tries `:1`, `:2`, … up to `:64` until one works. Set `VNC_DISPLAY`
only to demand a particular number.

**The page that connects by itself.** noVNC's client is `vnc.html`, which
needs URL parameters to connect on its own, but the gate drops the URL's query
after it swaps the token for a cookie. So the image has an `index.html` that
redirects to `vnc.html?autoconnect=true&resize=remote&reconnect=true`.

**`/tmp/.X11-unix`.** X makes this folder only when it runs as root, which it
never does here. The `Dockerfile` makes it for Docker; the entrypoint makes it
for Apptainer, with mode `1777` so that on a shared `/tmp` it never locks other
users out. If it exists and is not writable, the entrypoint stops and says so,
rather than trying every display number and ending with a misleading "no free
X display".

**`HOME` and `XDG_CACHE_HOME`.** The image sets them to `/tmp` and
`/tmp/.cache`. Where those are still in effect, the kit's `session-env.sh`
moves them into the session (`HOME` into the session directory, the cache
under `$TMPDIR`), because on a shared `/tmp` they would belong to whichever
user ran first. A value the job sets itself is kept.

**Websockets.** The gate uses HTTP/1.1 with the `Upgrade` and `Connection`
headers and a 24-hour read timeout. Without these, the noVNC page loads and
stays black.

**Scratch.** Large temporary files go to `$TMPDIR`, which the run profile
points at the job directory. The entrypoint does not trust an inherited
`$TMPDIR` (a scheduler's `/scratch/$USER/job.N` may not be bound into the
container): it tries `$TMPDIR`, `/tmp` and `$HOME` in turn and says on stderr
which it used. Never bind a scratch *parent* such as `/scratch` to fix this:
that shows the session every other job directory of the same account.

## Variables

| Variable | Default | Meaning |
|---|---|---|
| `OSP_APP_PORT` | `6080` | the one TCP port: the gate's |
| `OSP_APP_BIND` | `127.0.0.1` | the address the gate listens on; `0.0.0.0` only for a local `docker run -p`, or inside a Docker job's own network |
| `OSP_APP_TOKEN` | made up, and printed | the session's secret; from the environment only, never a command-line argument |
| `OSP_APP_TOKEN_NAME` | `token` | the URL parameter the token arrives in (`A-Z a-z 0-9 _`) |
| `OSP_APP_HEALTH_PATH` | `vnc.html` | what the gate's `/healthz` asks websockify for |
| `VNC_GEOMETRY` | `1920x1080` | the desktop's size |
| `VNC_DISPLAY` | not set | the X display number; not set, the entrypoint finds a free one |
| `OSP_APP_USER` | `ospuser` | the user name added under `docker run --user <uid>:0` ([local-testing.md](local-testing.md#why---user)) |

`OSP_APP_SOCK_DIR` is set by `session-env.sh`, never by whoever starts the
container.
