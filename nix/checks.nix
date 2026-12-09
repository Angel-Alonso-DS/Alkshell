{
  pkgs,
  home-manager,
  alkshell,
  hmModule,
  src,
}:

let
  inherit (pkgs) lib;

  shellSrc = lib.fileset.toSource {
    root = src;
    fileset = src + "/shell";
  };

  # Evaluates the Home Manager module with `extra` options and returns the HM config.
  evalHome =
    extra:
    (home-manager.lib.homeManagerConfiguration {
      inherit pkgs;
      modules = [
        hmModule
        {
          home.username = "alk";
          home.homeDirectory = "/home/alk";
          home.stateVersion = "26.05";
          programs.alkshell = {
            enable = true;
          }
          // extra;
        }
      ];
    }).config;

  defaults = evalHome { };
  custom = evalHome {
    settings = {
      version = 1;
      profile = "minimal";
    };
    iconTheme = "Papirus-Dark";
    renderer = "gl";
  };

  # Stand-in Quickshell to prove `package` is honored. Only evaluated, never built.
  overridden = evalHome {
    package = pkgs.writeShellScriptBin "quickshell" "exit 0";
  };

  svcOf = cfg: cfg.systemd.user.services.alkshell;
  has = list: x: builtins.elem x list;

  # Each entry: [ condition message ]. All are checked at evaluation time.
  moduleAssertions =
    let
      d = svcOf defaults;
      c = svcOf custom;
    in
    [
      # FR-DIST-03
      [
        (d.Unit.After == [ "graphical-session.target" ])
        "After=graphical-session.target"
      ]
      [
        (d.Unit.PartOf == [ "graphical-session.target" ])
        "PartOf=graphical-session.target"
      ]
      [
        (d.Unit.ConditionEnvironment == "XDG_CURRENT_DESKTOP=Hyprland")
        "ConditionEnvironment"
      ]
      [
        (d.Service.Restart == "on-failure")
        "Restart=on-failure"
      ]
      [
        (d.Install.WantedBy == [ "graphical-session.target" ])
        "WantedBy=graphical-session.target"
      ]
      # FR-COMP-12 / D2 / FR-CONF-18, defaults
      [
        (has d.Service.Environment "QT_QUICK_BACKEND=software")
        "software renderer by default"
      ]
      [
        (has d.Service.Environment "QT_QPA_PLATFORM=wayland")
        "QT_QPA_PLATFORM=wayland"
      ]
      [
        (has d.Service.Environment "QS_ICON_THEME=hicolor")
        "QS_ICON_THEME=hicolor by default"
      ]
      [
        (has d.Service.UnsetEnvironment "QT_QPA_PLATFORMTHEME")
        "unset QT_QPA_PLATFORMTHEME"
      ]
      [
        (has d.Service.UnsetEnvironment "QML2_IMPORT_PATH")
        "unset QML2_IMPORT_PATH"
      ]
      [
        (has d.Service.UnsetEnvironment "QT_PLUGIN_PATH")
        "unset QT_PLUGIN_PATH"
      ]
      # FR-DIST-04: the unit declares its own PATH
      [
        (builtins.any (lib.hasPrefix "PATH=/nix/store/") d.Service.Environment)
        "declared PATH"
      ]
      # FR-CORE-01 / FR-DIST-02: no settings, no config.json
      [
        (!(defaults.xdg.configFile ? "alkshell/config.json"))
        "no config.json without settings"
      ]
      [
        (d.Unit.X-Restart-Triggers == [ ])
        "no restart trigger without settings"
      ]
      # FR-DIST-05: `package` replaces the Quickshell used by the unit
      [
        ((svcOf overridden).Service.ExecStart != d.Service.ExecStart)
        "package overrides Quickshell"
      ]
      # Custom options
      [
        (has c.Service.Environment "QS_ICON_THEME=Papirus-Dark")
        "iconTheme is passed"
      ]
      [
        (!(has c.Service.Environment "QT_QUICK_BACKEND=software"))
        "gl does not force software"
      ]
      [
        (has c.Service.UnsetEnvironment "QT_QUICK_BACKEND")
        "gl unsets QT_QUICK_BACKEND"
      ]
      [
        (custom.xdg.configFile ? "alkshell/config.json")
        "config.json written with settings"
      ]
      [
        (builtins.length c.Unit.X-Restart-Triggers == 1)
        "restart trigger on config.json"
      ]
    ];

  failed = builtins.filter (a: !(builtins.elemAt a 0)) moduleAssertions;
in
{
  # Builds the package with the flake's nixpkgs.
  package = alkshell;

  # Evaluation of the Home Manager module (FR-DIST-02, 03, 04; FR-COMP-12; FR-CONF-18).
  # The generated config.json must equal `settings` (checked at build time, no IFD).
  hm-module =
    if failed == [ ] then
      pkgs.runCommand "alkshell-hm-module-check" { nativeBuildInputs = [ pkgs.jq ]; } ''
        jq -S . ${custom.xdg.configFile."alkshell/config.json".source} > got.json
        jq -S . ${pkgs.writeText "expected.json" (builtins.toJSON custom.programs.alkshell.settings)} > want.json
        diff -u want.json got.json
        touch $out
      ''
    else
      throw "hm-module check failed: ${lib.concatMapStringsSep ", " (a: builtins.elemAt a 1) failed}";

  # Static checks over the QML tree.
  static = pkgs.runCommand "alkshell-static-check" { } ''
    cd ${shellSrc}/shell
    status=0

    # FR-SEC-02: never sh -c / bash -c.
    if grep -rnE '\b(ba)?sh[[:space:]]+-c\b|"(ba)?sh"[[:space:]]*,[[:space:]]*"-c"' .; then
      echo "FR-SEC-02: sh -c / bash -c found" >&2
      status=1
    fi

    # A7 / NFR-MNT-02: only core/Exec may create a Process or call execDetached.
    offenders=$(grep -rlE '\bProcess[[:space:]]*\{|\bexecDetached\b' . | grep -vE '^(\./)?core/Exec[^/]*\.qml$' || true)
    if [ -n "$offenders" ]; then
      echo "A7: Process or execDetached outside core/Exec: $offenders" >&2
      status=1
    fi

    [ $status -eq 0 ] && touch $out
    exit $status
  '';

  # FR-DIST-07: QML syntax check with qmllint. Warnings do not fail the check.
  qmllint = pkgs.runCommand "alkshell-qmllint" { nativeBuildInputs = [ pkgs.qt6.qtdeclarative ]; } ''
    cd ${shellSrc}/shell
    find . -name '*.qml' -print0 \
      | xargs -0 qmllint \
          -I ${pkgs.quickshell}/${pkgs.qt6.qtbase.qtQmlPrefix} \
          -I ${pkgs.qt6.qtdeclarative}/${pkgs.qt6.qtbase.qtQmlPrefix}
    touch $out
  '';
}
