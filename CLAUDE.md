# Alkshell — instrucciones para Claude Code

Alkshell es una shell de escritorio modular para NixOS 26.11 + Hyprland ≥ 0.57 (configuración en Lua) sobre Quickshell 0.3.x (QML; 0.3.2 en nixpkgs 26.11), UWSM y Wayland. Es personal-first y distribuible. Se trabaja en español; la interfaz de la shell, los identificadores y los comentarios del código van en inglés.

## Fuentes de verdad

- Especificación de requisitos (Claude Docs): https://claude.ai/artifact/CcezSLq7Rc7hweSD5KyVMp — manda sobre este archivo. Cada requisito tiene ID (FR-*, NFR-*) y criterio de aceptación con método: T automatizada, P manual, M medición, I inspección.
- El diseño y las decisiones se aprueban en la conversación de especificación. Aquí solo se implementa lo aprobado.

## Restricciones del usuario (obligatorias)

- Sin push, sin cambios en GitHub (ajustes, workflows, issues) y sin modificar archivos fuera de este repositorio sin autorización expresa en cada caso. Eso incluye config-of-nixos y la configuración del sistema.
- No pulsar botones de activación ni crear configuraciones automáticamente.
- No suponer que algo está activado o desactivado sin evidencia técnica.
- Una recomendación no es una decisión aprobada. V1-deseable no autoriza implementar.
- No inventar requisitos ni criterios; no presentar como verificado lo que no lo está. Separar hechos, supuestos y dudas.
- Una tarea a la vez. Si una decisión cambia el alcance, parar y preguntar.
- No generar código, archivos ni documentación que no pida el hito en curso.
- Respuestas claras, técnicas y concisas.

## Flujo de trabajo

- Un hito por rama local (`n0-skeleton`, `n1-core`, …). Commits pequeños; el usuario decide cuándo se publica.
- Al cerrar un hito: `nix fmt`, `nix flake check -L` en verde y un informe con los criterios cumplidos, los supuestos verificados (con la evidencia) y lo pendiente.
- Las pruebas P y las de la laptop las hace el usuario: dejar los pasos exactos.
- Cada hito se integra en `main` con un PR desde su rama y «Squash and merge» (los rulesets de `main` exigen historial lineal y firmas verificadas). Claude Code no hace push ni abre PR; lo hace el usuario.
- N1 se divide en N1a (Log, Config, ShellState, Ipc del target `shell`, pendientes de N0) y N1b (Exec, Modules, Monitors).

## Estructura (etapa 2, aprobada)

```
flake.nix, flake.lock
nix/package.nix      copia shell/ a $out/share/alkshell; bin/alkshell = Quickshell con QS_CONFIG_PATH
nix/hm-module.nix    programs.alkshell: enable, package (= Quickshell), settings, iconTheme, renderer
nix/checks.nix       build, evaluación del módulo, estático (sh -c, Process fuera de core/Exec), qmllint
shell/               shell.qml, core/, services/, bar/, popouts/, theme/ (y launcher/, cargado como popout)
tests/, docs/
```

## Capas (etapa 3, aprobada)

- Dependencias: ui → services → core. Solo `core/Exec` crea `Process` (lo comprueba un check).
- core: Log, Config (validador por esquema declarativo; una única función de carga y validación), ShellState (se llama así porque `State` choca con `QtQuick.State`), Exec, Ipc, Modules (un `Loader` por módulo), Monitors.
- services: adapters con `available`, `ready` y valores normalizados; si falta el servicio, el módulo se oculta.
- theme: Theme (perfiles; sombras con `Rectangle`, nunca `MultiEffect`).
- ui: bar (`PanelWindow` por `Variants`), popouts (`PopoutController` + `PopupWindow` + `HyprlandFocusGrab` + `ToplevelManager`), launcher (un popout más, cargado con `Loader`, nunca `LazyLoader`; etapa A de L0: aplicaciones).
- Arranque: Log → Config → ToplevelManager → Monitors → Theme → barras.

## Restricciones técnicas verificadas (Fase 0)

Cada hecho vale para la versión con la que se verificó (antes del 2026-12-26: NixOS 26.05, Hyprland 0.55.4 y Quickshell 0.3.0). El paso a 26.11 no los repitió uno a uno: no dar ninguno por comprobado en 0.3.2 o 0.57.2 sin volver a medirlo.

