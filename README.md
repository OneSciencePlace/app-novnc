# app-novnc

A Linux desktop that runs in a container and shows up in a browser tab. It has
a small window manager (fluxbox) and a terminal (xterm), and nothing else: it
is the base image of OSP's desktop apps. An image built on it adds a graphical
program, such as ParaView, GNU Octave or an instrument's control software, with
a package list and the command that starts it, and that program becomes the
app.

This repository builds the image `ghcr.io/onescienceplace/app-novnc` and its
Apptainer copy, `ghcr.io/onescienceplace/app-novnc-sif`.

## Try it

You need Docker. In a terminal, from a folder you are happy to work in:

```bash
docker run --rm --user "$(id -u):$(id -g)" \
  -p 127.0.0.1:6080:6080 -e OSP_APP_BIND=0.0.0.0 \
  -v "$PWD:/data" \
  ghcr.io/onescienceplace/app-novnc:latest
```

`-v "$PWD:/data"` makes that folder the desktop's working directory, so what
you save there is still on your computer after the container stops.

Among the first lines it prints is one like this:

```
[session] entry path: /?token=3f9c…
```

Open `http://localhost:6080` followed by that path, for example
`http://localhost:6080/?token=3f9c…`. Use `localhost`, not your computer's
address. The desktop appears in the tab.

The token in that link is a password for this one session. The container made
it up because you did not give it one; anyone with the link can use the
desktop, so don't share it.

To stop, press Ctrl+C in the terminal, or log out of the desktop (below).

On a Mac with Apple Silicon, add `--platform linux/amd64`. The image is built
for Intel and AMD processors; under emulation it may fail to start.

## Using the desktop

- **Closing the tab does not end the session.** Open the same link again and
  your windows are where you left them. This is on purpose: a dropped
  connection should not cost you your work.
- **The desktop menu** opens with a click on the desktop's background, or a
  right click (on a Mac, Control and a click) on the bar at the bottom, which
  stays in view when windows cover the background.
- **The box at the bottom right** shows the session's time left, amber with
  10 minutes left and red with 2.
- **To end the session**, choose **End session** in that box, or **Log out**
  in the desktop menu, or send Ctrl+Alt+Del from noVNC's side menu (typed on
  your keyboard, your own computer may catch it first).
- **Save your work in the working directory**, where the terminal opens. The
  home directory is private to the session and starts empty each time.

## On OSP

On OSP you start the app from the portal, which runs the container on a
cluster or cloud machine and gives you a private `https://` link to the
desktop. You don't run any commands, and the link works only for your session.
Everything else above applies the same way.

To set the app up in a portal yourself, follow
[docs/osp-app-setup.md](docs/osp-app-setup.md). How OSP runs the image (the
run options, the token) is in [docs/osp-portal.md](docs/osp-portal.md).

## Make your own desktop app on this one

A desktop app is a small repository with this image as its base. You don't
copy or change this repository: the session, the gate and the desktop stay
app-novnc's, and a fix to them reaches your app when its first line names a
newer app-novnc.

1. `apt.txt`: your program's Ubuntu packages, for example `octave`.
2. `start.txt`: the command that starts it, for example `octave --gui`.
3. A `Dockerfile` of three steps, the same for every app:

   ```dockerfile
   FROM ghcr.io/onescienceplace/app-novnc:<version>@sha256:<digest>
   COPY . /tmp/osp/
   RUN /app/osp/install.sh /tmp/osp
   RUN /app/osp/finish-build.sh
   ```

4. Build and test it on your own computer:
   [docs/local-testing.md](docs/local-testing.md).

The details (hooks for more than a command, menu entries, desktop icons,
settings) are in [docs/build-your-own.md](docs/build-your-own.md).

## Settings

Set these with `-e NAME=value` (Docker) or `--env NAME=value` (Apptainer). On
OSP, put them in the app form's **Parameters** -> **Environment variables**
box, as `NAME=value` ([docs/osp-app-setup.md](docs/osp-app-setup.md)).

| Variable | Default | What it does |
|---|---|---|
| `VNC_GEOMETRY` | `1920x1080` | the size of the desktop, in pixels |
| `OSP_APP_PORT` | `6080` | the port the desktop is served on |
| `OSP_DESKTOP_TERMINAL` | `1` | `0`: no terminal at the start |
| `LP_NUM_THREADS` | the job's cores | threads the software OpenGL draws with |

The full list is in [docs/how-it-works.md](docs/how-it-works.md#variables).

## More documentation

| Document | For |
|---|---|
| [docs/build-your-own.md](docs/build-your-own.md) | making your own app from this one: your program, your packages, the command it runs |
| [docs/local-testing.md](docs/local-testing.md) | building the image and running it on your own computer, with Docker or Apptainer |
| [docs/osp-app-setup.md](docs/osp-app-setup.md) | setting the app up in an OSP portal, step by step |
| [docs/osp-portal.md](docs/osp-portal.md) | how OSP runs the image: the run options, the token, versions |
| [docs/how-it-works.md](docs/how-it-works.md) | how it works: the sockets, the session's processes |
| [OVERVIEW.md](OVERVIEW.md) | the short description shown to users |
| [app-kit](https://github.com/OneSciencePlace/app-kit) | the shared session files (`web/README.md`) |
| [app-template](https://github.com/OneSciencePlace/app-template) | the skeleton of a new OSP app |

## Files

| File | What it is |
|---|---|
| `Dockerfile` | the image: Ubuntu, TigerVNC, noVNC, websockify, fluxbox, xterm, the session bus, Mesa, and the shared session files and build tools from `app-kit` |
| `entrypoint.sh` | starts the desktop, the web bridge and the gate, runs the hooks, and watches them |
| `osp/` | this image's part of `/app/osp/`: its hook folders, its install step and checks, its desktop hooks and icons, and `app-novnc.md`, what images built on it may rely on |
| `config/` | the desktop's system defaults: fluxbox's menu, `end-session` (log out), `osp-terminal`, PCManFM's settings |
| `.github/workflows/build-and-push.yml` | builds the image and its `.sif` on every commit to `main` and every release; the same file in every `app-*` repository |
| `docs/` | the documentation above |
