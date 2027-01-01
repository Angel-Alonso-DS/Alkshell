# L0, etapa A: pruebas en la laptop

Nada de esto se ha ejecutado en la sesión real. `~/nixos` no se modifica: se activa desde una copia.

## Activar

```bash
cp -a ~/nixos ~/alkshell-pruebas/l0-a/nixos-prueba
sed -i '/programs.alkshell = {/,/};/ s/enable = false;/enable = true;/' ~/alkshell-pruebas/l0-a/nixos-prueba/laptop/home.nix
git -C ~/alkshell-pruebas/l0-a/nixos-prueba diff            # solo debe cambiar esa línea

# Opcional (paso 14): ocultar las 7 entradas que Rofi no muestra. El diff pasa a tener dos líneas.
sed -i 's/settings = { version = 1; };/settings = { version = 1; launcher.hidden = [ "blueman-adapters" "org.kde.khelpcenter" "org.kde.kinfocenter" "org.kde.kmenuedit" "gvim" "systemsettings" "org.kde.plasma.emojier" ]; };/' \
  ~/alkshell-pruebas/l0-a/nixos-prueba/laptop/home.nix

REV=$(git -C ~/Documents/GitRepos/Alkshell rev-parse l0-launcher)
sudo nixos-rebuild test --flake ~/alkshell-pruebas/l0-a/nixos-prueba#nixos-alons \
  --override-input alkshell "git+file://$HOME/Documents/GitRepos/Alkshell?ref=l0-launcher&rev=$REV" \
  --no-write-lock-file

systemctl --user stop waybar.service
systemctl --user restart alkshell
systemctl --user status alkshell --no-pager
```

## Tecla temporal

`Super+M` sigue abriendo Rofi. `Super+F9` no tiene atajo hoy:

```bash
hyprctl eval 'hl.bind("SUPER + F9", hl.dsp.global("alkshell:launcher"))'
```

Se quita con `hyprctl reload`.

## Qué probar

| # | Requisito | Pasos | Esperado |
|---|-----------|-------|----------|
| 1 | FR-LAUN-01 | `Super+F9`, otra vez, y mantenida 2 s | abre, cierra y no se repite |
| 2 | FR-LAUN-02, 05 | escribir con y sin acentos, letras salteadas, palabras en otro orden | la búsqueda encuentra; sin coincidencias, «No results» |
| 3 | FR-LAUN-05 | flechas, `Ctrl+J/K`, `Tab`, `Shift+Tab`, `Enter`, `Esc`; seguir escribiendo tras moverse | la selección se mueve (no da la vuelta) y el texto sigue entrando |
| 4 | FR-LAUN-07 | abrir 5 aplicaciones de uso diario | arrancan y funcionan como con Rofi (teclado, tema, enlaces) |
| 5 | FR-LAUN-07 | con una abierta, `systemctl --user restart alkshell` | la aplicación sigue viva |
| 6 | FR-LAUN-07 | con una abierta, cerrar sesión y volver a entrar | la aplicación se cerró con la sesión; no queda ningún `app-alkshell-*`; sin volcados de la shell (ver abajo) |
| 7 | FR-SEC-06 | abrir `btop++` | se abre en kitty |
| 8 | FR-LAUN-09 | comparar con `1-grid.png` | 5×3, mismo estilo y colores que los otros popouts; ningún nombre partido a media palabra |
| 9 | FR-BAR-04 | clic en el botón de menú; `alkshell ipc call menu activate` | bajo el botón; centrado |
| 10 | FR-BAR-06 | `alkshell ipc call bar close ""` y `Super+F9`; cerrar | la barra aparece sin mover ventanas y se oculta al cerrar. Después, `alkshell ipc call bar open ""` |
| 11 | FR-BAR-06 | con un vídeo o juego a pantalla completa, `Super+F9` | launcher visible encima y con teclado; al cerrar, la barra vuelve debajo. Cerrar con `Esc` (también mantenida) y lanzar con `Enter`: el vídeo o juego no recibe la tecla. Igual con `Esc` en los popouts de energía y calendario |
| 12 | FR-BAR-06 | con una ventana maximizada, `Super+F9` | se abre; anotar si la ventana parpadea o se mueve |
| 13 | FR-MENU-08 | con dos monitores, si los hay: abrir en cada uno | centrado en el monitor activo |
| 14 | FR-LAUN-02 | con la lista de ocultas activada, buscar `gvim` y `ayuda` | no aparecen; sin ella, sí |
| 15 | NFR-UX-01 | recorrer `launcher toggle/open/close` y `menu activate` solo con teclado | todo responde |

Después de la prueba 6 (cerrar sesión), antes de seguir: la sesión nueva arranca Waybar y no tiene la tecla
temporal.

```bash
systemctl --user stop waybar.service
hyprctl eval 'hl.bind("SUPER + F9", hl.dsp.global("alkshell:launcher"))'
journalctl --user -u alkshell -b | grep -E 'Main process|exec-condition|FATAL|wl_display'
```

En la última orden: como mucho un `Main process exited … 255` por cierre de sesión, seguido de
`Skipped due to 'exec-condition'`; ningún `ABRT`, `FATAL` ni `wl_display`.

Después de la prueba 10, la barra queda cerrada hasta `alkshell ipc call bar open ""`.

En 11 y 12 hay un límite conocido: si una ventana pasa a pantalla completa con el launcher ya abierto, la barra
no sube.

Avisos: `journalctl --user -u alkshell -b | grep -E 'WARN|ERROR'`.

## Cierre de L0, no de la etapa A

La pasada de 20000 ciclos en la sesión real (FR-LAUN-11) es `tests/l0/local/memory.sh`; las instrucciones
están en su cabecera. Los avisos de iconos del tema se cuentan aparte; cualquier otro aviso nuevo hace fallar
la prueba.

Primera apertura (tope 750 ms; `measure.py latency`, 5 veces, 2027-01-01): con cargador, máximo 70 ms; con
batería al 100 % y perfil `performance`, máximo 76 ms. Con la batería baja no se ha vuelto a medir.

En el desktop, antes de probar el botón hay que quitar `modules.menu.action` (Rofi) de `desktop/home.nix` en la
copia: tiene prioridad sobre el launcher.

## Volver

```bash
systemctl --user stop alkshell
sudo nixos-rebuild test --flake ~/nixos#nixos-alons
systemctl --user start waybar.service
hyprctl reload
rm -rf ~/alkshell-pruebas/l0-a/nixos-prueba
```

Un reinicio del equipo también vuelve a la configuración anterior: `test` no la deja como predeterminada.