- Renderizado por software (`QT_QUICK_BACKEND=software`); `MultiEffect` no dibuja nada con él.
- Ni la unidad ni el wrapper `bin/alkshell` heredan `QT_QPA_PLATFORMTHEME`, `QML2_IMPORT_PATH` ni `QT_PLUGIN_PATH`; fijan `QT_QPA_PLATFORM` y `QS_ICON_THEME`. El backend lo decide el wrapper con `ALKSHELL_RENDERER` (`software` por defecto; `gl` quita `QT_QUICK_BACKEND`). Con `software`, el envoltorio quita además `__GLX_VENDOR_LIBRARY_NAME`: libGLX, que Quickshell enlaza, carga desde su constructor el controlador que nombra, y con `nvidia` la RSS incumplía NFR-PERF-01 (2026-12-27; lo comprueba `wrapper-env`). Una instancia a mano con `quickshell -p` no lo recibe; las acciones `exec`, como servicio transitorio, conservan la variable del gestor de usuario.
- Todo se lanza como programa + argumentos; nunca `sh -c`. Toda acción `exec` de `modules.<id>.action` (también las por defecto) se lanza como `systemd-run --user --quiet --collect --wait --expand-environment=no -- env -- <argv…>` (salvo `hyprctl dispatch`). Entradas de escritorio: `Exec.launchEntry` las lanza como servicio transitorio del gestor de usuario, con UWSM o sin él (comando en «Decisiones de L0»); `setsid` no basta (`KillMode=control-group`). Los comandos internos de los servicios van directos.
- `uwsm app --`, `systemd-run --scope` y la resolución de programas de `systemd-run` usan el PATH de quien llama (el reducido de la unidad); por eso las acciones van como servicio transitorio y `env --` busca el programa en el PATH del gestor de usuario. Sin `--expand-environment=no`, `systemd-run` expande `$VAR` y convierte `$$` en `$` (verificado el 2026-12-16, systemd 260).
- `DesktopEntry.execute()` ignora `Terminal=true`: usar `exec.terminal`.
- `hyprctl dispatch` se interpreta por stdout (`ok`, `error:`, `warning:`), no por el código de salida. Con la configuración Lua de Hyprland 0.55, toda acción sobre Hyprland es una expresión `hl.dsp.*` enviada con `Exec.hyprDispatch` (por ejemplo, `["hl.dsp.focus({ workspace = 7 })"]` como un único argumento). La sintaxis clásica falla: `hyprctl dispatch workspace 7` da un error de Lua (verificado el 2026-12-09). No se usa `Hyprland.dispatch` de Quickshell, porque no devuelve resultado. `execDetached` no sirve si hace falta el resultado.
- `UPower.displayDevice` y `PowerProfiles` dan valores provisionales hasta `ready`; batería con `isPresent`; porcentaje de 0 a 1.
- Popouts: solo el popup en el grab; `ToplevelManager` inicializado al arrancar; restauración de foco a ~150 ms (S3, verificado).
- `HyprlandFocusGrab` se activa tras el primer `frameSwapped` de la ventana del popup; pedido en la misma pila en que se crea y se muestra, no se activa (Hyprland 0.55.4, Quickshell 0.3.0).
- Popouts: con un clic en otro módulo, el grab consume el clic; el segundo módulo necesita otro clic.
- El reapuntado de un symlink no emite `fileChanged`.
- `FileView.atomicWrites` existe y por defecto es `true` (escribe en un temporal y renombra). Cierra S9 (comprobado en el código de Quickshell 0.3.0).
- `//@ pragma StateDir $BASE/alkshell` hace que `Quickshell.stateDir` sea `$XDG_STATE_HOME/alkshell` (FR-CONF-03).
- `IpcHandler` admite funciones con tipo de retorno `string`; las funciones deben declarar tipos. S10 se confirma en ejecución.
- Límite conocido: `alkshell ipc --pid <pid> …` no funciona, porque el wrapper fija `QS_CONFIG_PATH` y Quickshell trata la selección por config y por instancia como excluyentes. Las pruebas usan `quickshell ipc --pid`; el uso normal (`alkshell ipc call …`) funciona.
- Con locale `C` o `POSIX`, Qt 6.12 avisa y la CLI de Quickshell 0.3.2 lo escribe por stdout, delante del JSON (con 0.3.0 no; verificado el 2026-12-26). El envoltorio pone `LC_ALL=C.UTF-8` solo cuando el primer argumento es `ipc` (checks `ipc-locale` y `wrapper-env`); la shell y lo que lanza conservan la locale. No cubre una locale no generada ni `quickshell ipc` directo.
- `FileView.setText` con texto idéntico al del archivo no emite `saved` ni `saveFailed`; no sustituye un `state.json` de solo lectura (`PermissionDenied`).
- Un `Process` cuyo programa no existe no emite `exited`: `running` pasa a `false` y Quickshell avisa. `StdioCollector` termina antes que `exited`.
- El manejador de caídas de Quickshell 0.3.0 captura SIGSEGV, SIGABRT, SIGFPE, SIGILL, SIGBUS y SIGTRAP (`src/crash/handler.cpp`); SIGTERM no ejecuta nada de QML. Ante una de ellas, un fork hace `raise(sig)` (el coredump queda con el PID del fork, no con el principal), otro fork lanza el crash reporter (diálogo Qt, siempre; no se puede desactivar sin desactivar todo el manejador) y el proceso original se relanza con `execve` **con el mismo PID**, así que systemd no ve la caída. Si el proceso llevaba menos de 10 s vivo no se relanza (`exit(-1)`); pasados los 10 s no hay límite de relanzamientos. Los dos forks quedan como zombis (TODO del propio código). `QS_DISABLE_CRASH_HANDLER` (cualquier valor) lo desactiva entero (verificado en el código; en la prueba real del desktop, 2026-12-09, SIGABRT con el manejador activo dio `NRestarts 0`, mismo PID y el coredump bajo otro PID). En salidas ordenadas (`quickshell kill`, recarga) solo corre el `Component.onDestruction` de `ShellRoot`, no el de los singletons.
- Sesión UWSM: `uwsm check is-active` sin argumento también da cierto con cualquier `graphical-session.target`; se usa `systemctl --user is-active --quiet 'wayland-wm@*.service'` y `uwsm --version`.
- El CLI de Quickshell parte un argumento `["a","b"]` en varios; los argumentos de prueba van como objeto JSON. Con `QT_QPA_PLATFORM=offscreen` hay una pantalla de nombre vacío, y `Quickshell.screens` está vacío justo al arrancar.
- La shell no escribe `config.json`; solo `state.json` (lista cerrada de claves).
- Al mostrar un `PanelWindow` (`visible` pasa a `true`), Quickshell emite `screenChanged` para la misma pantalla antes de que termine el cambio: un `visible` que dependa de `screen.name` da un bucle de binding. El nombre del conector se copia a una propiedad propia (`Bar.connector`). Los avisos de Qt no entran en `shell errors`: las pruebas los buscan en el log de la instancia (verificado el 2026-12-13, sway y Hyprland).
- Un `Loader` de QtQuick contiene el fallo al crear un `PanelWindow` (estado Error; el motivo sale de `Qt.createComponent(source).errorString()`); un `LazyLoader` no: toda la configuración falla al cargar (verificado el 2026-12-09, Quickshell 0.3.0). Las barras se crean con `Loader`.
- Quickshell 0.3.0 necesita un `qmldir` para resolver tipos del mismo directorio (`Block is not a type` sin él); `import "."` no basta. `shell/bar/qmldir` los declara. Los singletons de `shell/services/` tampoco se resolvían desde `modules/` sin un `qmldir` explícito (`singleton Battery 1.0 Battery.qml`). `core/` y `theme/` sí se resolvían en ejecución al importarse desde la raíz, pero qmllint no los veía como singletons (`not declared as singleton in qmldir` y más de 100 `missing-property`); desde `8a05707` también tienen `qmldir` (`core/`: 8 singletons y `Ipc`; `theme/`: `Theme`), igual que `services/` y `bar/`.
- Todo QML que use singletons de la shell se carga con una URL `qs:@/…` (`Qt.resolvedUrl`), nunca con `Quickshell.shellPath()`: desde una ruta de archivo, el componente recibe **otra instancia** de cada singleton, sin inicializar (verificado el 2026-12-13, Quickshell 0.3.0). Hasta N3 los módulos se cargaban así, y `theme.font` no se aplicaba a su texto (16 px con 22 configurado). `shellPath` sigue valiendo para leer archivos (`FileView`).
- Pruebas con la shell real: sway headless (`WLR_BACKENDS=headless`, `WLR_RENDERER=pixman`) en el sandbox de nix, con `sway-unwrapped` (`pkgs.sway` envuelve `dbus-run-session` y necesita `dbus-daemon`) y `grim`, solo en `nix/checks.nix`. Sin compositor (offscreen) no hay backend de `PanelWindow`.
- `PowerProfiles` (Quickshell 0.3.0): usa el bus de sistema con el nombre `org.freedesktop.UPower.PowerProfiles`. A QML solo le expone `profile`, `hasPerformanceProfile`, `degradationReason` y `holds`: no da la lista de perfiles ni `ready`. Si el servicio falta al arrancar, intenta activarlo una sola vez y, si falla, se queda con los valores provisionales (`Balanced`, sin performance) sin avisar a QML.
- D-Bus en el sandbox (S6, verificado): funciona con `dbus-daemon --nofork --print-address`, una configuración propia con el socket en `$TMPDIR` y `DBUS_SYSTEM_BUS_ADDRESS` exportada. La plantilla de dbusmock es `upower_power_profiles_daemon` (`power_profiles_daemon` usa `net.hadess` y no sirve). Al limpiar, espera solo a los PID propios (un `wait` sin argumentos espera al `dbus-daemon`).
- `ToplevelManager` (FR-MENU-06): Quickshell 0.3.0 solo expone `toplevels` y `activeToplevel`, y el protocolo wlr v3 no tiene un evento de estado inicial completo; no hay mecanismo de «poblado». Si al abrir un popout `activeToplevel` es null, no se restaura el foco y se registra `info`.
- Hechos de M0, etapa 2 (verificados): `IpcHandler` no admite argumentos opcionales (con menos argumentos, el CLI responde «Too few arguments»). Sin `hyprland_focus_grab_v1`, `HyprlandFocusGrab` no se activa (`active` sigue en falso y Quickshell avisa). Sway headless no tiene puntero propio ni persistente (`wlrctl` crea un dispositivo de un solo uso y la capacidad de puntero desaparece); `tests/pointer.py` lo resuelve con un puntero virtual (`zwlr_virtual_pointer_v1`, solo biblioteca estándar) que se queda vivo y se mueve con líneas «x y» (2026-12-17) y `wtype` solo llega a las ventanas de nivel superior, no a un popup sin grab. Un `Loader` dentro de un `Scope` sirve para ventanas (`PopupWindow`). El error de creación que notifica el `Loader` hay que diferirlo (`Qt.callLater`): cambiar el estado que gobierna su `active` desde dentro da un bucle de bindings y deja la ventana viva.
- ppd se activa por D-Bus en los dos equipos (ppd 0.30).
- CLI de Quickshell 0.3.0: una función IPC llamada `show` choca con el subcomando `ipc show`; `ipc call bar show X` falla. Solo se puede llamar con `--`; por eso el target `bar` usa `open`/`close` (verificado el 2026-12-13).
- qmllint: `nix flake check` no falla por avisos. En 26.11 (Qt 6.12.1, Quickshell 0.3.2; lista del 2026-12-31) quedan 71 conocidos. Todos son limitaciones de qmllint o de los `qmltypes`, no accesos a algo inexistente:
  - 29 `not declared as singleton in qmldir`, uno por singleton: `bar/BarVisibility`, `core/{Capabilities,Config,Exec,IconTheme,Log,Modules,Monitors,Problems,ShellState}`, `popouts/PopoutController`, `services/{ActiveWindow,Applications,Audio,Backlight,Battery,BluetoothStatus,Clock,Cpu,CpuTemp,Focus,Media,Memory,NetworkStatus,Paths,PowerProfiles,SwayNc,Workspaces}` y `theme/Theme`. qmllint 6.12.1 lo da también en un caso mínimo (un `qmldir` y un singleton); 6.11.2 no. Sin determinar si es un fallo o una regla nueva.
  - 15 porque los `qmltypes` de submódulos de Quickshell 0.3.2 redeclaran como opacos `PopupAnchor`, `QuickshellScreenInfo`, `UntypedObjectModel` y `Margins` (al quitar esas líneas en una copia desaparecen): `bar/Bar.qml:53,190,191`, `bar/Tooltip.qml:77,82,83,84,85`, `popouts/PopoutWindow.qml:69,70,71,72,73`, `services/Media.qml:15`, `services/NetworkStatus.qml:14`.
  - 2 en `services/Shortcuts.qml` (`:16` `unresolved-type` de `GlobalShortcut` e `import` de `PostReloadHook`): qmllint no resuelve el tipo de Quickshell.
  - `bar/Bar.qml:14` `uncreatable-type` (`PanelWindow`): qmllint no resuelve el tipo de Quickshell.
  - `bar/Block.qml:42:73`, `:46:78`, `:46:116`, `:46:140`, `:51:70`, `:51:110`, `:61:47`, `:82:95`, `:82:123`, `:91:44`, `:92:29`, `:107:29`, `:108:29`, `:117:40`, `:118:25`, `:122:83`, `:137:69`, `:137:94`, `:139:100`, `:159:51`, `:166:51`, `:180:42` y `:209:26` `missing-property` sobre `QObject` (23): `Loader.item` es `QObject` y el módulo se carga por ruta, así que qmllint no conoce su tipo. El contrato de módulo (cabecera de `Block.qml`) hace opcionales estas propiedades y el código lo tiene en cuenta (`!== undefined`, `&&`). No se corrige porque exigiría un tipo base común de módulo, que el contrato evita a propósito.
  - `core/IconTheme.qml:47` `missing-property` (`text`) sobre `QObject`: `Instantiator.objectAt()` devuelve `QObject`; la sonda es un `FileView`.
  - Regla: cualquier aviso de qmllint fuera de esta lista se investiga (causa y, si es un acceso real erróneo, corrección) antes de cerrar el hito. Si cambian las líneas, se actualiza la lista en el mismo commit.

