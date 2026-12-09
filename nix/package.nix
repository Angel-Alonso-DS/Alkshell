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
    makeWrapper ${lib.getExe quickshell} $out/bin/alkshell \
      --set QS_CONFIG_PATH $out/share/alkshell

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
