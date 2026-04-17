This repository contains a command-line utility that limits the battery charging level of Apple Silicon MacBooks.

## Project structure

- `./battery.sh` is the main CLI binary used under the hood
- `./setup.sh` installs the current repository checkout locally
- `./update.sh` documents that network-based updates are intentionally disabled
- `./dist` contains precompiled binaries that are shipped with the CLI

## Development flow

- any changes made to `battery.sh` must also increment the version number at the top of `battery.sh`
- any changes to `smc` commands must update the `visudoconfig` variable in `battery.sh` as this updates the visudo entry on the client device to make sure smc may run commands without sudo
- do not reintroduce GUI code or runtime network requests; this repository is intentionally CLI-only and local-only

## Mantatory checks

Before finishing any task, make sure that you:

- do a sanity check for bugs
- check that comments still reflect the changed code
