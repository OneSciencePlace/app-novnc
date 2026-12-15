# Building on app-novnc

app-novnc is the base image of OSP's desktop apps. An image built on it adds
its programs with a package list and a few small files, and the base starts
them on the desktop: the session, the gate and the desktop itself stay the
base's. This file is in the image, at `/app/osp/app-novnc.md`; how the build
tools work is in `/app/osp/README.md`.

```dockerfile
FROM ghcr.io/onescienceplace/app-novnc:<version>@sha256:<digest>
COPY . /tmp/osp/
RUN /app/osp/install.sh /tmp/osp
# your own build steps, if any (a download by checksum)
RUN /app/osp/finish-build.sh          # always the last line
```

## Your folder

| File or folder | What it does |
|---|---|
| `apt.txt` | Ubuntu 26.04 packages, by name: your program, and `pcmanfm` with an icon theme (`papirus-icon-theme`; Adwaita's are grey symbols) for a desktop with icons and a file manager |
| `start.txt` | the programs the desktop starts at every session, one per line, e.g. `octave --gui`. Each is in the desktop menu too |
| `desktop.d/` | hooks run once the desktop is up (below) |
| `session.d/` | hooks run before anything starts (below) |
| `menu.d/` | entries for the desktop menu, e.g. `50-octave` holding `[exec] (Octave) {octave --gui}` (fluxbox's menu syntax) |
| `icons.d/` | launchers (`.desktop` files) for icons on PCManFM's desktop, e.g. `50-octave.desktop` |

**`start.txt`**: a line's words are split on spaces and tabs, with no shell,
so quotes, `$` and the like reach the program as they are (`install.sh` warns
about them). `#` at the start of a line makes it a comment. Each program
starts in the working directory; closing it
leaves the desktop. The supervisor's launch check expects the first word's
file name: a program that has turned into another by then (a launcher that
starts the real program and exits) is stopped, with a line in the log. Start
such a program from a `desktop.d` hook instead, with the name it ends up with.

**Numbers.** Files run, and show, in the order of their names, `NN-name`.
app-novnc's own: `desktop.d/40-pcmanfm.sh`, `60-start.sh`, `80-terminal.sh`;
`icons.d/10-files.desktop`, `20-terminal.desktop`, `90-logout.desktop`;
`menu.d/05-start` (made from `start.txt`). **Yours: 50 to 79.** A file with
the same name as one of the base's replaces it, with a warning at build.

## Hooks

A hook is a bash file, `NN-name.sh`, sourced by the entrypoint (bash, with
`set -eu` and `umask 077`) from the working directory:

- `session.d/`: before X starts. For settings (environment variables, with
  `"${NAME:-default}"` so the job can still choose otherwise) and files
  seeded into the working directory or the home.
- `desktop.d/`: once the display, the session bus and the window manager are
  up. For starting a program with more than a line of `start.txt` can say.

How a hook is written is in `/app/osp/README.md`.

### What a hook may rely on (app-novnc 1.1.0)

| | |
|---|---|
| functions | `osp_spawn`, `osp_start`, `osp_register`, `osp_alive` (the kit's supervisor, `/app/web/supervise.sh`), `osp_secret_file` (`/app/web/session-env.sh`) |
| variables | `OSP_WORK_DIR` (the working directory), `OSP_APP_SOCK_DIR` (the session directory), `HOME`, `XDG_RUNTIME_DIR`, `TMPDIR`, `LP_NUM_THREADS` |
| in `desktop.d` also | `DISPLAY`, `DBUS_SESSION_BUS_ADDRESS` |

Nothing else of the entrypoint's is part of this list. It is versioned with
app-novnc: a MINOR release when it grows, a MAJOR one when something is taken
away.

Starting a program, as a helper (closing it leaves the desktop):

```bash
# desktop.d/50-paraview.sh
: "${VTK_SMP_MAX_THREADS:=$LP_NUM_THREADS}"
export VTK_SMP_MAX_THREADS
osp_spawn helper paraview paraview -- env -u OSP_APP_TOKEN paraview-desktop
```

`osp_spawn <role> <name> <program> -- <command>`: `<program>` is the name the
launch check expects (the kernel's name for the running program, its file
name, or a script's file name); roles are `helper`, `critical` (its exit ends
the session, status `1`) and `leader` (fluxbox is the base's: leave it).

## Settings

| Variable | Default | What it does |
|---|---|---|
| `VNC_GEOMETRY` | `1920x1080` | the size of the desktop, in pixels |
| `OSP_DESKTOP_NAME` | `app-novnc` | the desktop's name, which noVNC shows (an image sets it with `ENV`) |
| `OSP_DESKTOP_TERMINAL` | `1` | `0`: no terminal at the start |
| `OSP_SEED_DESKTOP` | `1` | `0`: leave `~/Desktop` alone (with PCManFM) |
| `LP_NUM_THREADS` | the job's cores (`nproc`) | threads Mesa's software OpenGL draws with |

## What the base has

TigerVNC, noVNC and websockify; fluxbox (its menu `/etc/X11/fluxbox/fluxbox-menu`,
which includes `/etc/X11/fluxbox/menu.d`; a click on the background, or a
right click or Control-click on the toolbar, opens it); xterm; the session bus
(`dbus-daemon`, on a socket in the session directory); Mesa's software
OpenGL; `wmctrl`; `end-session` (log out, after asking) and `osp-terminal`
(a terminal in the working directory). With `pcmanfm` installed, PCManFM's
defaults are `/etc/xdg/libfm/libfm.conf` and
`/etc/xdg/pcmanfm/default/pcmanfm.conf`.

`finish-build.sh` checks what the desktop needs (Xvnc, websockify, fluxbox,
the session bus, a terminal, Mesa), that each program in `start.txt` is
installed and each icon has an `Exec=` line.
