# app-novnc: for OSP staff

What OSP staff test and validate before OSP offers this image, and when. The
procedures are in OSP's internal `osp-ops` repository
(`runbooks/validate-system.md`, with the scripts in `tools/`); this page has
what is particular to this image. How OSP runs the image is in
[osp-portal.md](osp-portal.md); how to set it up in the portal, in
[osp-app-setup.md](osp-app-setup.md).

## Validation

An interactive app is offered on a system only when three validations pass,
each recorded in OSP's internal `osp-ops` repository
(`inventory/validations.yml`):

| Part | What it shows | When |
|---|---|---|
| A, the system | the profile keeps a session's private places private there | per system, and after a change to its runtime or kernel |
| B, the image | the image keeps everything there, apart from its one authenticated listener, and starts, stops and cleans up properly | every new digest |
| C, the pairing | this image works on that system, through the Satellite proxy | after either side changes |

Where sessions share an account, users are told so (the notice is in
`CONVENTIONS.md` §2a).

## Testing before a release

This repository has no tests of its own beyond running it
([local-testing.md](local-testing.md)). Part B runs from an `osp-ops` checkout,
on the branch image (`sha-<short>`) and again on the release:

```bash
bash tools/validate.sh app --kind desktop \
  --image ghcr.io/onescienceplace/app-novnc-sif:<tag> \
  --by "<your name>"
```

The order of a release, and what every repository runs: `osp-ops`,
`runbooks/validate-system.md`, "What to run, per repository".

## Images built on this one

A desktop app built `FROM` this image, or copied from this repository, has its
own digest and its own validation. A new `app-novnc` release does not reach it
until it is rebuilt.
