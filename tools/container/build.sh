#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Alex Moncks
#
# build.sh <outdir> : compiles this tree inside a throw-away Debian 13 container (or
# chroot) and leaves <outdir>/openmsx-linux, which runs without installing anything.
# It deletes nothing: <outdir>/openmsx-linux must not exist yet.
#
#   docker run --rm -v "$PWD:/src" -v "$OUT:/out" -w /src debian:13 bash tools/container/build.sh /out
#
#   JOBS   parallel compilations (default: half the processors)
#   OWNER  uid:gid that gets the files (default: the owner of this tree)
set -e
OUT=${1:?usage: build.sh <outdir>}; OUT=$(readlink -f "$OUT")
cd "$(dirname "$(readlink -f "$0")")/../.."
JOBS=${JOBS:-$(( ($(nproc) + 1) / 2 ))}; OWNER=${OWNER:-$(stat -c %u:%g .)}
D=$OUT/openmsx-linux
[ ! -e "$D" ] || { echo "$D exists already: move it away first"; exit 1; }
export DEBIAN_FRONTEND=noninteractive
apt-get update -q > /dev/null
apt-get install -y -q --no-install-recommends g++ make python3 git ca-certificates curl xz-utils mtools openssl \
	libasound2-dev libfreetype-dev libglew-dev libogg-dev libpng-dev libtheora-dev libvorbis-dev libsdl2-dev libsdl2-ttf-dev tcl-dev zlib1g-dev > /dev/null
git config --global --add safe.directory "$PWD"
# a probe left by another system (no -dev packages) fails once and is set aside by make
make -j"$JOBS" OPENMSX_FLAVOUR=opt || make -j"$JOBS" OPENMSX_FLAVOUR=opt
BIN=$(ls derived/*-linux-opt/bin/openmsx | grep "$(uname -m)" | head -1)
mkdir -p "$D/bin" "$D/lib"
cp "$BIN" "$D/bin/openmsx"; strip "$D/bin/openmsx"
cp -r share "$D/share"; cp Contrib/cbios/*.xml Contrib/cbios/*.rom "$D/share/machines/"
# the libraries, but not the C library nor the ones that belong to the video driver
ldd "$D/bin/openmsx" | awk '$3 ~ /^\// {print $3}' | grep -v -E '/(libc|libm|libdl|libpthread|librt|libresolv|libgcc_s|libstdc\+\+|libGL|libGLX|libGLdispatch|libOpenGL|libEGL|libdrm|libgbm|libX[a-z0-9]*|libxcb[a-z0-9-]*|libwayland-[a-z]*)\.so' | xargs -I{} cp -L {} "$D/lib/"
cp -rL /usr/share/tcltk/tcl8.6 "$D/lib/tcl8.6"
cat > "$D/openmsx" <<'EOF'
#!/bin/sh
D=$(dirname "$(readlink -f "$0")")
export OPENMSX_SYSTEM_DATA="$D/share" TCL_LIBRARY="$D/lib/tcl8.6" LD_LIBRARY_PATH="$D/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
exec "$D/bin/openmsx" "$@"
EOF
chmod +x "$D/openmsx"
git log -1 --format='openMSX fork %h (%s)' > "$D/VERSION"
chown -R "$OWNER" "$D" derived
"$D/openmsx" -v; cat "$D/VERSION"; du -sh "$D"
