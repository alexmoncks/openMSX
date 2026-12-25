#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Alex Moncks
#
# The first start of the card made by make-image.sh, run by geo3d-first-start.service
# before the login prompt: installs from the boot partition, without a network, and
# lets the console log in by itself. It is marked as done only at its end, in the root
# partition: if the Pi is switched off half way, the next start does it all again. A power
# cut can leave dpkg's own files damaged, so each try begins with them as they were.
DIR=/boot/firmware/geo3d-rpi; DONE=/var/lib/geo3d-first-start; BEFORE=/var/lib/geo3d-dpkg-before
U=$(getent passwd 1000 | cut -d: -f1)

say() { printf '\n*** geo3d: %s\n' "$@"; }
autologin() {	# what "raspi-config nonint do_boot_behaviour B2" does, but surely
	mkdir -p /etc/systemd/system/getty@tty1.service.d
	printf '[Service]\nExecStart=\nExecStart=-/sbin/agetty --autologin %s --noclear %%I $TERM\n' "$U" \
		> /etc/systemd/system/getty@tty1.service.d/autologin.conf
	systemctl daemon-reload
}

clear
say "primeira partida: instalando. Leva alguns minutos; NAO DESLIGUE." \
    "first start: installing. It takes some minutes; DO NOT SWITCH OFF."
echo
if [ -z "$U" ]; then
	say "sem usuario ainda; tenta de novo na proxima partida / no user yet; next start tries again"
	exit 1
fi
autologin
if [ -d $BEFORE ]; then
	say "a instalacao anterior foi interrompida: recomeca / the last try was cut short: starting over"
	rm -rf /var/lib/dpkg; cp -a $BEFORE /var/lib/dpkg
else
	rm -rf $BEFORE.tmp; cp -a /var/lib/dpkg $BEFORE.tmp; sync; mv $BEFORE.tmp $BEFORE
fi
sync
export DPKG_FORCE=confnew,overwrite	# files of the last try may be there already
if SUDO_USER=$U GEO3D_OFFLINE=1 bash $DIR/install.sh && su - "$U" -c "geo3d autostart on"; then
	autologin
	sync; touch $DONE; date > $DIR/first-start-done.txt; sync
	rm -rf $BEFORE
	say "pronto / done"
	exit 0
fi
sync
say "FALHOU; veja geo3d-rpi/install.log no cartao. A proxima partida tenta de novo." \
    "FAILED; see geo3d-rpi/install.log on the card. The next start tries again."
sleep 20
exit 1
