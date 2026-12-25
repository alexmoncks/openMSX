# openMSX (V9968 + geo3d) on a Raspberry Pi

A bundle for a Raspberry Pi 3B+ (or newer) running the stock Raspberry Pi OS
Lite, 64 bit (Debian 13 "trixie"): the fork built for aarch64, the C-BIOS
V9968 machine, the geo3d demo ROMs, an installer and a `geo3d` command that
starts openMSX on the text console, without X (SDL2 on KMS/DRM).

| File | Purpose |
|---|---|
| `cross-build.sh` | Build the tree for aarch64 in a Debian trixie chroot (run as root). |
| `make-bundle.sh <outdir>` | Pack `<outdir>/geo3d-rpi/`: the folder for the SD card. |
| `install.sh` | Runs on the Pi: apt packages, `/opt/openmsx-geo3d`, the `geo3d` command. |
| `geo3d` | Runs on the Pi: demos, any ROM, the speed measurement. |
| `make-image.sh <bundle> <out.img> [rom ...]` | A whole SD card image: Raspberry Pi OS Lite plus the bundle, installed by itself on the first start. |

## Build

```sh
sudo tools/geo3d-rpi/cross-build.sh
sudo HOME=/root tools/geo3d-rpi/make-bundle.sh /mnt/c/somewhere
```

`make-bundle.sh` takes the ROMs from `GEO3D_ROMS` and the C-BIOS V9968
machine from `~/.openMSX/share/machines`; `packages.txt` lists the Debian
packages that own the libraries the binary needs, plus Mesa and GBM/EGL.
No system ROMs are bundled, only C-BIOS.

## A card that needs nothing typed

```sh
tools/geo3d-rpi/make-image.sh /somewhere/geo3d-rpi geo3d-sd.img my.rom
```

Needs no root. Write the image with any tool (Raspberry Pi Imager: "Use custom", and
"No" to its settings). The first start takes some minutes and says so on the screen:
cloud-init makes the user `msx` (password `msx`, console only, SSH is off) and
`geo3d-first-start.service` runs `first-start.sh`, that is `install.sh` without a network,
before there is a login prompt. Then the console logs in by itself and the menu opens.
Switched off half way, it starts over at the next start. See the top of `make-image.sh`
for the options.

`OPL4="my.rom"` gives that ROM an OPL4 with a blank tone ROM (`opl4vazio.xml`): programs that
only play samples from the chip's RAM need no `yrw801.rom`.

## On the Pi

1. Write Raspberry Pi OS Lite (64 bit) to the card with Raspberry Pi Imager
   (set the user, and the Wi-Fi if there is no cable, in its settings).
2. Copy the `geo3d-rpi` folder to the card's boot partition (`bootfs`).
3. Boot, log in and run `sudo bash /boot/firmware/geo3d-rpi/install.sh`.
   It uses apt when the Pi has a network connection; without one it installs
   from `geo3d-rpi/debs` (bundle made with `OFFLINE=1`), only the packages
   the system does not have yet. Log out and in again.
4. `geo3d menu` shows the bundled ROMs and every `*.rom` found in the
   `roms` folder of the boot partition (`bootfs/roms` on a PC,
   `/boot/firmware/roms` on the Pi); Alt+F4 in openMSX comes back to the
   menu. `geo3d autostart on` opens it when the Pi is switched on (console
   autologin plus a hook in `~/.profile`).
5. `geo3d bench` measures the speed; `geo3d demo`, `geo3d sphere`,
   `geo3d shooter`, `geo3d orbita` and `geo3d esfera` start one ROM directly.

The mapper type of a ROM in `roms` comes from a `NAME.rom.args` file with
openMSX arguments, else the `ROM_AS16` or `ASCII16X` signature at offset 16, else the name
of its sub-folder (`roms/ASCII8/GAME.rom`), else openMSX guesses. The menu
also picks the machine and the command timing; system ROMs for other
machines go in `bootfs/systemroms`. `roms/geo3d.conf` holds `MENU_LANG`.

`geo3d bench` writes `geo3d-bench.txt`, and every run writes
`geo3d-last.log`; both are copied to `bootfs/geo3d-rpi`, where a PC can read
them. The `geo3d` command turns `approx_cmd_timing` on (`geo3d exact ...`
turns it off) and does not save settings.

## State on 2026-10-10

The aarch64 binary was run under qemu-user only: it boots the C-BIOS V9968
machine and runs SPHERE7 headless with both command timings. Nothing was
run on a real Pi yet, so the video path (SDL2 KMS/DRM, OpenGL 2.1 on the
VC4 Mesa driver, GLEW without GLX), the sound device and the speed are
untested.

## The card image, 2026-12-24

Both starts were run on QEMU's Raspberry Pi 3 (with the watchdog and power
drivers off, which QEMU takes for a reset): the root partition grows, cloud-init
makes the user, `install.sh` installs 108 packages without a network and openMSX
answers `-v`; the second start goes by itself to the menu. QEMU has no VideoCore, so the picture, the sound and the speed are
still to be seen on a real Pi.
