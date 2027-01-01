{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.programs.alkshell;
  json = pkgs.formats.json { };

  # Alkshell built on the Quickshell chosen in `package` (FR-DIST-05).
  finalPackage = pkgs.callPackage ./package.nix { quickshell = cfg.package; };

  hasSettings = cfg.settings != { };
  configFile = config.xdg.configFile."alkshell/config.json".source;

  # Declared PATH of the unit (FR-DIST-04). N0 only needs systemd-run (R7);
  # the remaining runtime tools are added with the milestones that use them (N3: brightnessctl,
  # wpctl and swaync-client; SwayNC itself is the session's; iproute2: `ip`, the address in the network
  # tooltip, FR-BAR-11).
  runtimeDeps = [
    pkgs.coreutils
    pkgs.systemd
    pkgs.brightnessctl
    pkgs.wireplumber
    pkgs.swaynotificationcenter
    pkgs.iproute2
    systemLinks
  ];

  # The one program taken from the system (FR-DIST-04): `hyprctl` has to be the one of the running
  # Hyprland. A link of its own, so the rest of the system profile stays off the unit's PATH.
  systemLinks = pkgs.runCommand "alkshell-system-links" { } ''
    mkdir -p $out/bin
    ln -s /run/current-system/sw/bin/hyprctl $out/bin/hyprctl
  '';
in
{
  options.programs.alkshell = {
    enable = lib.mkEnableOption "Alkshell, a modular desktop shell for Hyprland";

    package = lib.mkPackageOption pkgs "quickshell" {
      extraDescription = "Alkshell is built on this Quickshell (FR-DIST-05).";
    };

    settings = lib.mkOption {
      type = json.type;
      default = { };
      example = lib.literalExpression ''
        {
          version = 1;
          profile = "balanced";
        }
      '';
      description = ''
        Contents of `$XDG_CONFIG_HOME/alkshell/config.json` (FR-CONF-02).
        When empty, no file is written and Alkshell uses its defaults (FR-CORE-01).
      '';
    };

    iconTheme = lib.mkOption {
      type = lib.types.str;
      default = "hicolor";
      example = "Papirus-Dark";
      description = ''
        Icon theme, passed to the shell as `QS_ICON_THEME` (FR-CONF-18, FR-COMP-12).
        Changing it restarts the shell.
      '';
    };

    debug = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = ''
        Write debug messages to the journal (`ALKSHELL_DEBUG=1`), for instance one line per
        poll of the bar indicators.
      '';
    };

    renderer = lib.mkOption {
      type = lib.types.enum [
        "software"
        "gl"
      ];
      default = "software";
      description = ''
        Qt Quick renderer (D2, FR-COMP-11), passed as `ALKSHELL_RENDERER`. `software` sets
        `QT_QUICK_BACKEND=software` and is the only supported mode in v1; `gl` removes
        `QT_QUICK_BACKEND` and is not guaranteed.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      (lib.hm.assertions.assertPlatform "programs.alkshell" pkgs lib.platforms.linux)
    ];

    # Makes `alkshell ipc call …` available to Hyprland binds (FR-CORE-07).
    home.packages = [ finalPackage ];

    xdg.configFile."alkshell/config.json" = lib.mkIf hasSettings {
      source = json.generate "alkshell-config.json" cfg.settings;
    };

    # FR-DIST-03.
    systemd.user.services.alkshell = {
      Unit = {
        Description = "Alkshell desktop shell";
        Documentation = [ "https://github.com/Angel-Alonso-DS/Alkshell" ];
        After = [ "graphical-session.target" ];
        PartOf = [ "graphical-session.target" ];
        ConditionEnvironment = "XDG_CURRENT_DESKTOP=Hyprland";
        # Restart when the generated config.json changes (S5).
        X-Restart-Triggers = lib.mkIf hasSettings [ "${configFile}" ];
      };

      Service = {
        # Not without a compositor: at logout Hyprland is gone before graphical-session.target stops, and
        # the restarts ran into it. Exit codes 1 to 254 skip the start without failing the unit or
        # restarting it; a crash with the compositor alive still restarts. It is asked, not looked for: a
        # compositor on its way out may still hold its socket.
        ExecCondition = "${systemLinks}/bin/hyprctl -q version";
        ExecStart = lib.getExe finalPackage;
        # Stopping the unit makes the shell exit in an orderly way, which writes a pending
        # state.json change; SIGTERM alone runs no QML. `--pid` selects exactly this unit's
        # process (kill by config depends on the display and cannot tell two instances of the
        # same package apart) and is not allowed together with the wrapper's QS_CONFIG_PATH,
        # hence Quickshell itself and not `alkshell kill`.
        # "-": after a clean exit systemd runs this with an empty $MAINPID; that failure must not restart
        # the shell (Restart=on-failure).
        ExecStop = "-${lib.getExe cfg.package} kill --pid $MAINPID";
        Restart = "on-failure";

        # FR-COMP-12: controlled Qt environment.
        Environment = [
          "QT_QPA_PLATFORM=wayland"
          "QS_ICON_THEME=${cfg.iconTheme}"
          "ALKSHELL_RENDERER=${cfg.renderer}"
          # Quickshell's crash handler relaunches the shell under the same PID, so systemd would
          # never see the crash (no restart count, no limit, a dialog and zombies per crash).
          # Disabled here so a crash ends the process and systemd restarts it and applies its
          # start limit. Only the unit: `alkshell` run by hand keeps the handler for debugging.
          "QS_DISABLE_CRASH_HANDLER=1"
          "PATH=${lib.makeBinPath runtimeDeps}"
        ]
        ++ lib.optional cfg.debug "ALKSHELL_DEBUG=1";

        UnsetEnvironment = [
          "QT_QPA_PLATFORMTHEME"
          "QML2_IMPORT_PATH"
          "QT_PLUGIN_PATH"
        ];
      };

      Install.WantedBy = [ "graphical-session.target" ];
    };
  };
}
