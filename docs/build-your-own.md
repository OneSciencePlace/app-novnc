# Building your own desktop app on app-novnc

app-novnc is the base image of OSP's desktop apps. A desktop app of your own
is a small repository with app-novnc as its base: you list your program's
packages and the command that starts it, and app-novnc's build tools install
and check them. Everything about the session (the gate, the token, the
sockets, the desktop, logging out) stays app-novnc's, so you don't copy or
edit its files, and a fix to them reaches your app when your `Dockerfile`
names a newer app-novnc.

Since app-novnc `1.1.0`. Before that, desktop apps were copies of this
repository with their own entrypoint (app-novnc-paraview `6.2.1-osp1`,
app-object-detection-novnc-pcmanfm): they move onto the base at their next
release.

## The files

```
Dockerfile          (below; the same for every app)
.dockerignore       (copy this repository's)
apt.txt             your program's Ubuntu 26.04 packages, by name
start.txt           the command that starts it, one per line
desktop.d/          optional: hooks, for starting it in a way start.txt cannot say
session.d/          optional: hooks run before anything starts
menu.d/             optional: entries of your own for the desktop menu
icons.d/            optional: icons for PCManFM's desktop
.github/workflows/build-and-push.yml   (copy this repository's, unchanged)
```

```dockerfile
# The base: pin it by tag and the Docker image's digest (not the .sif's).
FROM ghcr.io/onescienceplace/app-novnc:<version>@sha256:<digest>
COPY . /tmp/osp/
RUN /app/osp/install.sh /tmp/osp
# Your own build steps, if you need any, go here: a program that is not an
# Ubuntu package (downloaded with ADD --checksum), data, a tutorial file.
RUN /app/osp/finish-build.sh
```

Name the repository `app-novnc-<software>`, with the program's own lowercase
name, for example `app-novnc-octave` (OSP's naming conventions, in
[osp-conventions](https://github.com/OneSciencePlace/osp-conventions)).

## Your program: `apt.txt` and `start.txt`

```
# apt.txt
octave
```

```
# start.txt
octave --gui
```

- **`apt.txt`** holds Ubuntu 26.04 package names (look them up on
  packages.ubuntu.com), one or more per line; `#` starts a comment. A program
  that needs OpenGL gets it from the base (Mesa's software renderer).
- **`start.txt`**: each line is a program the desktop starts at every
  session, in the working directory, and an entry in the desktop menu. The
  words are split on spaces, with no shell: no quotes, `$`, `|` or `&&` (the
  build warns about them). Closing the program leaves the desktop, and the
  menu starts it again.
- **Install everything at build time.** On a cluster the image is read-only
  and the machine is often offline, so nothing can be downloaded when the
  program first runs.
- **Files the user saves** belong in the working directory, where the program
  starts. The home directory is empty every session.

## More than a command: hooks

A hook is a small bash file, named `NN-name.sh`, that the desktop sources at
every session. Yours are numbered `50` to `79`. `desktop.d/` hooks run once
the desktop is up: start a program with settings of its own there.

```bash
# desktop.d/50-paraview.sh
: "${VTK_SMP_MAX_THREADS:=$LP_NUM_THREADS}"
export VTK_SMP_MAX_THREADS
osp_spawn helper paraview paraview -- env -u OSP_APP_TOKEN paraview-desktop
```

- **`osp_spawn helper <name> <program> -- <command>`** starts it under the
  session's supervisor. `<program>` is the name it runs under once started
  (`ps -o comm`, or its file name): the supervisor checks it, and stops a
  program that has turned into another (a launcher that starts the real
  program and exits).
- **A setting** is an environment variable with a default, written
  `: "${NAME:=default}"`, so the app definition can still choose; document it
  in your README. On OSP it is set in the app form's **Parameters** ->
  **Environment variables** box ([osp-app-setup.md](osp-app-setup.md)).
- `session.d/` hooks run before anything starts: settings, and files copied
  into the working directory (a course's material, say).

What a hook may rely on, the numbers app-novnc uses itself, and its settings
are in [osp/app-novnc.md](../osp/app-novnc.md) (in the image,
`/app/osp/app-novnc.md`). The rules every OSP hook follows, and what the
build tools check, are in the kit's
[osp/README.md](https://github.com/OneSciencePlace/app-kit/blob/main/osp/README.md)
(`/app/osp/README.md`).

## A desktop with icons and a file manager

Add `pcmanfm` and an icon theme to `apt.txt`
(`pcmanfm papirus-icon-theme`, say; with `adwaita-icon-theme` the icons are
grey symbols). The desktop then has icons for Files, Terminal and Log out,
and a file manager that opens on the working directory. Add icons of your
own in `icons.d/`, as launchers (`50-octave.desktop`), and entries for the
desktop menu in `menu.d/` (`50-octave`, holding
`[exec] (Octave) {octave --gui}`).

## Test it, publish it

1. Build and run it on your own computer, with Docker and then Apptainer
   under OSP's run profile: [local-testing.md](local-testing.md). Read the
   build's warnings (`install.sh`, `finish-build.sh`): most of them mean a
   program that will not start.
2. Put it on GitHub under `OneSciencePlace`: every push to `main` builds and
   publishes `ghcr.io/onescienceplace/<repository>` and its `.sif`.
3. Release it with a git tag, `v1.0.0` for the first, or your program's
   version and `-osp1` (`11.1.0-osp1`).
4. Write `README.md` and `OVERVIEW.md` to say what your app is.
5. Ask OSP staff to add it to the portal.

## Keeping up with app-novnc

Your app changes only when you change it. To take a newer app-novnc, change
the `FROM` line to its version and digest, rebuild and release: the build's
warnings say if one of your hooks or files now clashes with the base's.