## Supuestos sin verificar (no depender de ellos sin plan B)

Abiertos: S1 (solo el recurso a hicolor; el aviso de tema inexistente está verificado) · S2 escala 1,5.
Verificados: S3, S4, S5, S6, S7 (FR-MENU-17/06 y D5 en M0), S8, S9 y S10; y, en N3, el tooltip sobre `PopupWindow` sin grab (hover, foco y memoria en Hyprland, `tests/n3/local/tooltip.sh`); las pruebas de sway headless y dbusmock en ubuntu-latest (FR-DIST-07), en la PR #11 (`flake check` de flake, desktop y laptop en verde).

## IPC (etapa 4, aprobada)

`alkshell ipc call <target> <función>`; respuestas JSON; error `{"ok":false,"error":"…"}` sin cambiar estado; `monitor` vacío (`""`) → el monitor activo. IPC no admite argumentos opcionales, así que todo argumento es obligatorio. Ninguna función recibe comandos ni código.
debug.collect (solo con `ALKSHELL_DEBUG=1`: ejecuta `gc()`; no existe en el catálogo normal; `core/DebugIpc.qml`) · shell.status/errors/capabilities/config · menu/network/bluetooth.activate · notifications.toggle/toggleDnd · bar.toggle/open/close(monitor) · launcher.toggle(mode)/open(mode)/close (`mode` obligatorio, `""` = modo por defecto; hoy solo `""` y `apps`) · launcher.clearHistory (etapa B de L0, sin implementar) · profile.list/get/set(id) · power.list/get/set(policy) · popout.toggle/open(id, monitor)/close · state.persist/discard (solo con FR-CONF-05).

Patrón de IPC: el target vive en la capa que posee lo que maneja (`PowerIpc` en `services/`, `PopoutIpc` en `popouts/`) y lo instancia `shell.qml`. Solo los servicios registran capacidades en `core/Capabilities.qml`.

`shell.status` devuelve `ok`, `modules` (ids cargados), `failedModules`, `profile`, `config`, `monitors` (asignación por conector) y `bars`: una entrada `{screen, width, height}` por barra existente, con el tamaño en píxeles que dio el compositor (lista vacía si no se pudo crear ninguna) y `zones` {left, center, right}: `{x, width, cut, hidden}` (coordenadas de la barra; `hidden`: ids ocultos por falta de sitio). Cada barra lleva además `blocks`: `{id, x, y, width, height, tone}` del cuerpo de cada bloque mostrado, en coordenadas de la pantalla en que está la barra (sin el desplazamiento del monitor en el layout); los scripts P buscan los bloques ahí, no por color, y comparan el color medido con el `tone` (`a`, `b`, `c` o `none`) que lleva cada uno. Las pruebas la sondean para saber que la barra existe.

## Esquemas v1 (etapa 4, aprobada)

- `config.json`: `version` (entero de esquema), `profile`, `overrides`, `power.initial` (null = no imponer), `exec.terminal` (argv), `monitors.default` {visibility, hideDelay, height, modules{left,center,right}} + `monitors.<conector>` mezclado sobre default, `modules.<id>.action` {type popout|exec}, `modules.cputemp.sensor` {chip, label}, `popouts.<id>` {width, animation}, `launcher.grid/hidden/modes/keys`, `theme.colors`.
- Perfiles empaquetados en `theme/profiles/*.json`: animations.enabled/intensity/durationScale, transparency, shadows.enabled.
- `state.json`: `profile`, `launcher.history` {id: conteo}.
- Capas: predeterminados < config.json < state.json; objetos en profundidad, listas reemplazadas; valor inválido → el de la capa inferior válida más cercana, con aviso.

## Decisiones de N1b (aprobadas el 2026-12-08)

