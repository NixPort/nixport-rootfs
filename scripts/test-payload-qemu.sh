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
echo ">> 诊断: STAGE/arm64 顶层"
ls "$STAGE/arm64" 2>&1 | head -8 || true
echo ">> 诊断: bin/sh"
ls -la "$STAGE/arm64/bin/sh" "$STAGE/arm64/bin" 2>&1 | head -4 || true
echo ">> 诊断: loader"
ls -la "$STAGE/arm64/usr/lib/aarch64-linux-gnu/ld-linux-aarch64.so.1" 2>&1 || true
echo ">> 诊断: 设备路径挂载"
docker run --rm --platform linux/arm64 --user "$(id -u):$(id -g)" \
  -v "$STAGE/arm64:$FILES/rootfs" -v "$STAGE/x86_64:$FILES/x86_64:ro" \
  -e PATH="$FXD_ROOT/usr/bin:$FXD_ROOT/bin" -e HOME="$FXD_ROOT/home" -e LANG=C.UTF-8 \
  -e TMPDIR="$FXD_ROOT/tmp" -e FXD_ROOT="$FXD_ROOT" -e FEX_ROOTFS="$FILES/x86_64" \
  -e FEX_APP_CONFIG_LOCATION="$FXD_ROOT/home/.fex-emu/" -e FEX_APP_DATA_LOCATION="$FXD_ROOT/home/.fex-emu/" \
  --entrypoint "$FXD_ROOT/bin/sh" fexdroid-empty:arm64 -c "$CMD" \
  || echo ">> 设备路径挂载失败(rc=$?),继续对照实验"

echo ">> 诊断 v2: 变体1——深挂载,entrypoint=挂载点内的 bin 目录(判挂载点存在性)"
docker run --rm --platform linux/arm64 \
  -v "$STAGE/arm64:$FILES/rootfs" \
  --entrypoint "$FXD_ROOT/bin" fexdroid-empty:arm64 2>&1 | head -3
echo ">> 变体1结束"

echo ">> 诊断 v2: 变体2——深浅双挂载,从浅 shell 查深挂载内容"
docker run --rm --platform linux/arm64 \
  -v "$STAGE/arm64:$FILES/rootfs" -v "$STAGE/arm64:/stage:ro" \
  --entrypoint /stage/usr/bin/dash fexdroid-empty:arm64 -c '
    echo "[dash 跑起来了]"; echo "[深挂载点顶层]"; ls "$0/rootfs" 2>&1 | head -6
    echo "[深挂载点 bin]"; ls -la "$0/rootfs/bin" 2>&1 | head -3
  ' "/data/data/com.gameagent/files/environments/debian" 2>&1 | head -12
echo ">> 变体2结束"
echo ">> 诊断: 浅路径对照(同一棵树挂 /stage)"
docker run --rm --platform linux/arm64 --user "$(id -u):$(id -g)" \
  -v "$STAGE/arm64:/stage" \
  -e PATH="/stage/usr/bin:/stage/bin" -e HOME="/stage/home" -e LANG=C.UTF-8 \
  -e FXD_ROOT="$FXD_ROOT" \
  --entrypoint /stage/bin/sh fexdroid-empty:arm64 -c "echo ok && ls /stage/bin/sh"
