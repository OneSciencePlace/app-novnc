# app-novnc

A Linux desktop that runs in a container and shows up in a browser tab. It has
a small window manager (fluxbox) and a terminal (xterm), and nothing else: it
is the starting point for desktop apps on OSP. Install a graphical program on
top of it, such as ParaView, VMD or an instrument's control software, and that
program becomes the app.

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
- **To end the session, log out:** right-click the desktop background and
  choose **Exit** (it may be in a *fluxbox* submenu), or send Ctrl+Alt+Del
  from noVNC's side menu (typed on your keyboard, your own computer may catch
  it first).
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

## Make your own desktop app from this one

1. Make a copy of this repository.
2. In the `Dockerfile`, install your program next to the existing packages.
3. In `entrypoint.sh`, start your program in place of `fluxbox` and `xterm`
   (or next to them). One line does it:

   ```bash
   osp_spawn leader paraview paraview -- env -u OSP_APP_TOKEN paraview
   ```

4. Build and test it on your own computer:
   [docs/local-testing.md](docs/local-testing.md).

Each step in detail, including which programs work this way and why the token
is removed from your program's environment:
[docs/build-your-own.md](docs/build-your-own.md).

## Settings

Set these with `-e NAME=value` (Docker) or `--env NAME=value` (Apptainer). On
OSP, put them in the app form's **Parameters** -> **Environment variables**
box, as `NAME=value` ([docs/osp-app-setup.md](docs/osp-app-setup.md)).

| Variable | Default | What it does |
|---|---|---|
| `VNC_GEOMETRY` | `1920x1080` | the size of the desktop, in pixels |
| `OSP_APP_PORT` | `6080` | the port the desktop is served on |

The full list is in [docs/how-it-works.md](docs/how-it-works.md#variables).

## More documentation

| Document | For |
|---|---|
| [docs/build-your-own.md](docs/build-your-own.md) | making your own app from this one: your program, your packages, the command it runs |
| [docs/local-testing.md](docs/local-testing.md) | building the image and running it on your own computer, with Docker or Apptainer |
| [docs/osp-app-setup.md](docs/osp-app-setup.md) | setting the app up in an OSP portal, step by step |
| [docs/osp-portal.md](docs/osp-portal.md) | how OSP runs the image: the run options, the token, versions |
| [docs/osp-staff.md](docs/osp-staff.md) | for OSP staff: testing and validation before a release |
| [docs/how-it-works.md](docs/how-it-works.md) | the design: the gate, the sockets, the session's processes |
| [OVERVIEW.md](OVERVIEW.md) | the short description shown to users |
| [app-template](https://github.com/OneSciencePlace/app-template) | the shared session files (`web/README.md`) and the rules every OSP app follows (`CONVENTIONS.md`) |

## Files

| File | What it is |
|---|---|
| `Dockerfile` | the image: Ubuntu, TigerVNC, noVNC, websockify, fluxbox, xterm, and the shared session files from `app-kit` |
| `entrypoint.sh` | starts the desktop, the web bridge and the gate, and watches them |
| `.github/workflows/build-and-push.yml` | builds the image and its `.sif` on every commit to `main` and every release; the same file in every `app-*` repository |
| `docs/` | the documentation above |
