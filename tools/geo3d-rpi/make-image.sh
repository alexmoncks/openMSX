#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Alex Moncks
#
# make-image.sh <bundle dir> <out.img> [rom ...]
#
# A Raspberry Pi SD card image that needs nothing typed: the official Raspberry Pi
# OS Lite (64 bit), with the bundle (see make-bundle.sh, OFFLINE=1) on its boot
# partition. On the first start cloud-init makes the user and geo3d-first-start.service
# (put in the root partition here) runs install.sh, with no network, before there is a
# login prompt; then the console logs in by itself and the menu opens. An interrupted
# first start is done again. Needs no root: curl, xz, python3, mtools and debugfs
# (e2fsprogs). ROMs given here go to the menu's folder (bootfs/roms).
#
#   BASE       the official .img.xz, if it is already here (else it is downloaded)
#   CACHE      where the download is kept (default: next to <out.img>)
#   PI_USER    the user (default msx), PI_PASS its password on the console (default msx)
#   KEYBOARD   layout of the console (default br)
#   OPL4       names of ROMs (as in bootfs/roms) that get an OPL4 with a blank tone ROM:
#              enough for programs that only play samples from its RAM
set -e
HERE=$(dirname "$(readlink -f "$0")")
[ $# -ge 2 ] || { sed -n '5,25p' "$0"; exit 1; }
BUNDLE=$1; OUT=$2; shift 2
RELEASE=2026-12-24
NAME=$RELEASE-raspios-trixie-arm64-lite.img.xz
SHA=32c714792587ada27dc9fb56fce9fe6f5232705d2321635ee6866078427e8e34
PI_USER=${PI_USER:-msx}; PI_PASS=${PI_PASS:-msx}; KEYBOARD=${KEYBOARD:-br}
PATH=$PATH:/usr/sbin:/sbin
for t in curl xz python3 mcopy mmd debugfs; do command -v $t > /dev/null || { echo "missing: $t (mcopy and mmd: package mtools; debugfs: e2fsprogs)"; exit 1; }; done
ls "$BUNDLE"/debs/*.deb > /dev/null && [ -f "$BUNDLE/openmsx-geo3d-rpi.tar.gz" ] || { echo "$BUNDLE is not an offline bundle"; exit 1; }

CACHE=${CACHE:-$(dirname "$OUT")}; BASE=${BASE:-$CACHE/$NAME}
[ -f "$BASE" ] || { curl -fL -o "$BASE.part" "https://downloads.raspberrypi.com/raspios_lite_arm64/images/raspios_lite_arm64-$RELEASE/$NAME"; mv "$BASE.part" "$BASE"; }
echo "$SHA  $BASE" | sha256sum -c -
xz -dcT0 "$BASE" > "$OUT.tmp"

# the first partition, FAT
OFF=$(python3 -c 'import struct,sys; e=open(sys.argv[1],"rb").read(512)[446:462]; assert e[4] in (11,12); print(struct.unpack("<I",e[8:12])[0]*512)' "$OUT.tmp")
P="$OUT.tmp@@$OFF"
W=$(mktemp -d); trap 'rm -rf "$W"' EXIT
hash=$(openssl passwd -6 "$PI_PASS" 2> /dev/null) || { echo "missing: openssl"; exit 1; }
cat > "$W/user-data" <<EOF
#cloud-config
# geo3d: everything the first start does. SSH stays off (as in Raspberry Pi OS).
hostname: msx
keyboard:
  model: pc105
  layout: $KEYBOARD
users:
- name: $PI_USER
  gecos: MSX
  groups: users,adm,dialout,audio,video,render,input,plugdev,netdev,sudo
  shell: /bin/bash
  lock_passwd: false
  passwd: $hash
  sudo: ALL=(ALL) NOPASSWD:ALL
EOF
mcopy -o -i "$P" "$W/user-data" ::user-data
mcopy -s -o -i "$P" "$BUNDLE" ::geo3d-rpi
mcopy -o -i "$P" "$HERE/install.sh" "$HERE/first-start.sh" ::geo3d-rpi/

# the service, in the second partition (ext4)
OFF2=$(python3 -c 'import struct,sys; e=open(sys.argv[1],"rb").read(512)[462:478]; assert e[4]==0x83; print(struct.unpack("<I",e[8:12])[0]*512)' "$OUT.tmp")
S=geo3d-first-start.service; E=/etc/systemd/system
printf '%s\n' "cd $E" "write $HERE/$S $S" "sif $S mode 0100644" "sif $S uid 0" "sif $S gid 0" \
	"cd $E/multi-user.target.wants" "symlink $S $E/$S" | debugfs -w -f - "$OUT.tmp?offset=$OFF2" > "$W/debugfs.log" 2>&1
debugfs -R "cat $E/$S" "$OUT.tmp?offset=$OFF2" 2> /dev/null | cmp - "$HERE/$S" &&
	debugfs -R "stat $E/multi-user.target.wants/$S" "$OUT.tmp?offset=$OFF2" 2> /dev/null | grep -q "link dest: \"$E/$S\"" ||
	{ cat "$W/debugfs.log"; exit 1; }
if [ $# -gt 0 ] || [ -n "$OPL4" ]; then mmd -i "$P" ::roms; fi
if [ $# -gt 0 ]; then mcopy -o -i "$P" "$@" ::roms/; fi
if [ -n "$OPL4" ]; then
	mkdir "$W/opl4"; cp "$HERE/opl4vazio.xml" "$W/opl4/"; head -c 2097152 /dev/zero > "$W/opl4/vazia.bin"
	mcopy -s -o -i "$P" "$W/opl4" ::roms/
	for rom in $OPL4; do		# (extensions are looked up from /opt/openmsx-geo3d/share/extensions)
		type=ASCII16			# or ASCII16-X (up to 64 MB), by the ROM's own signature
		[ "$(mcopy -i "$P" "::roms/$rom" - | dd bs=1 skip=16 count=8 2> /dev/null)" = ASCII16X ] && type=ASCII16-X
		printf '%s\r\n' "-romtype $type -ext ../../../../boot/firmware/roms/opl4/opl4vazio" > "$W/$rom.args"
		mcopy -o -i "$P" "$W/$rom.args" ::roms/
	done
fi
echo "== on the boot partition:"; mdir -i "$P" ::geo3d-rpi ::roms 2> /dev/null | grep -v "^ *$" | grep -v -i "volume" | head -30
mv "$OUT.tmp" "$OUT"; ls -l "$OUT"
