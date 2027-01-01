#!/usr/bin/env bash
# BlueBuild script: compila ryzen_smu para el kernel de la imagen (CachyOS o stock Fedora)
# Se ejecuta dentro del build del container, no en el host.
# Resultado: /usr/lib/modules/<kver>/extra/ryzen_smu.ko + fuentes en /usr/local/src/ryzen_smu para hotfix recompila
set -Eeuo pipefail

KVER=$(ls -1 /usr/lib/modules | head -n1)
echo "==> build-ryzen-smu.sh: ryzen_smu para ${KVER}"
if [ ! -d "/usr/src/kernels/${KVER}" ] && [ ! -d "/usr/lib/modules/${KVER}/build" ]; then
  echo "WARN: sin kernel headers para ${KVER}, intenta instalar kernel-cachyos-devel-matched o kernel-devel"
fi
BUILD_DIR=$(realpath /usr/lib/modules/${KVER}/build 2>/dev/null || echo "/usr/src/kernels/${KVER}")

dnf_opt=""
if rpm -q dnf5 >/dev/null 2>&1; then dnf_opt="dnf5"; else dnf_opt="dnf"; fi
# En build ya viene git/make/gcc, si no los pone system
if ! command -v git >/dev/null 2>&1; then ${dnf_opt} -y install git 2>&1 | tail -n 5; fi
if ! command -v make >/dev/null 2>&1; then ${dnf_opt} -y install make 2>&1 | tail -n 5; fi
if ! command -v gcc >/dev/null 2>&1; then ${dnf_opt} -y install gcc 2>&1 | tail -n 5; fi
# pahole (dwarves) evita el warning "pahole version differs... You are using: 0"
if ! command -v pahole >/dev/null 2>&1; then
  ${dnf_opt} -y install dwarves 2>&1 | tail -n 5 || echo "WARN: no se pudo instalar dwarves (pahole); se ignora el warning de BTF"
fi

# Clone fijado a un commit concreto (main puede romper el build en cualquier momento).
# d298366 = "Fix cpuid include on 7.2+ kernels (#53)" — v0.1.7.
RYZEN_SMU_REV="d2983668300dd2a598e5a7dc40e71ce0678cc270"
TMP=/tmp/ryzen_smu_build
rm -rf "${TMP}"
git init -q "${TMP}"
git -C "${TMP}" remote add origin https://github.com/amkillam/ryzen_smu
git -C "${TMP}" fetch -q --depth 1 origin "${RYZEN_SMU_REV}"
git -C "${TMP}" checkout -q FETCH_HEAD
test "$(git -C "${TMP}" rev-parse HEAD)" = "${RYZEN_SMU_REV}"
SMU_VER=$(awk -F':=' '/^VERSION/{gsub(/[[:space:]]/,"",$2); print $2}' "${TMP}/Makefile")
echo "Clonado ryzen_smu v${SMU_VER} (commit ${RYZEN_SMU_REV:0:12}) en ${TMP}"

# Enlazador compatible: binutils 2.47 (Fedora 45) ya no acepta
# --no-warn-rwx-segments, pero el Makefile del kernel 7.4 lo añade al enlazar
# módulos externos. Si el ld del sistema no lo soporta, usamos un wrapper que
# quita esa opción y pasa el resto tal cual. Lo mismo para --force-group-allocation,
# que el kernel 7.4 inyecta via CONFIG_LD_OPT_FORCE_GROUP_ALLOCATION: si el ld
# del container no lo soporta (binutils antiguo), el enlace final del .ko falla.
LD_BIN=$(command -v ld || true)
MAKE_EXTRA=()
need_wrapper=0
if [ -n "${LD_BIN}" ]; then
  "${LD_BIN}" --no-warn-rwx-segments -v >/dev/null 2>&1 || need_wrapper=1
  "${LD_BIN}" --force-group-allocation -v >/dev/null 2>&1 || need_wrapper=1
fi
if [ "${need_wrapper}" = "1" ] && [ -n "${LD_BIN}" ]; then
  LD_WRAP_DIR=$(mktemp -d)
  cat > "${LD_WRAP_DIR}/ld" <<EOF
#!/usr/bin/env bash
args=()
for a in "\$@"; do
  [ "\$a" = "--no-warn-rwx-segments" ] && continue
  [ "\$a" = "--force-group-allocation" ] && continue
  args+=("\$a")
done
exec "${LD_BIN}" "\${args[@]}"
EOF
  chmod +x "${LD_WRAP_DIR}/ld"
  MAKE_EXTRA=(LD="${LD_WRAP_DIR}/ld")
  echo "ld ${LD_BIN} no soporta alguna opción del kernel 7.4; usando wrapper ${LD_WRAP_DIR}/ld"
fi

make -C "${BUILD_DIR}" M="${TMP}" "${MAKE_EXTRA[@]}" modules -j"$(nproc)" 2>&1 | tail -n 20
echo "Compilado OK"

# Instala ko en extra para que no pise kernel stock
mkdir -p /usr/lib/modules/${KVER}/extra
cp -v "${TMP}/ryzen_smu.ko" /usr/lib/modules/${KVER}/extra/
# Fuentes para loader hotfix si el OSTree hace unlock y cambia kver
mkdir -p /usr/local/src/ryzen_smu
cp -v "${TMP}/Makefile" "${TMP}/dkms.conf" "${TMP}"/*.c "${TMP}"/*.h /usr/local/src/ryzen_smu/ 2>&1 | head -n 20
cp -rv "${TMP}/lib" /usr/local/src/ryzen_smu/ 2>&1 | head -20 || true

depmod -a "${KVER}" 2>&1 | head -20
echo "depmod OK"
modinfo /usr/lib/modules/${KVER}/extra/ryzen_smu.ko 2>&1 | head -n 10

# udev extra para ryzen_smu permisos (PPD corre como root, pero just lo usa user)
cat > /usr/lib/udev/rules.d/90-ryzen-smu.rules << 'RULE'
KERNEL=="ryzen_smu*", MODE="0660", GROUP="wheel"
SUBSYSTEM=="power_supply", KERNEL=="ADP1", TAG+="systemd"
RULE
echo "udev 90-ryzen-smu.rules creada"

echo "==> ryzen_smu listo: /usr/lib/modules/${KVER}/extra/ryzen_smu.ko"
ls -lh /usr/lib/modules/${KVER}/extra/ryzen_smu.ko
