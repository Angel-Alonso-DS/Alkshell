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

  testsSrc = lib.fileset.toSource {
    root = src;
    fileset = src + "/tests";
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
    debug = true;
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
      # No start without a compositor (logout)
      [
        (lib.hasSuffix "/bin/hyprctl -q version" d.Service.ExecCondition)
        "ExecCondition asks the compositor"
      ]
      [
        (d.Install.WantedBy == [ "graphical-session.target" ])
        "WantedBy=graphical-session.target"
      ]
      # FR-COMP-12 / D2 / FR-CONF-18, defaults
      [
        (has d.Service.Environment "ALKSHELL_RENDERER=software")
        "software renderer by default"
      ]
      [
        (!(builtins.any (lib.hasPrefix "QT_QUICK_BACKEND=") d.Service.Environment))
        "the wrapper, not the unit, sets QT_QUICK_BACKEND"
      ]
      [
        (has d.Service.Environment "QT_QPA_PLATFORM=wayland")
        "QT_QPA_PLATFORM=wayland"
      ]
      [
        (has d.Service.Environment "QS_DISABLE_CRASH_HANDLER=1")
        "the unit disables Quickshell's crash handler (systemd handles restarts)"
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
      # FR-DIST-04: the unit declares its own PATH, without the system profile
      [
        (builtins.any (lib.hasPrefix "PATH=/nix/store/") d.Service.Environment)
        "declared PATH"
      ]
      [
        (!(lib.hasInfix "/run/current-system" unitPath))
        "no system profile on the unit's PATH"
      ]
      [
        (builtins.any (e: builtins.match ".*-brightnessctl-[^:]*/bin:.*" e != null) d.Service.Environment)
        "brightnessctl on the declared PATH"
      ]
      [
        (builtins.any (e: builtins.match ".*-wireplumber-[^:]*/bin:.*" e != null) d.Service.Environment)
        "wpctl on the declared PATH"
      ]
      [
        (builtins.any (e: builtins.match ".*-iproute2-[^:]*/bin:.*" e != null) d.Service.Environment)
        "ip on the declared PATH"
      ]
      [
        (builtins.any (
          e: builtins.match ".*-SwayNotificationCenter-[^:]*/bin:.*" e != null
        ) d.Service.Environment)
        "swaync-client on the declared PATH"
      ]
      [
        (!(builtins.any (lib.hasPrefix "ALKSHELL_DEBUG") d.Service.Environment))
        "no debug messages by default"
      ]
      [
        (has c.Service.Environment "ALKSHELL_DEBUG=1")
        "debug = true turns debug messages on"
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
      # Orderly stop: the unit asks this process to exit (writes a pending state.json)
      [
        (d.Service.ExecStop == "-${lib.getExe pkgs.quickshell} kill --pid $MAINPID")
        "ExecStop kills this unit's process by PID, and its failure is ignored"
      ]
      [
        ((svcOf overridden).Service.ExecStop != d.Service.ExecStop)
        "ExecStop follows the package option"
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
        (has c.Service.Environment "ALKSHELL_RENDERER=gl")
        "renderer is passed as ALKSHELL_RENDERER"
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

  # Real instances on the offscreen Qt platform (no compositor) with temporary XDG
  # directories; `script` is under tests/ and drives them over IPC.
  offscreenTests =
    name: script:
    pkgs.runCommand "alkshell-${name}-tests"
      {
        nativeBuildInputs = with pkgs; [
          bash
          coreutils
          findutils
          gnugrep
          gnused
          jq
        ];
      }
      ''
        export QUICKSHELL=${pkgs.quickshell}/bin/quickshell
        export SHELL_DIR=${shellSrc}/shell
        bash ${testsSrc}/tests/${script}
        touch $out
      '';

  # M0: the power adapter against a dbusmock power-profiles-daemon (S6, variant V-A): each test
  # starts its own private dbus-daemon (socket under $TMPDIR) and exports it as
  # DBUS_SYSTEM_BUS_ADDRESS; the real system bus is never involved. Offscreen, apart from swayTests.
  dbusTests =
    name: script:
    pkgs.runCommand "alkshell-${name}-tests"
      {
        nativeBuildInputs = with pkgs; [
          bash
          coreutils
          findutils
          gnugrep
          gnused
          jq
          dbus
          systemd # busctl
          (python3.withPackages (ps: [
            ps.python-dbusmock
            ps.dbus-python
          ]))
        ];
      }
      ''
        export QUICKSHELL=${pkgs.quickshell}/bin/quickshell
        export SHELL_DIR=${shellSrc}/shell
        bash ${testsSrc}/tests/${script}
        touch $out
      '';

  # Fonts for the tests only: neither the package nor the unit install any (FR-CONF-19).
  testFonts = pkgs.makeFontsConf { fontDirectories = [ pkgs.nerd-fonts.jetbrains-mono ]; };

  # The same, on a headless sway (wlroots, pixman renderer) so the real bars exist. sway-unwrapped:
  # pkgs.sway wraps dbus-run-session, which needs a dbus-daemon the sandbox lacks.
  swayTests =
    name: script:
    pkgs.runCommand "alkshell-${name}-tests"
      {
        nativeBuildInputs = with pkgs; [
          bash
          coreutils
          findutils
          gnugrep
          gnused
          jq
          python3
        ];
      }
      ''
        export QUICKSHELL=${pkgs.quickshell}/bin/quickshell
        export SHELL_DIR=${shellSrc}/shell
        export COMPOSITOR=sway
        export SWAY=${pkgs.sway-unwrapped}/bin/sway
        export GRIM=${pkgs.grim}/bin/grim
        export FONTCONFIG_FILE=${testFonts}
        bash ${testsSrc}/tests/${script}
        touch $out
      '';

  # M0 stage 2: the real bars on a headless sway (as swayTests) and a private D-Bus with a
  # dbusmock power-profiles-daemon (as dbusTests).
  swayDbusTests =
    name: script:
    pkgs.runCommand "alkshell-${name}-tests"
      {
        nativeBuildInputs = with pkgs; [
          bash
          coreutils
          findutils
          gawk
          gnugrep
          gnused
          jq
          dbus
          systemd # busctl
          (python3.withPackages (ps: [
            ps.python-dbusmock
            ps.dbus-python
          ]))
        ];
      }
      ''
        export QUICKSHELL=${pkgs.quickshell}/bin/quickshell
        export SHELL_DIR=${shellSrc}/shell
        export COMPOSITOR=sway
        export SWAY=${pkgs.sway-unwrapped}/bin/sway
        export GRIM=${pkgs.grim}/bin/grim
        export FONTCONFIG_FILE=${testFonts}
        bash ${testsSrc}/tests/${script}
        touch $out
      '';

  unitPath = lib.findFirst (lib.hasPrefix "PATH=") "PATH=" (svcOf defaults).Service.Environment;

  failed = builtins.filter (a: !(builtins.elemAt a 0)) moduleAssertions;
in
{
  # Builds the package with the flake's nixpkgs.
  package = alkshell;

  # FR-DIST-08 / FR-COMP-12: the wrapper isolates the Qt environment (so `nix run` matches
  # the unit) and ALKSHELL_RENDERER picks the backend. A stand-in Quickshell prints its
  # environment; the real one is never started.
  wrapper-env =
    let
      probe = alkshell.override {
        quickshell = pkgs.writeShellScriptBin "quickshell" "exec ${pkgs.coreutils}/bin/env";
      };
    in
    pkgs.runCommand "alkshell-wrapper-env-check" { } ''
      polluted() {
        env QT_QPA_PLATFORMTHEME=kde QML2_IMPORT_PATH=/qt5 QT_PLUGIN_PATH=/qt5 \
          QT_QPA_PLATFORM=xcb QS_ICON_THEME=breeze QT_QUICK_BACKEND=opengl \
          __GLX_VENDOR_LIBRARY_NAME=nvidia "$@" ${probe}/bin/alkshell
      }
      absent() { ! grep -q "^$1=" "$2" || { echo "$1 leaked" >&2; cat "$2" >&2; exit 1; }; }
      present() { grep -qx "$1" "$2" || { echo "missing $1" >&2; cat "$2" >&2; exit 1; }; }

      # Default: Qt environment isolated, software renderer. The icon theme default is kept
      # when the caller sets it (the unit does).
      polluted > default.env
      absent QT_QPA_PLATFORMTHEME default.env
      absent QML2_IMPORT_PATH default.env
      absent QT_PLUGIN_PATH default.env
      present QT_QUICK_BACKEND=software default.env
      # Software rendering: libGLX must not preload a vendor driver.
      absent __GLX_VENDOR_LIBRARY_NAME default.env
      # FR-COMP-10: always wayland, whatever the caller sets.
      present QT_QPA_PLATFORM=wayland default.env
      present QS_ICON_THEME=breeze default.env
      present QS_CONFIG_PATH=${probe}/share/alkshell default.env
      # The crash handler is disabled by the unit only; the wrapper leaves it as the caller has it.
      absent QS_DISABLE_CRASH_HANDLER default.env

      # Without the variables, the wrapper sets its own values.
      env -i ${probe}/bin/alkshell > bare.env
      present QT_QPA_PLATFORM=wayland bare.env
      present QS_ICON_THEME=hicolor bare.env
      absent QS_DISABLE_CRASH_HANDLER bare.env
      present QT_QUICK_BACKEND=software bare.env

      # Under the C or POSIX locale, `ipc` alone runs as C.UTF-8; the shell (and so what it launches)
      # keeps the caller's locale, as does `ipc` under any other one.
      for v in LANG LC_CTYPE LC_ALL; do
        env -i $v=C ${probe}/bin/alkshell ipc call > ipc.env
        present LC_ALL=C.UTF-8 ipc.env
      done
      env -i LANG=POSIX ${probe}/bin/alkshell > shell.env
      absent LC_ALL shell.env
      present LANG=POSIX shell.env
      env -i LANG=es_PE.UTF-8 ${probe}/bin/alkshell ipc call > utf8.env
      absent LC_ALL utf8.env

      # GL mode removes QT_QUICK_BACKEND instead of forcing software.
      polluted ALKSHELL_RENDERER=gl > gl.env
      absent QT_QUICK_BACKEND gl.env
      absent QML2_IMPORT_PATH gl.env
      present __GLX_VENDOR_LIBRARY_NAME=nvidia gl.env

      # FR-DIST-08: the app ID is registered with the portal.
      grep -qx 'Exec=alkshell' ${alkshell}/share/applications/alkshell.desktop
      grep -qx 'NoDisplay=true' ${alkshell}/share/applications/alkshell.desktop
      grep -qx '//@ pragma AppId alkshell' ${shellSrc}/shell/shell.qml

      touch $out
    '';

  # `alkshell ipc` under the C locale answers with the JSON alone: with Quickshell 0.3.2 and Qt 6.12 the
  # CLI otherwise writes Qt's locale warning on stdout first. The real package, offscreen.
  ipc-locale =
    pkgs.runCommand "alkshell-ipc-locale-check"
      {
        nativeBuildInputs = with pkgs; [
          coreutils
          gnused
          jq
        ];
      }
      ''
        export HOME=$TMPDIR/home XDG_RUNTIME_DIR=$TMPDIR/run
        mkdir -p -m 700 "$HOME" "$XDG_RUNTIME_DIR"
        qs=${pkgs.quickshell}/bin/quickshell
        LC_ALL=C.UTF-8 QT_QPA_PLATFORM=offscreen $qs -p ${alkshell}/share/alkshell >shell.log 2>&1 &
        pid=$!
        for i in $(seq 1 150); do
          LC_ALL=C.UTF-8 $qs ipc --pid $pid call shell status 2>/dev/null | jq -e .ok >/dev/null 2>&1 && break
          [ $i = 150 ] && { echo "the shell did not start" >&2; cat shell.log >&2; exit 1; }
          sleep 0.1
        done

        for locale in C POSIX; do
          env -u LC_ALL -u LC_CTYPE LANG=$locale ${alkshell}/bin/alkshell ipc call shell status >out
          [ "$(wc -l <out)" = 1 ] && jq -e .ok out >/dev/null || { echo "LANG=$locale: stdout is not the JSON alone:" >&2; cat out >&2; exit 1; }
        done

        LC_ALL=C.UTF-8 $qs kill --pid $pid >/dev/null
        wait $pid
        touch $out
      '';

  # Evaluation of the Home Manager module (FR-DIST-02, 03, 04; FR-COMP-12; FR-CONF-18).
  # The generated config.json must equal `settings` (checked at build time, no IFD).
  hm-module =
    if failed == [ ] then
      pkgs.runCommand "alkshell-hm-module-check" { nativeBuildInputs = [ pkgs.jq ]; } ''
        jq -S . ${custom.xdg.configFile."alkshell/config.json".source} > got.json
        jq -S . ${pkgs.writeText "expected.json" (builtins.toJSON custom.programs.alkshell.settings)} > want.json
        diff -u want.json got.json

        # FR-DIST-04: every program the shell runs resolves on the unit's PATH; `hyprctl` is a link to the
        # system's (not there in the sandbox, so only the link is read) and nothing else comes from it.
        declared=${lib.escapeShellArg (lib.removePrefix "PATH=" unitPath)}
        for program in env systemctl systemd-run busctl brightnessctl wpctl swaync-client ip; do
          PATH=$declared ${pkgs.bash}/bin/bash -c "command -v $program" >/dev/null || { echo "$program is not on the unit's PATH" >&2; exit 1; }
        done
        links=0
        IFS=: read -ra dirs <<<"$declared"
        for dir in "''${dirs[@]}"; do
          for f in "$dir"/*; do
            target=$(readlink "$f" || true)
            case $target in
              /run/*) [ "$(basename "$f") $target" = "hyprctl /run/current-system/sw/bin/hyprctl" ] || { echo "unexpected system link $f -> $target" >&2; exit 1; }; links=$((links + 1)) ;;
            esac
          done
        done
        [ "$links" = 1 ] || { echo "expected one link to hyprctl, found $links" >&2; exit 1; }
        touch $out
      ''
    else
      throw "hm-module check failed: ${lib.concatMapStringsSep ", " (a: builtins.elemAt a 1) failed}";

  # N1a: Log, Config, ShellState and the `shell` IPC target (real shell on a headless sway).
  n1a = swayTests "n1a" "n1a/run.sh";

  # N1b: Modules, Monitors, Exec and the `profile` IPC target (offscreen).
  n1b = offscreenTests "n1b" "n1b/run.sh";

  # L0: the launcher's applications and search (offscreen).
  # (python3: tests/l0/logcheck.py)
  l0 = (offscreenTests "l0" "l0/run.sh").overrideAttrs (old: {
    nativeBuildInputs = old.nativeBuildInputs ++ [ pkgs.python3 ];
  });

  # L0: the launcher's popout (headless sway; keys are forced through the harness target, because
  # sway gives a popup no keyboard without the Hyprland focus grab).
  l0-popout = swayTests "l0-popout" "l0/popout.sh";

  # N2: schema keys, Theme, bar geometry, font and modules (headless sway).
  n2 = swayTests "n2" "n2/run.sh";

  # M0 stage 1: power adapter, `power` IPC target and the power part of `shell capabilities`
  # (private D-Bus with dbusmock, offscreen).
  m0-power = dbusTests "m0-power" "m0/run.sh";

  # M0 stage 2: popouts, the power module and its popout, the `popout` IPC target and the
  # per-module action (headless sway + private D-Bus with dbusmock).
  m0-popouts = swayDbusTests "m0-popouts" "m0/popouts.sh";

  # N3: bar tooltip and indicators (headless sway; the hover itself is forced through the harness
  # target) and the battery adapter (private D-Bus with a dbusmock UPower).
  # Stage C also needs a private PipeWire (with pw-metadata) and wpctl.
  n3 = (swayDbusTests "n3" "n3/run.sh").overrideAttrs (old: {
    nativeBuildInputs = old.nativeBuildInputs ++ [
      pkgs.pipewire
      pkgs.wireplumber
    ];
  });

  # Static checks over the QML tree.
  static = pkgs.runCommand "alkshell-static-check" { } ''
    cd ${shellSrc}/shell
    status=0

    # FR-LAUN-11: desktop entries are read on first use and never freed, so only the launcher reaches
    # them, through their service.
    if grep -rnE '\bDesktopEntries\b' --include='*.qml' . | grep -v '^./services/Applications.qml:'; then
      echo "FR-LAUN-11: DesktopEntries used outside services/Applications.qml" >&2
      status=1
    fi
    if grep -rnE '\bApplications\.' --include='*.qml' . | grep -v '^./launcher/'; then
      echo "FR-LAUN-11: Applications used outside launcher/" >&2
      status=1
    fi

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

    # NFR-MNT-02: only core and services reach Exec, Hyprland and UPower; the UI (bar, modules,
    # popouts, launcher, theme) reads adapters (shell.qml, the startup wiring, is exempt) and asks them for actions.
    ui=$(find . -name '*.qml' -not -path './core/*' -not -path './services/*' -not -path './shell.qml')
    offenders=$(grep -nE 'import Quickshell\.(Hyprland|Services)|\bExec\.' $ui || true)
    if [ -n "$offenders" ]; then
      echo "NFR-MNT-02: the UI uses Exec, Quickshell.Hyprland or a Quickshell.Services type directly:" >&2
      echo "$offenders" >&2
      status=1
    fi

    # FR-SEC-03: text coming from the system is plain. Text defaults to AutoText, which reads
    # HTML, so every Text item must set textFormat: Text.PlainText.
    for f in $(find . -name '*.qml'); do
      texts=$(grep -cE '(^|[^A-Za-z])Text[[:space:]]*\{' "$f" || true)
      plain=$(grep -cE 'textFormat:[[:space:]]*Text\.PlainText' "$f" || true)
      if [ "$texts" -ne "$plain" ]; then
        echo "FR-SEC-03: $f has $texts Text items and $plain with textFormat: Text.PlainText" >&2
        status=1
      fi
    done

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