- Módulos: registro fijo `shell/modules/registry.js` (id → archivo QML), sin buscar en carpetas. Un módulo está habilitado si aparece en alguna lista de `monitors.*.modules` (incluida `default`); un id fuera del registro se descarta con aviso. Un `Loader` por módulo y por barra (en las barras, no en `Modules`); un deshabilitado no se crea. `Modules` es el registro: guarda la lista de habilitados y reúne los fallos que reportan los `Loader` (`reportLoaded`/`reportFailed`), agrupados por id. Las pruebas de n1b usan un contenedor de prueba, sin ventana, que hace de barra (modificado el 2026-12-09). Los módulos de prueba (correcto, error de sintaxis, import inexistente) viven solo en el harness de `tests/`, nunca en el paquete.
- Exec (`core/Exec.qml`): único archivo con `Process` y `execDetached`; nada de Exec se expone por IPC. Las aplicaciones se lanzan como servicio transitorio (desde L0); un comando de un adapter que falla deja un error atribuido a ese adapter.
- Monitores en pruebas: los automáticos usan las pantallas que haya (offscreen); la prueba con monitor headless de Hyprland es un script local aparte, ejecutado por el usuario en su sesión.
- Caídas (aprobado el 2026-12-09, NFR-REC-01): la unidad lleva `QS_DISABLE_CRASH_HANDLER=1` para que una caída termine el proceso y el reinicio (`Restart=on-failure`) y su límite (`StartLimitBurst`) los gestione systemd; el coredump queda con el PID principal. Solo en la unidad: `bin/alkshell` a mano conserva el manejador para depurar (lo comprueba `wrapper-env`). Se pierde el informe con traza del crash reporter.
- Arranque sin compositor (defecto visto en las pruebas de L0, 2026-12-31): al salir con `hl.dsp.exit()` Hyprland muere antes de que pare `graphical-session.target`, la shell sale con 255 y `Restart=on-failure` la relanzaba contra un compositor que ya no estaba (ABRT con volcado; 4 veces en el laptop; `start-limit-hit` en anidado). La unidad lleva `ExecCondition=…/hyprctl -q version`: un código de 1 a 254 salta el arranque sin fallo ni reinicio (queda un relanzamiento saltado). Una caída con el compositor vivo sigue reiniciando. Contrapartida: si `hyprctl` no obtiene respuesta de un compositor vivo al arrancar, la shell no arranca ni reintenta. No se usa `RestartPreventExitStatus=255`. Prueba: `tests/l0/logout.py`.
- Parada de la unidad: `ExecStop=-<quickshell> kill --pid $MAINPID`, para que la shell salga de forma ordenada y escriba lo pendiente (SIGTERM no ejecuta QML). Se usa `--pid` porque el kill por config depende de la pantalla y no distingue dos instancias del mismo paquete, y no se puede combinar con el wrapper (`QS_CONFIG_PATH`); por eso no es `alkshell kill`. El prefijo `-` (2026-12-26): tras una salida limpia, systemd ejecuta `ExecStop` con `$MAINPID` vacío; sin el prefijo ese fallo reiniciaba la shell (`Restart=on-failure`) y con él la unidad queda `inactive`, `Result=success`. Las caídas siguen reiniciando. Contrapartida: también se ignora un fallo real de `quickshell kill`, y la línea de `--pid` sigue saliendo en el journal.
- Perfil: `profile.set` escribe `state.json` al momento; el retardo queda solo para `launcher.history`. Si la escritura falla, el perfil queda aplicado en memoria con un aviso y se reintenta en el siguiente cambio.

## Decisiones de N2 (aprobadas el 2026-12-09)

- Referencia de diseño: la barra actual de Waybar (config-of-nixos `dev` 2de2864); FR-BAR-05 se mide contra sus capturas.
- Divisores: los dibuja la barra, no son módulos. La regla simplificada de N2 la sustituye la de N3, etapa B.
- Tonos: `modules.<id>.tone` ∈ {a, b, c}; el tono por defecto lo declara cada módulo (workspaces a, time c, date b, battery c). Paleta: `toneA` #0A131D, `toneB` #122131, `toneC` #1C2D3E.
- `time`: `<U+F43A> HH:mm`; `date`: ` <U+F0E17> dd-MM`. Fuente: `SystemClock` con precisión de minutos.
- Margen lateral fijo de 4 px y `monitors.default.height = 42`.
- Excepción de NFR-MNT-02: `time` y `date` usan `SystemClock` de `Quickshell` directamente (fuente de tiempo; no ejecuta nada ni consulta el sistema). Los módulos nunca usan `Exec`, `Quickshell.Hyprland` ni `Quickshell.Services.*`; un check estático lo comprueba.
- Renombrado: los archivos de módulo son `*Module.qml` (comparten nombre con los adaptadores de `services/`).
- Tema de iconos (S1, FR-CONF-18): al arrancar, `core/IconTheme` busca `icons/<tema>/index.theme` en `$XDG_DATA_HOME`, cada dir de `$XDG_DATA_DIRS` y `~/.icons` (con `FileView`, sin `Process`) y avisa si no existe; Qt y Quickshell no avisan.
- Fuente: `theme.font.family` (`JetBrainsMono Nerd Font`) y `theme.font.size` (16), en negrita; la shell no la instala (FR-CONF-19: aviso si no se resuelve).
- Opacidad del fondo de la barra: α = 1 − `transparency` efectiva (perfil y `overrides`); balanced y expressive 0,20, minimal 0.
- Workspaces: clic con `Exec.hyprDispatch(["hl.dsp.focus({ workspace = <id> })"])` (id entero validado); sin número fijo, solo los que existen en Hyprland (desviación conocida de FR-BAR-02 en la laptop, a resolver en config-of-nixos fuera de N2). Excepción de FR-BAR-09: cambiar de workspace no lleva IPC propia, porque ya tiene atajo en Hyprland.

## Decisiones de M0 (aprobadas el 2026-12-10)

- Popouts: sin animación en M0 (`popouts.<id>.animation` se acepta en el esquema y se ignora). `animations` y `shadows` de los perfiles siguen provisionales.
- El popout de energía se queda abierto tras elegir una política (decisión del usuario).
- Glifo del módulo `power`: U+E843, el mismo que `custom/distro` en `waybar.nix` (config-of-nixos c14eed5, desktop y laptop). (La etapa 2 usó U+F313 por error.)
- Tooltips de la hora y de la batería: aplazados en M0 y hechos en N3 (FR-BAR-11).
- FR-MENU-09 (criterio final, aprobado el 2026-12-31 antes de medir en las sesiones reales): por popout, shell recién arrancada y 20000 ciclos, sobre la Pss sin archivos (la total menos la de las regiones respaldadas por un archivo con ruta; `memfd` y `/dev/shm` cuentan como memoria), muestreada cada 50 ciclos: pendiente entre los ciclos 4000 y 20000 ≤ 0,2 kB/ciclo; media de los últimos 250 ciclos menos la de los 250 primeros ≤ 8192 kB; todas las aperturas aceptadas y sin avisos. Lo aplican `tests/m0/local/{memory.sh,memory_verdict.py}` (unos 45 min por popout). El tope subió de 5120 a 8192 kB al ver series sin fuga de hasta 5879 kB, sobre todo por calentamiento. No habrá más cambios: si falla, se documenta el incumplimiento. Sustituye a los de 300 y 10000 ciclos, cuyos fallos quedan en las observaciones del hito 26.11.
- Calendario (popout `date`): solo vista de mes (sin vista de año); semana desde el lunes; nombres de meses y días en inglés, fijos (no dependen del locale); la página se fija al abrir el popout (un cambio de día mueve «hoy», no la página); izquierda y derecha cambian de mes, Enter vuelve al mes actual, Escape cierra.

## Decisiones de N3 (aprobadas el 2026-12-11)

Reglas y criterios: especificación rev 292 (FR-BAR-04 detalle de N3, FR-BAR-08 a 11, FR-MENU-11, FR-MENU-14, NFR-PERF-01, FR-DIST-07). Valores no fijados por la especificación: referencia config-of-nixos `dev` 2de2864 (`waybar.nix` de cada equipo y `modules/home/waybar/style.css`); cada valor elegido sin referencia se lista en el informe.

