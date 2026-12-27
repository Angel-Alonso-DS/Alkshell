{
  lib,
  stdenvNoCC,
  makeWrapper,
  quickshell,
}:

stdenvNoCC.mkDerivation {
  pname = "alkshell";
  version = "0.1.0-dev";

  # Only the QML tree goes into the package, so unrelated repo changes do not rebuild it.
  src = lib.fileset.toSource {
    root = ../.;
    fileset = ../shell;
  };

  nativeBuildInputs = [ makeWrapper ];

  dontConfigure = true;
  dontBuild = true;

  # Every QML file of Alkshell lives under $out/share/alkshell (FR-CORE-01: this path
  # identifies Alkshell's own files in the log).
  installPhase = ''
    runHook preInstall

    mkdir -p $out/share/alkshell
    cp -r shell/. $out/share/alkshell/

    # QS_CONFIG_PATH selects the config for every qs subcommand, so
    # `alkshell`, `alkshell ipc call …` and `alkshell log` all target this shell.
    #
    # FR-DIST-08 / FR-COMP-12: the wrapper isolates the Qt environment, so `nix run`
    # behaves like the unit. QT_QPA_PLATFORM is always wayland (FR-COMP-10 excludes X11). Quickshell's own wrapper runs after this one and sets
    # Qt 6 paths from the store. ALKSHELL_RENDERER picks the Qt Quick backend:
    # `gl` removes QT_QUICK_BACKEND, anything else (default) is software.
    #
    # In software mode it also removes __GLX_VENDOR_LIBRARY_NAME: libGLX (linked by Quickshell) loads that
    # vendor's driver as soon as it is loaded, used or not (NVIDIA adds about 39 MB of RSS, NFR-PERF-01).
    # `exec` actions run as transient services of the user manager and keep the session's value.
    #
    # Under the C or POSIX locale Qt 6.12 warns, and Quickshell 0.3.2's CLI writes that on stdout, ahead
    # of the JSON of `ipc`. `ipc` alone runs as C.UTF-8: the shell, and what it launches, keep the locale.
    makeWrapper ${lib.getExe quickshell} $out/bin/alkshell \
      --set QS_CONFIG_PATH $out/share/alkshell \
      --unset QT_QPA_PLATFORMTHEME \
      --unset QML2_IMPORT_PATH \
      --unset QT_PLUGIN_PATH \
      --set QT_QPA_PLATFORM wayland \
      --set-default QS_ICON_THEME hicolor \
      --run 'if [ "''${ALKSHELL_RENDERER:-software}" = gl ]; then unset QT_QUICK_BACKEND; else export QT_QUICK_BACKEND=software; unset __GLX_VENDOR_LIBRARY_NAME; fi' \
      --run 'if [ "''${1:-}" = ipc ]; then case "''${LC_ALL:-''${LC_CTYPE:-''${LANG:-}}}" in ""|C|POSIX) export LC_ALL=C.UTF-8 ;; esac; fi'

    # Registers the app ID (`//@ pragma AppId alkshell`) with the desktop portal.
    mkdir -p $out/share/applications
    cat > $out/share/applications/alkshell.desktop <<EOF
    [Desktop Entry]
    Type=Application
    Name=Alkshell
    Exec=alkshell
    NoDisplay=true
    EOF

    runHook postInstall
  '';

  meta = {
    description = "Modular desktop shell for NixOS + Hyprland, built on Quickshell";
    homepage = "https://github.com/Angel-Alonso-DS/Alkshell";
    license = lib.licenses.mit;
    platforms = lib.platforms.linux;
    mainProgram = "alkshell";
  };
}
