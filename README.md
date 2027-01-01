# Alkshell

Modular, open-source desktop shell for **NixOS + Hyprland**, built with **Quickshell (QML)**, **UWSM**, and **Wayland**. Personal-first and designed to be distributable.

## Status

**Pre-alpha.** The bar, its popouts (power profiles and calendar) and an application launcher are implemented; the launcher's other modes, the audio, network and Bluetooth popouts and wallpapers are not. There are no releases or stable APIs yet, and the project is not ready for general use.

## Requirements

- **NixOS 26.11** (flakes-based setup); 26.05 is no longer supported
- **Hyprland ≥ 0.57**, configured in Lua
- **Quickshell 0.3.x**
- **UWSM**

## Launcher

The menu button opens it, and so does `alkshell ipc call launcher toggle ""`. The shell also registers the global
shortcut `alkshell:launcher` and binds no key itself; in `hyprland.lua`, with a key of your choice:

```lua
hl.bind("SUPER + M", hl.dsp.global("alkshell:launcher"))
```

A configured `modules.menu.action` takes the button over. Entries hidden only by `OnlyShowIn`, `NotShowIn` or
`TryExec` are listed; `launcher.hidden` takes entries out by id (the file name without `.desktop`), for instance
`"launcher": { "hidden": ["gvim"] }`. An entry whose program contains `=` is not launched.

## Service behaviour

A clean exit leaves the `alkshell` user unit inactive; a crash restarts it, within the start limit of
systemd.

## Known limitations

- Opening popouts can leak a small `wl_surface` proxy inside libwayland (about 0.05 kB per opening of the
  calendar). It cannot be avoided from the shell.
- Memory with popouts oscillates by about 1.5 MB with the QML JavaScript heap. Measured over 20,000
  openings per popout, with a freshly started shell, it grew by less than 8 MB, warm-up included.
- On bars too narrow for their modules, Qt may log `Binding loop detected for property "room"`.
- The centre zone never hides modules: if it does not fit on the screen, it is cut.
- With no media player running, `playerctld` makes Quickshell log `NoActivePlayer` warnings.
- Bluetooth blocked by rfkill and switched off look the same.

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
