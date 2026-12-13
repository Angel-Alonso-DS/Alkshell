# Alkshell

Modular, open-source desktop shell for **NixOS + Hyprland**, built with **Quickshell (QML)**, **UWSM**, and **Wayland**. Personal-first and designed to be distributable.

## Status

**Pre-alpha.** The specification is still under review, and Phase 0 technical validation is in progress. There are no functional releases or stable APIs yet, and the project is not ready for use.

## Requirements

- **NixOS 26.05** (flakes-based setup)
- **Hyprland ≥ 0.55**, configured in Lua
- **Quickshell 0.3.x**
- **UWSM**

## Debug messages

Off by default. With Home Manager set `programs.alkshell.debug = true`; to run the shell by hand,
`ALKSHELL_DEBUG=1 alkshell`. They go to the journal (`journalctl --user -u alkshell`), for instance
one line per poll of the bar indicators.

## Contributing

This is a single-maintainer repository. External pull requests are not accepted, forks are unrestricted under the MIT license, and reproducible issues may be submitted without any guarantee of response. See [CONTRIBUTING.md](CONTRIBUTING.md) for details.

## Notices

- **No affiliation:** Alkshell is an independent project and has no relation to other software or services with similar names (such as _akshell_ or _AlShell_).
- **Fonts:** This repository does not include or redistribute any Nerd Fonts or third-party font binaries. Users must install and configure their own fonts externally.

## License

Licensed under the [MIT License](LICENSE).