- Etapas, cada una termina con informe y espera aprobación: 0 (CI y verificación de tooltips), A (indicadores con sondeo: `cputemp`, `memory`, `cpu`, `backlight`), B (sesión: `window`, `menu`, `powermenu`, `monitor`, `usb`, visibilidad e IPC `bar.*`, barra secundaria del desktop), C (`audio`, `mpris`, `notifications`, `network`, `bluetooth`).
- Acciones `exec` sin valor por defecto (salvo las que la especificación fija): si no hay acción en `config.json`, el clic no hace nada.
- Excepciones de IPC de FR-BAR-09: solo las acciones que ya tienen tecla en Hyprland (workspace, volumen y silencio, brillo, powermenu, monitor, usb; y, desde el 2026-12-16, play/pausa de `mpris`: `XF86AudioPlay`/`Pause` con `playerctl` en los dos equipos). Las `exec` sin tecla (`menu`, `network`, `bluetooth`, `notifications`) tienen IPC.
- Tooltips: FR-BAR-11 es V1-deseable y entra en N3 solo si pasa la verificación de la etapa 0 (hover, foco y memoria en Hyprland, en los dos equipos). El umbral de memoria se propone con los datos de ambos.
- IPC de las acciones `exec` sin tecla (aprobado el 2026-12-11): `menu.activate`, `network.activate`, `bluetooth.activate`, `notifications.toggle` y `notifications.toggleDnd`, sin argumentos; sin acción configurada responden `{"ok":false,…}` (salvo `menu`, que desde L0 abre el launcher). Los targets viven en `bar/` (las acciones `exec` de los módulos son de esa capa) y `shell.qml` solo los instancia.
- Tooltip (style.css 2de2864): fondo sólido (`theme.colors.background`), borde de 2 px `theme.colors.tooltipBorder` (#6E8A86, clave nueva con ese valor por defecto), radio de 10 px, relleno horizontal de 6 px y vertical de 0, fuente en peso normal. Hora en 12 h como `{:%I:%M %p}` (`07:55 PM`). Prueba T: suite `n3` (aparición forzada con un target `harness`, porque sway headless no tiene puntero); el hover, el foco y la memoria solo se prueban en Hyprland (`tests/n3/local/tooltip.sh`).
- La barra secundaria del desktop es solo configuración (`monitors.<conector>.modules`), sin código propio.
- CI (FR-DIST-07): `.github/workflows/ci.yml`, un solo `nix flake check -L` con el nixpkgs de `flake.lock` (26.11, el de los dos equipos; desde el 2026-12-31, antes una matriz por host). El ruleset de `main` exige `flake check (flake)`, `(desktop)` y `(laptop)`: los dos últimos solo repiten el resultado del primero.

### Etapa A (aprobada el 2026-12-13)

- Listas por defecto (FR-BAR-02, NFR-PERF-01): la barra de la referencia en su orden, creciendo con cada etapa. Ahora: left [workspaces]; center [cputemp, memory, cpu, power, time, date]; right [backlight, battery].
- Si falta hardware (batería, retroiluminación, sensor de temperatura, adaptador Bluetooth), el módulo se oculta y se registra a nivel info: no va a `shell errors` ni al indicador. Si falta un programa o un servicio (SwayNC, power-profiles-daemon), se mantiene el aviso de FR-MENU-11. La capacidad se declara como hardware al registrarla (`Capabilities.register`, cuarto argumento). Un sensor configurado que no existe sí avisa (error de configuración).
- Sensor de temperatura: `modules.cputemp.sensor` {chip, label}; sin él, `k10temp/Tctl` o `coretemp/Package id 0`.
- Mensajes debug: apagados por defecto; `ALKSHELL_DEBUG=1` o `programs.alkshell.debug`. Van solo al journal, no al registro en memoria. FR-BAR-08 se comprueba con debug activado.
- Temperatura con un decimal; `cpu` oculto hasta la segunda muestra (1 s); `backlight`: primer dispositivo, vigilancia del archivo y sondeo de respaldo de 5 s, en pausa con la barra oculta; el paso no lineal de `brightnessctl -e4` es el de la referencia.

### Etapa B (aprobada el 2026-12-13)

- FR-BAR-05 completa (cierra la desviación «parcial (divisores)»): `"fade-out"` y `"fade-in"` son palabras reservadas en las listas de zona (`core/Groups.js`). `fade-out` cierra con ▓▒ el grupo del módulo anterior; `fade-in` abre con ▒▓ el del siguiente; una marca se descarta con su módulo de al lado y no produce aviso de id inexistente.
- Tono `none`: sin fondo ni divisores, no pertenece a ningún grupo. Por defecto en `menu`, `window`, `powermenu` y `monitor` (en la etapa C, `mpris` y `notifications`). Entre un `fade-out` y un `fade-in` sin ningún bloque visible, las dos marcas se descartan y los grupos se unen con el divisor normal.
- Divisores: un grupo abre con U+E0B6 (▒▓ tras `fade-in`) y cierra con U+E0B4 (▓▒ con `fade-out`). Entre vecinos va U+E0B6 (tono siguiente sobre el anterior), y U+E0B4 (anterior sobre el siguiente) en los grupos abiertos con ▒▓.
- Listas por defecto: left [menu, workspaces, window]; center [cputemp, memory, cpu, fade-out, power, fade-in, time, date]; right [backlight, battery, fade-out, powermenu].
- IPC: `bar.toggle/open/close(monitor)`; `""` actúa sobre el monitor activo. Un popout no se abre en una barra oculta: error.
- Modo `auto`: empieza oculta, aparece con el cursor en el borde superior (superficie de 1 px, `alkshell-bar-edge`, permanente), se oculta `hideDelay` después de que el cursor salga, nunca con un popout abierto o el cursor encima, y no reserva espacio. `bar.open` la muestra y arranca la cuenta.
- Hover según `style.css`, módulo por módulo (`hoverStyle` del módulo), y solo en bloques cuyo clic hace algo: `menu` y `date` cambian el texto (`hoverForeground` al 75 %); `powermenu`, el fondo (`hoverBackground`, radio 16); `power` y el resto, nada. Los botones de `workspaces` cambian fondo (radio 16) y texto, salvo el enfocado, que conserva el acento. En la etapa C, `network`, `bluetooth`, `mpris`, `audio` y `notifications` cambian solo el texto.
- FR-BAR-08: cada módulo sondea solo mientras su barra se muestra (`modules/PollUser.qml`).

### Etapa C

- Anchos (2026-12-16): las zonas no se solapan. La central se centra y tiene prioridad; izquierda y derecha usan lo que queda a cada lado, con 8 px de separación (sin central: media barra cada una, o lo que la otra deje libre). Los módulos elásticos (`mpris`, `window`; `fullWidth`/`widthLimit` en el contrato) recortan con «…» y se reparten el sitio (mínimo 48 px); 60 y 50 caracteres siguen siendo el máximo. Si aun así no cabe, una zona lateral oculta bloques enteros: primero `mpris`, después `window`, después desde su extremo interior; `menu`, `workspaces` y `powermenu` nunca. Los divisores y las marcas se recalculan como con cualquier módulo oculto, y cada cambio deja una línea debug con los ids (`bar/Fit.js`, `bar/Zone.qml`).
- Limitación: la zona central no oculta bloques; si no cabe en la pantalla se corta. También se corta una zona lateral donde ni los tres que no se ocultan caben.

- Acciones `exec` (aprobado el 2026-12-16): la forma de «Restricciones técnicas». El esquema rechaza un `argv[0]` con `=`. `--wait` conserva el código de salida (FR-CORE-09), pero `stderr` va al journal de la unidad transitoria (`run-*.service`), no al error de la shell. `hyprctl dispatch` sigue directo, porque se interpreta por stdout. En las pruebas, `tests/stubs/systemd-run` hace de gestor de usuario.

- Servicios: `Audio`, `Media`, `NetworkStatus`, `BluetoothStatus` y `SwayNc` (`services/`). Volumen: se lee de `Quickshell.Services.Pipewire` y se escribe con `wpctl` (rueda ±5 %, tope 100 %; clic `set-mute toggle`). `wireplumber` y `swaynotificationcenter` van en el PATH de la unidad.
- Acciones `exec` por defecto (`modules/registry.js`, `DEFAULT_ACTIONS`): solo `audio` y `notifications` (`swaync-client -t -sw`; el clic derecho, fijo, `-d -sw`).
- SwayNC: `swaync-client -D -sw` hasta 5 veces cada 2 s; si no responde, aviso y el módulo queda apagado hasta reiniciar. Después, suscripción `-swb` (`Exec.subscribe`), que se rehace a los 5 s si termina.
- `mpris`: oculto sin reproductor sonando o en pausa. El clic izquierdo pausa o reanuda con el servicio Mpris (`primary()` del contrato de módulo; una acción configurada tiene prioridad). Sin IPC (excepción de FR-BAR-09).
- `playerctld` no es un reproductor (2026-12-26): es un proxy de MPRIS que copia al que cree activo. Quickshell lo registra como cualquier nombre `org.mpris.MediaPlayer2.*` (de ahí los WARN `quickshell.dbus.properties … NoActivePlayer` sin reproductor activo, que no se pueden evitar desde QML) y `Media.qml` lo descarta por su `dbusName`, para no mostrar la pista dos veces ni pausar un reproductor distinto del mostrado. Prueba en `tests/n3/media.sh`.
- Márgenes (style.css): network 4 px izquierda y 6 px derecha; bluetooth 5 px; mpris y notifications 12 px.
- Un módulo elástico mide su texto con `TextMetrics`, y su ancho natural no lee nunca el recortado: con `Text.implicitWidth` o `body.width` hay bucle de bindings (2026-12-16).
- El `HoverHandler` de la barra va en un ancestro del contenido (`Bar.qml`). En un hermano por debajo, el `HoverHandler` de cada bloque se queda con el puntero y la barra solo lo veía en los huecos: el modo `auto` se ocultaba con el puntero sobre un bloque (medido con un puntero real en sway; `11787b7` tenía el mismo defecto y pasaba `session.sh` porque `x=960` caía en un hueco).
- La posición de la central y el hueco de cada lado se calculan en un solo binding (`Bar.qml`, `content.room`): por separado, un lado usaba durante un instante el ancho nuevo con la posición antigua y ocultaba bloques (medido el 2026-12-16).
- Tooltip siempre mapeado (2026-12-20): el `PopupWindow` se crea con la barra y no se desmapea; ocultarlo es no dibujar (`open`, texto vacío, rectángulo oculto) y quedar en 1×1 bajo el extremo izquierdo de la barra, con la región de entrada vacía (sin el 1×1 conservaba el último fotograma recortado: lo vio `n3`). En sway, cambiar solo `visible` u `opacity` del rectángulo no repinta el popup: lo que lo repinta es el cambio de texto y de tamaño al aparecer. En 1000 y 3000 ciclos la memoria que no es de archivos (anon, JS, wl_shm) se queda plana tras el calentamiento (+0,5 MB, igual a 1000 que a 3000 ciclos), frente a +1,7 MB y subiendo con desmapear en cada ciclo. En Hyprland (`MEM_ONLY=1 tooltip.sh 3000` sobre `time`, desktop) la pendiente de los ciclos 1501–3000 fue −0,10 kB/ciclo, el máximo +11 kB sobre el reposo y tras dos `gc` −353 kB, sin avisos (criterio de FR-BAR-11, especificación rev 324).
- Caída al destruir una barra con el tooltip mapeado (2026-12-21): volcado del laptop (Hyprland, `quickshell -p ./shell`), SIGSEGV en `QGuiApplicationPrivate::processExposeEvent` ← `QWindow::setVisible` ← `ProxyWindowBase::setVisibleDirect` ← `PopupAnchor::onWindowDestroyed` ← destructor de la barra. Un `PopupWindow` mapeado cuya ventana ancla muere se desmapea desde dentro del destructor de esa ventana. Con sway headless no se reproduce (40 paradas con `quickshell kill` y monitor quitado, con el tooltip oculto y visible, sin caída); la causa sale de la traza, no de una repetición. `Tooltip.detach()` (llamado en `Component.onDestruction` de la barra) lo desmapea antes. En Hyprland 0.55.4 (`tests/n3/local/hypr-teardown.sh`, monitor headless simulado, 10 ejecuciones por caso) ni `eb25d9f` ni `a9745ee` caen con la instancia de prueba (rc 0, sin volcados nuevos): no se reprodujo allí, así que `detach()` no queda demostrado como la corrección. Además `Monitors.bars` conservaba la barra del monitor quitado y `shell status` fallaba hasta reiniciar (`Monitors.dropBar`).
- Tooltip y popout siguen a su bloque (2026-12-17): su `anchor.rect` es un binding sobre la cadena de `x` de los ancestros del botón (`bar/Place.js`; `mapToItem` no es reactivo), así que se recolocan cuando la zona cambia de ancho, sin cerrarse. Verificado en sway (`media.sh`, ±1,5 px); en Hyprland, `xdg_popup.reposition`, a comprobar con `tooltip.sh`.
- Contenido de los tooltips (FR-BAR-11, aprobado): formatos de `tooltip-format` de `waybar.nix`, en inglés y desde `modules/Format.js`; sin tooltip si el módulo no existe por hardware. `time` `07:55 PM`; `battery` `Discharging: 1h 0min`, `Charging: 0h 45min`, `Fully charged`, `Not charging`, `Empty`; `memory` `Memory: 6/15 GiB`; `power` `Power profile: <política>`; `network` Wi-Fi `Network: x`, `IP: a/len`, `Signal: N%`, cable `Ethernet` más `IP:`, `Disconnected`, `Wi-Fi disabled`; `bluetooth` `Device: <nombre>` por dispositivo, `No device connected`, `Bluetooth off`; `audio` `Output: <descripción del sink>`. Desviaciones de Waybar: `power` usa el nombre de política de la shell (`normal`, no el `balanced` de ppd); el cable muestra la IP en lugar de la puerta de enlace; Bluetooth no distingue rfkill de apagado. La IP la da `ip -j -4 addr show` (`iproute2` en `runtimeDeps`; `services/NetParse.js`) y se relee al cambiar de dispositivo o estado y cada vez que el tooltip de `network` va a aparecer (`Block.pointerOver` llama a `tooltipRequested()` del módulo), sin sondeo.
- Rueda (audio y backlight, `modules/WheelSteps.qml`): el ángulo se acumula y se da un paso (5 %) por cada ±120, en el sentido de la suma y conservando el resto. Qt convierte 1 px de scroll continuo (touchpad) en 12 unidades: 10 px de recorrido son un paso. Una pasada larga del dedo da decenas de pasos; no es un fallo de acumulación (probado con `tests/pointer.py`, `scroll` y `wheel`, 2026-12-18).
- Procesos de `Exec.subscribe` (`swaync-client -swb`): terminan con la shell en la unidad (cgroup) y en una salida ordenada (`quickshell kill`, verificado el 2026-12-16); en una instancia a mano matada con una señal quedan huérfanos, porque ninguna señal ejecuta QML (decenas en el laptop tras las pruebas). Los scripts matan el árbol (`kill_tree`).
- Bluetooth sin hardware (2026-12-17): `Quickshell.Bluetooth` avisa («Failed to create DBusObjectManagerInterface for org.bluez») al crear su gestor de objetos si `org.bluez` no tiene dueño en el bus del sistema. `BluetoothStatus` lo comprueba antes (`busctl … NameHasOwner`) y no toca `Bluetooth` si no lo tiene; una conexión de adaptador en caliente sin `bluetoothd` en marcha no se detecta hasta reiniciar la shell.
- Qt avisa «Unable to determine system time zone» si falta `TZDIR` (NixOS): la unidad lo hereda del gestor de usuario; una instancia a mano desde un terminal puede no tenerlo.
- `modules.network.essid` (booleano, por defecto `false`): con Wi-Fi, «{icono} {essid}», como el `waybar.nix` del desktop. El desktop va por cable y no la activa.
- Diferencia deliberada con la referencia (decisión del usuario, 2026-12-16): `notifications` muestra campana o campana tachada más el número, no los iconos vacíos con punto de `waybar.nix`.
- IPC: `network.activate`, `bluetooth.activate`, `menu.activate`, `notifications.toggle` y `notifications.toggleDnd`; targets en `bar/`.
- Divisores: entre vecinos del mismo tono no hay divisor, salvo donde se descartó un par `fade-out`/`fade-in`.
- Pruebas (`tests/n3/media.sh`): PipeWire privado sin WirePlumber (`fixtures/pipewire.conf`) con `wpctl` real; dbusmock `networkmanager` (hay que añadirle `GetAllDevices`; los dispositivos tardan unos segundos en aparecer) y `bluez5`; reproductor MPRIS falso y `swaync-client` de mentira.

## Decisiones de L0 (aprobadas el 2026-12-26)

Nada de esta sección está en `main`. En la rama `l0-launcher` está la etapa A (aplicaciones); modos, ventanas, historial, teclas reasignables y «En ejecución» siguen sin implementar.

Reglas y criterios: especificación rev 362 (FR-LAUN-01 a 16, FR-BAR-04 y 06, FR-SEC-06, 10 y 11).

- Aspecto (FR-LAUN-09): un popout más, sobre el popout actual y **sin unirse a la barra**; rejilla 5×3 con desplazamiento, 544 px de ancho, casillas de 104×100 e iconos de 44 px; listas de una columna con iconos de 20 px y el mismo tamaño de popout. Configurables. `exp/menus` es solo referencia.
- Barra oculta (FR-BAR-06): el launcher es la excepción: muestra la barra del monitor activo sin reservar espacio; al cerrarse se oculta (en `auto`, tras `hideDelay`; si no, enseguida), también si no llega a abrirse. Mientras está abierto con la barra oculta o algo a pantalla completa en su monitor, la barra pasa a la capa overlay. `bar.open` con el launcher abierto la deja visible y reservando; `bar.close` cierra los dos.
- Botón `menu` (FR-BAR-04): el clic abre el launcher bajo el botón y `menu.activate` lo abre centrado; una acción `exec` configurada tiene prioridad en los dos.
- Teclas (FR-LAUN-05): el foco está siempre en la búsqueda. Flechas en cuatro direcciones, Ctrl+J/K abajo y arriba, Tab y Shift+Tab casilla siguiente y anterior, Shift+Derecha e Izquierda cambian de modo, Enter ejecuta, Esc cierra. Reasignables.
- Modos (FR-LAUN-04): aplicaciones y ventanas (más «En ejecución» si entra); `launcher.modes` fija cuáles y su orden, el primero es el de inicio.
- Lanzamiento (FR-LAUN-07): `systemd-run --user --quiet --collect --expand-environment=no --slice=app-graphical.slice --property=ExitType=cgroup --property=PartOf=graphical-session.target --property=WorkingDirectory=-<ruta> --unit=app-alkshell-<id>@<aleatorio>.service --description=<nombre> -- env -- <argv>`, con UWSM o sin él. La carpeta es la que declara la entrada; si no declara ninguna o es relativa, la del usuario. Etapa 0 medida en la laptop (Hyprland 0.57.2 anidado, 2026-12-31); teclado, cierre de sesión y desktop, al final de la etapa A.
- «En ejecución» (FR-LAUN-16): condicionado a que la etapa 0 confirme que detecta y cierra Steam en los dos equipos y que las aplicaciones de uso diario casi no dejan unidades activas. Shift+Supr detiene tras confirmar.
- Ocultas (FR-LAUN-02, aprobado el 2026-12-31): `launcher.hidden`, lista de identificadores `.desktop` (el nombre del archivo sin `.desktop`) que no se muestran; vacía por defecto. Un identificador sin entrada no es un error. Es la vía para lo que Rofi oculta por `OnlyShowIn`, `NotShowIn` o `TryExec`, claves que la shell no lee.
- Iconos (FR-LAUN-02 y 09): nombre e icono; sin icono, glifo genérico.
- Búsqueda (FR-LAUN-02, FR-SEC-11): sin distinguir mayúsculas ni acentos, todas las palabras en cualquier orden; letras salteadas solo en el nombre. Máximos: 128 caracteres y 200 resultados. El log no registra consultas ni títulos (FR-SEC-10).
- Historial (FR-LAUN-06): `launcher.history` en `state.json`; sin texto, lo más usado primero; con texto, solo desempata; se borra por IPC.
- Avisos en las pruebas de memoria (FR-LAUN-11, aprobado el 2026-12-31): un aviso de Qt sobre un archivo de icono defectuoso del tema del usuario no es un fallo; se cuenta y se muestra aparte. `qt.svg` no se silencia en la unidad. Cualquier otro aviso nuevo es un fallo. `tests/l0/logcheck.py` los clasifica (aparte, además, los ya conocidos: `playerctld` sin reproductor y el rechazo del portal al arrancar).
- Fuera del hito: comandos (FR-LAUN-03) y FR-LAUN-10, 12, 13, 14 y 15.
- Decisión 12 (2026-12-31): atajo global `alkshell:launcher` (`GlobalShortcut`; la tecla la asigna el usuario en `hyprland.lua`) además del IPC. El `PATH` de la unidad enlaza solo `hyprctl`, sin `uwsm` (FR-DIST-04, rev 360): ya nada lo usa. Topes de FR-LAUN-11 y NFR-PERF-02, fijados antes de medir el launcher real. Steam y «En ejecución» se verifican antes de la etapa C.

Etapa A (plan aprobado el 2026-12-31):

- Una entrada cuyo programa contiene `=` se rechaza con un error y no se lanza: `env --` la leería como una variable.
- El popout `launcher` declara en `popouts/registry.js` su módulo (`menu`); se abre por IPC aunque `menu` no esté en ninguna barra.
- Claves: `launcher.grid` {`columns`, `rows`, `cellWidth`, `cellHeight`, `iconSize`}; ancho = columnas × casilla + 24 (544 por defecto). Un `popouts.launcher.width` menor que la rejilla se ignora con un aviso. Modos `apps` y `windows`; en la etapa A solo valen `""` y `apps`.
- FR-LAUN-11 (20000 ciclos): en la etapa A se mide en un Hyprland anidado. Desviación: FR-MENU-09 pide la sesión real; esa pasada la hace el usuario al cerrar L0.
- Barra bajo pantalla completa (FR-BAR-06): cambiar `WlrLayershell.layer` en una superficie ya mapeada no basta. Quickshell 0.3.2 confirma el cambio (`commit`) solo al dibujar un fotograma y una superficie tapada no recibe ninguno (visto en Hyprland 0.57.2 anidado). `Bar.prepare` desmapea y vuelve a mapear la barra antes de abrir el launcher, con el tooltip retirado y sin popup anclado. Límite: si una ventana pasa a pantalla completa con el launcher ya abierto, la barra no sube. Prueba: `tests/l0/cover.py`.
- Teclas que cierran un popout (defecto visto en las pruebas de la etapa A, 2026-12-31): cerrar al pulsar devuelve el foco con la tecla aún abajo; la otra ventana la recibe en `wl_keyboard.enter` (Wayland) y XWayland la repite (reproducido en Hyprland 0.57.2 anidado con `launcher`, `power` y `date`). `PopoutController.closeByKey` actúa al pulsar (Enter lanza ya) y cierra al soltar todas las teclas pulsadas en el popout; si el evento de soltar no llega, a los 1,5 s sin pulsaciones (una tecla mantenida repite) y siempre a los 10 s. Con la repetición desactivada o con un retardo mayor de 1,5 s, una tecla mantenida más de 1,5 s llegaría a la otra ventana. Los cierres por IPC, atajo o clic no esperan. Prueba: `tests/l0/leak.py` (`wev` y `xev` detrás, a pantalla completa).
- `DesktopEntries` se vacía y se vuelve a llenar cada vez que un teclado se conecta o se desconecta (cada `wtype` lo hace; visto en Quickshell 0.3.2 sobre Hyprland anidado). El launcher conserva la selección; las pruebas con teclas esperan antes y después de pulsar.
- Quickshell añade las entradas de una en una, todas en el mismo turno (71 cambios con 70 aplicaciones, 0.3.2); sin agruparlos la rejilla se reconstruía en cada uno. `services/Applications` publica `entries` una vez al final del turno (`Qt.callLater`; `tests/l0/popout.sh`), y la medida de los nombres sigue guardada (`fitted` en `LauncherPopout`).
- Medidas de la etapa A: `tests/l0/measure.py` (anidado, con las aplicaciones de la máquina). La pasada de FR-LAUN-11 en la sesión real: `tests/l0/local/memory.sh`.

## Hito 26.11 (cerrado el 2026-12-31)

Los dos equipos en 26.11 (Hyprland 0.57.2, Quickshell 0.3.2), sin pruebas pendientes según el usuario y FR-MENU-09 cumplido en los dos. Fusionado en la PR #16 de Alkshell (`f5f3252`) y las PR #45 y #46 de config-of-nixos; la especificación (rev 346) recoge 26.11. 26.05 se retiró sin soporte doble; `stateVersion` no cambió. config-of-nixos fija `f5f3252` con `programs.alkshell.enable = false` en los dos equipos: no hay unidad `alkshell`.

Registro completo y órdenes: [observaciones del hito](https://claude.ai/artifact/TRihRYRXgrGhGarXiKpkM3).

- Lo medido con Quickshell 0.3.0 y Hyprland 0.55.4 conserva su versión; no se traslada a 0.3.2 ni a 0.57.2 sin volver a medirlo.
- La excepción de pruebas del hito (parar instancias en la sesión) terminó con él. **Ninguna prueba para, reinicia ni mata una instancia de la shell en la sesión del usuario**: se hace en un Hyprland 0.57.2 anidado (`tests/nested/`). Los scripts de `tests/n3/local/` y `tests/m0/local/` que detienen o reinician instancias no se ejecutan en la sesión.
- El perfil de retorno `nixos_2605` se borra solo con autorización.

## Pendiente

- `bar/Bar.qml:277` (`content.room`): aviso `Binding loop detected for property "room"`, sin corregir (no en el hito 26.11). Visto en Hyprland 0.57.2 anidado, en 26.11 y 26.05, no en la sesión del desktop. Para reproducirlo: Hyprland anidado con `tests/nested/hyprland.lua`, cuya ventana `WAYLAND-1` mide 1280×720 y donde la barra con la configuración por defecto no cabe; shell recién arrancada con `ALKSHELL_DEBUG=1`, y buscar el aviso junto a las líneas `hidden for lack of room`. No hace falta abrir popouts; no sale en todas las ejecuciones (en unas sí y en otras no con los mismos pasos).

## Límites conocidos

- Sin reproductor activo, `playerctld` hace que Quickshell registre avisos `quickshell.dbus.properties … NoActivePlayer`; no se pueden evitar desde QML (la shell lo descarta como reproductor, ver Etapa C).
- Bluetooth no distingue rfkill de apagado (un solo texto `Bluetooth off`).
- qmllint: 71 avisos conocidos, todos limitaciones del linter (lista en «Restricciones técnicas»).
- Memoria con popouts (26.11): la Pss oscila de 1,4 a 1,7 MB con el montón JavaScript de QML (periodo de 3400 a 6900 ciclos); una ventana corta no distingue esa oscilación de una fuga (de −0,38 a +0,39 kB/ciclo en 4000 ciclos).
- Rueda sobre workspaces (FR-BAR-02): fuera de la v1 (ver abajo).
- Fuga en libwayland (1.21 a 1.26 y `main`; diagnosticada el 2026-12-31): cada apertura de un popout puede dejar sin liberar el proxy `wl_surface` del popup (96 B; con `date`, de 0,45 a 0,6 por apertura, unos 0,05 kB por ciclo). libwayland no suelta la referencia de un argumento de un evento en cola si el objeto se destruye antes de despacharlo. No se puede evitar desde QML. Aviso a upstream redactado en las observaciones del hito, sin enviar.
- La zona central no oculta bloques si no cabe. Un `PanelWindow` destruido con el tooltip mapeado cayó una vez en el laptop; `Tooltip.detach()` es la mitigación, no se reprodujo en Hyprland ni en sway.

## Desviaciones conocidas

- Rueda sobre workspaces (FR-BAR-02): fuera de N3; depende del plugin split-cycleworkspaces y no se ha comprobado su equivalente `hl.dsp.*`.
- NFR-MNT-03: ni los checks ni el CI informan la versión de Quickshell ni fallan si está fuera de rango (no se encontró esa comprobación en `nix/`, `tests/` ni `ci.yml`, 2026-12-31). Pendiente, fuera del hito 26.11.

## Hitos (etapa 5, aprobada)

N0 Esqueleto → N1 Núcleo → N2 Barra base → M0 Popouts y energía → N3 Barra completa. Después: L0 (launcher), M1 (audio, red, Bluetooth), M3 (fondos) y los V1-deseable que el usuario decida. Cada hito se cierra con la aprobación del usuario.

Estado: N0, N1, N2, M0, N3 y el paso a NixOS 26.11 cerrados. En curso: L0 (retomado el 2026-12-31, rama `l0-launcher` desde `f5f3252`), etapa A implementada y pendiente de las pruebas P del usuario ([observaciones de L0](https://claude.ai/artifact/Tgo8ARLKPSnnQgiwDpmvTs)).

## Instancias de prueba y rebuild

- Instancia a mano: el `quickshell` real, no el envoltorio (`bin/alkshell` fija `QS_CONFIG_PATH`, que excluye `--id` y `--pid`): `QT_QPA_PLATFORM=wayland QT_QUICK_BACKEND=software quickshell -p shell`, sin `QT_QPA_PLATFORMTHEME`, con `ALKSHELL_DEBUG=1` si hacen falta los mensajes, `TZDIR` del gestor de usuario y su propio `XDG_CONFIG_HOME`/`XDG_STATE_HOME`. Con la unidad instalada, su ejecutable sale de `systemctl --user show alkshell -p ExecStart` (es el envoltorio); sin ella, de `nix build`.
- IPC contra una instancia: `quickshell ipc --id <id> call shell status` (el id sale de `quickshell list --all`) o `--pid <pid>`; ambos verificados el 2026-12-26. `alkshell ipc --id …` falla («Instance Selection excludes Config Selection»).
- Rebuild con el Alkshell local, sin push ni tocar `flake.nix`: `sudo nixos-rebuild test --flake ~/nixos#<host> --override-input alkshell "git+file://<ruta del repo>?ref=<rama>&rev=<commit>" --no-write-lock-file`. El flake solo ve archivos con seguimiento de git (uno nuevo sin `git add` falta en el paquete). En las pruebas nunca `switch`.
- Pruebas locales (las ejecuta el usuario en Hyprland): `tests/n3/local/{tooltip,perf,media,session,indicators,mechabar,cold-start,hypr-teardown}.sh` y `tests/m0/local/{popouts,memory}.sh`. `memory.sh` reinicia la unidad `alkshell` antes de cada popout y exige Hyprland 0.57.x, así que hoy no se puede ejecutar en la sesión (ver «Hito 26.11»).
