# Análisis del último build exitoso de `recipe.niri-cachyos.yml`

- Run: [51064781118](https://github.com/Bogdandabeast/customfedora/actions/runs/51064781118)
- Fecha: 2026-12-22 (schedule, rama `main`, commit `0d73b93`)
- Resultado: success
- Jobs: `Validate recipes` (22 s), `Build Custom Image (recipe.niri.yml)`, `Build Custom Image (recipe.niri-cachyos.yml)` (~1 min 50 s), `Build Custom Image (recipe.nvidia.yml)`
- Imagen publicada: `ghcr.io/bogdandabeast/niri-cachyos:latest` → `sha256:ee62f6498ac1161d22d77f2713282303041618e8149fb890410cae33cb309a5f`
- Tags empujados: `latest`, `45`, `20261222`, `20261222-45`, `0d73b93-45`
- Firma: cosign (3 "Pushing signature") firmada con `SIGNING_SECRET` porque el run no es de fork

## 1. Qué hace el workflow (`build.yml`)

1. `validate`: instala BlueBuild CLI desde `raw.githubusercontent.com/blue-build/cli/main/install.sh` y corre `bluebuild validate` sobre `recipe.niri-cachyos.yml` (en este run validó también `recipe.niri.yml` y `recipe.nvidia.yml`, que aún estaban en la matrix).
2. `bluebuild` (necesita `validate`): usa `blue-build/github-action@v1.12.0` con la recipe, `SIGNING_SECRET`, token de GHCR, `maximize_build_space: true`, `use_cache: true`, `verify_install: false`. Los PRs de fork sin secreto usan `--no-sign`.
3. El CLI de BlueBuild:
   - Valida la recipe contra los schemas (`schema.blue-build.org`).
   - Resuelve el manifiesto de `ghcr.io/ublue-os/base-main:45` (en este run: `sha256:e7b80277…`).
   - Usa `ghcr.io/bogdandabeast/niri-cachyos:latest-cache` como caché de capas.
   - Genera un Containerfile con 19 pasos `stage-5` y lo construye con BuildKit.
   - Empuja los tags y firma con cosign.

## 2. Qué ejecuta la recipe (19 pasos que se generan)

| Paso | Tipo | Qué hace |
|------|------|----------|
| 1 | keys | Instala las llaves GPG/CA del base en `/etc/pki/containers` |
| 2 | bins | Copia binarios de `stage-bins` a `/usr/bin` |
| 3 | nushell | Copia el runtime nushell de BlueBuild |
| 4 | pre_build | Script previo del módulo de build |
| 5 | files | Copia `files/system` a `/` (config de niri, SDDM, portal, scx, udev, scripts, servicios systemd, fondos, mimeapps, sudoers) |
| 6 | kargs | Añade `ec_sys.write_support=Y` |
| 7 | dnf (COPR kernel-cachyos) | Instala `sbsigntools`, `mokutil` |
| 8 | containerfile (snippet) | Quita los kernels de Fedora, borra `/usr/lib/modules/*`, instala `kernel-cachyos`, `-core`, `-modules`, `-devel-matched` con `tsflags=noscripts`, limpia dnf, valida que quede exactamente 1 kernel con `vmlinuz` y `modules.dep`, y corre `depmod` |
| 9 | dnf (COPR kernel-cachyos-addons) | Instala `scx-scheds` |
| 10 | dnf (repos locales zed, vstudio, docker-ce, cloudflare-warp) | Instala el stack completo: niri, noctalia, alacritty, kanshi, xwayland-satellite, portales, sddm, nautilus, gvfs, keyring, power-profiles-daemon, xdg-user-dirs, Qt Wayland, pavucontrol, CLI (gh, neovim, tmux, fzf, bat, btop, fastfetch, zoxide, yt-dlp, fd-find, ripgrep, distrobox), zed, code, curl, jq, cloudflare-warp, docker-ce, podman-compose, stack libvirt/QEMU. Con `skip-broken: true` y `remove: firefox` |
| 11 | script | `downloadlatestwinboatrpm.sh`: consulta la última release de WinBoat en la API de GitHub, baja el .rpm y lo instala con dnf |
| 12 | script | `install-tailscale.sh`: `curl https://tailscale.com/install.sh \| sh` |
| 13 | script | `build-ryzen-smu.sh`: clona `ryzen_smu` y lo compila contra los headers de `kernel-cachyos`, instala `ryzen_smu.ko` en `/usr/lib/modules/<kver>/extra/`, deja fuentes en `/usr/local/src/ryzen_smu`, corre depmod y crea la regla udev `90-ryzen-smu.rules` |
| 14 | brew | Añade Linuxbrew (instalación en primer arranque por servicios) |
| 15 | justfiles | Copia los justfiles a `/usr/share/ublue-os/just` |
| 16 | systemd | Habilita `warp-svc`, `brew-install-fish`, `brew-install-cli`, `docker.socket`, `podman.socket`, `libvirtd`, `power-profiles-daemon`, `scx`, `ryzen_smu_loader`, `ryzen-profiles-boot`, `ryzen-resume`, `msi-battery-80`, `tailscaled` |
| 17 | default-flatpaks | Configura flatpaks de sistema (Brave, LibreWolf, Steam, VLC, gpu_screen_recorder, KeePassXC, Flatseal, Warehouse, Heroic, PortProton) y scope usuario |
| 18 | initramfs | Regenera el initramfs para el kernel CachyOS |
| 19 | post_build | Script final del módulo de build |

## 3. Hallazgo principal: el build "exitoso" fue 100 % caché

En el log del run 51064781118 (y también en 50813729366, 50618228133, 50480117505, 50288057378, 50047672278 y 49845743568), los 19 pasos `stage-5` aparecen como `CACHED`. No se ejecutó ningún módulo: ni dnf, ni los scripts, ni el swap de kernel, ni el initramfs.

- El job tardó ~1 min 50 s: validar (~10 s), resolver base/caché, reconocer 19 capas en caché y empujar tags + firmar.
- Consecuencia: el schedule diario (06:00 UTC) dice "success" pero no actualiza paquetes de Fedora/CachyOS ni ejecuta los scripts; solo re-publica el mismo digest (o uno recalculado por la caché).
- Por eso el digest cambia ligeramente entre días aunque nada se reconstruya.
- Para ver lo que realmente hace la recipe hay que mirar un run con capas no cacheadas; el más reciente es el run fallido 52267764447 (28-12), con estos tiempos reales de ejecución:
  - keys 107,5 s · bins 9,2 s · nushell 1,1 s · pre_build 2,4 s · files 0,1 s · kargs 0,1 s
  - dnf COPR kernel 12,4 s · swap de kernel 43,4 s · dnf scx 7,3 s · dnf principal 80,8 s
  - winboat 12,6 s · tailscale 7,4 s · build-ryzen-smu falla a los 1,2 s

## 4. Estado de los runs recientes (contexto)

- 23–27 dic (schedule): fallan en ~24 s en `Validate recipes`. Error del schema: `default-flatpaks` v2 rechaza `boot-install: true` ("Additional properties are not allowed"). El job de validación instala la CLI desde `main` (sin pin), por lo que el schema cambió bajo los pies del repo. El build no llegó a correr. Corregido en el commit `2850278` (28 dic), que quita `boot-install`.
- 28 dic, run `52267764447` (commit `9ef5670`, solo `recipe.niri-cachyos.yml` en la matrix): falla en el paso 13/19, `build-ryzen-smu.sh`. El kernel instalado ahora es `7.4.0-5.cachyos1.fc45.x86_64` (antes el log muestra headers de esa versión). Error real:
  - `ld: --no-warn-rwx-segments: unknown option` al enlazar `ryzen_smu.o`
  - warning previo: `pahole version differs from the one used to build the kernel` / `You are using: 0`
  - Por `set -o pipefail` el script sale con error 1 y aborta toda la imagen.

## 5. Qué se puede mejorar

### Alta prioridad

1. **El schedule no reconstruye nada.** Con `use_cache: true` y la imagen `latest-cache`, los builds diarios son 100 % caché. Fix: no usar caché en `schedule` (p. ej. `use_cache: ${{ github.event_name != 'schedule' }}`), o forzar reconstrucción diaria. Si no, el badge verde no significa imagen actualizada.
2. **`build-ryzen-smu.sh` rompe el build ante cualquier subida de kernel.**
   - `ld: --no-warn-rwx-segments: unknown option`: el enlace falla con el `ld` del contenedor; hay que usar el mismo toolchain que el kernel (o asegurar binutils/ld con soporte del flag, o quitar el flag en el build del módulo). Instalar `dwarves` (pahole) también elimina el warning/versión 0.
   - El script clona `master` sin pin (`git clone --depth 1`): cualquier cambio upstream puede romper el build. Fijar commit o versión.
   - El módulo solo se necesita en tiempo de ejecución y ya existe `ryzen_smu_loader.service` que recompila al arranque si cambia el KVER. Evaluar que un fallo aquí no aborte la imagen (warning + dejar fuentes), o al menos aislarlo para que no bloquee toda la publicación.
   - Cosmético: `echo "ryzen_smu para $(uname -r)"` muestra el kernel del runner (`7.0.0-1024-azure`), no el de la imagen; y "Clonado ryzen_smu 0.1.7" está hardcodeado.
   - Si faltan headers, el script solo avisa (WARN) y sigue; debería fallar con mensaje claro o instalarlos.
3. **Validación con CLI sin pin.** `validate` instala BlueBuild CLI desde `main`. Eso causó los fallos del 23–27 dic. Fijar versión o reutilizar la misma versión que la action (v1.12.0). Además `validate` duplica lo que ya hace la action al validar; se puede dejar, pero con versión fija.

### Media prioridad

4. **`skip-broken: true` en el dnf principal.** Si `niri`, `noctalia` o cualquier paquete falta o se rompe, dnf sigue y la imagen se publica sin desktop. Añadir verificación explícita (`rpm -q niri noctalia sddm scx…`) en el snippet de containerfile o quitar `skip-broken`.
5. **Instaladores no reproducibles en build.** `install-tailscale.sh` hace `curl … | sh` y `downloadlatestwinboatrpm.sh` baja la última release de GitHub. Un cambio upstream puede romper o cambiar la imagen en cualquier momento. Fijar versión/URL o usar repos RPM firmados.
6. **`verify_install: false`.** La action tiene verificación SLSA de la CLI de BlueBuild; activarla es barato y da integridad del builder.
7. **Recipes huérfanas y docs desfasadas.** La matrix solo construye `recipe.niri-cachyos.yml`, pero `recipes/recipe.niri.yml` y `recipes/recipe.nvidia.yml` siguen en el repo. El `README.md` aún indica `rpm-ostree rebase … ghcr.io/bogdandabeast/niri:latest`, imagen que ya no se construye, y conserva la sección de ISO aunque el workflow de ISO se eliminó el 28 dic. Hay que borrar o actualizar esas referencias.
8. **Sin aviso de fallo.** Cinco días de builds fallidos (23–27 dic) pasaron sin notificación. Un paso de notificación/issue en fallo del schedule ayudaría a detectarlo antes.

### Baja prioridad / limpieza

9. `dnf install -y /tmp/winboat.rpm` usa `dnf` en vez de `dnf5` (el resto del build es dnf5); unificar.
10. El snippet de kernel usa `rm -rf /usr/lib/modules/*`; funciona y está validado, pero conviene documentar que es intencional (ya hay comentario) y mantener las aserciones actuales.
11. `strategy.matrix` con un solo elemento y `fail-fast: false` ya no aportan nada; se puede simplificar. También falta `timeout-minutes` en los jobs.
12. Los comentarios de la recipe mezclan español e inglés.
