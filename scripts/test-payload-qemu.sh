#!/usr/bin/env bash
# Runs the staged payload on the PC under qemu-aarch64 (binfmt), mounted at the exact
# on-device paths. Catches build mistakes (paths, interpreters, missing libs, FEX
# startup) before touching the phone. The container image is empty (no /lib, /bin,
# /etc), like Android, so nothing can silently resolve outside the rootfs. It does NOT emulate Android's seccomp/SELinux.
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/config.sh
scripts/ensure-binfmt.sh >/dev/null
FILES="/data/data/$FXD_PACKAGE/files"
STAGE="$PWD/build/payload-stage"
CMD="${1:-uname -a; ls /; echo; ls \$FXD_ROOT}"
# GameAgent 渠道诊断:深层 FXD_ROOT 首次接管——设备路径 vs 浅路径对照
# GameAgent 渠道:非默认布局(FXD_ROOT != files/rootfs)时,在 runner 上准备
# 真实设备路径(sudo 可用),容器与真机同语义 1:1 挂载——绕开 docker 对深层
# 容器内挂载点的行为差异(2026-12-10 诊断:浅路径挂载正常、深挂载点 ENOENT)。
FILES="/data/data/$FXD_PACKAGE/files"
STAGE="$PWD/build/payload-stage"
CMD="${1:-uname -a; ls /; echo; ls \$FXD_ROOT}"
DEFAULT_ROOT="/data/data/$FXD_PACKAGE/files/rootfs"
CLEAN_DEVICE_PATH=0
if [ "$FXD_ROOT" != "$DEFAULT_ROOT" ]; then
  sudo mkdir -p "$FXD_ROOT"
  sudo cp -a "$STAGE/arm64/." "$FXD_ROOT/"
  sudo mkdir -p "$FILES/x86_64"
  sudo cp -a "$STAGE/x86_64/." "$FILES/x86_64/" 2>/dev/null || true
  MOUNT_SRC="$FXD_ROOT"
  CLEAN_DEVICE_PATH=1
  echo ">> runner 设备路径已就绪: $FXD_ROOT ($(du -sh "$FXD_ROOT" | cut -f1))"
else
  MOUNT_SRC="$STAGE/arm64"
fi

echo ">> payload qemu 自测(1:1 设备路径挂载)"
docker run --rm --platform linux/arm64 --user "$(id -u):$(id -g)" \
  -v "$MOUNT_SRC:$FXD_ROOT" -v "$FILES/x86_64:$FILES/x86_64:ro" \
  -e PATH="$FXD_ROOT/usr/bin:$FXD_ROOT/bin" -e HOME="$FXD_ROOT/home" -e LANG=C.UTF-8 \
  -e TMPDIR="$FXD_ROOT/tmp" -e FXD_ROOT="$FXD_ROOT" -e FEX_ROOTFS="$FILES/x86_64" \
  -e FEX_APP_CONFIG_LOCATION="$FXD_ROOT/home/.fex-emu/" -e FEX_APP_DATA_LOCATION="$FXD_ROOT/home/.fex-emu/" \
  --entrypoint "$FXD_ROOT/bin/sh" fexdroid-empty:arm64 -c "$CMD"

if [ "$CLEAN_DEVICE_PATH" = 1 ]; then
  sudo rm -rf "$FXD_ROOT" "$FILES/x86_64"
fi

echo ">> 诊断: 浅路径对照(同一棵树挂 /stage)"
docker run --rm --platform linux/arm64 --user "$(id -u):$(id -g)" \
  -v "$STAGE/arm64:/stage" \
  -e PATH="/stage/usr/bin:/stage/bin" -e HOME="/stage/home" -e LANG=C.UTF-8 \
  -e FXD_ROOT="$FXD_ROOT" \
  --entrypoint /stage/bin/sh fexdroid-empty:arm64 -c "echo ok && ls /stage/bin/sh"
