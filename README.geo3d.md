# geo3d in openMSX (V9968 fork)

This branch (`geo3d`) is a fork of [buppu3/openMSX](https://github.com/buppu3/openMSX),
branch `v9968`, the openMSX fork that emulates HRA!'s V9968 VDP. It adds a
device for **geo3d**, a 3D coprocessor designed to run in the FPGA of the V9968
cartridge (a personal project, not part of the official V9968), so that its demo
ROM runs in an emulator.

geo3d itself, its RTL, its reference model and the demo ROM live in
[alexmoncks/V9968_Cartridge](https://github.com/alexmoncks/V9968_Cartridge/tree/geo3d-phase2/geo3d),
with a page of the demos in English, Portuguese and Spanish:
[geo3d/demos](https://github.com/alexmoncks/V9968_Cartridge/tree/geo3d-phase2/geo3d/demos).

## This branch: geo3d v2.0

`geo3d-v2.0` is the `geo3d` branch with the device brought to **geo3d v2.0**,
the development version described in
[geo3d/docs/geo3d_v2.md](https://github.com/alexmoncks/V9968_Cartridge/blob/geo3d-v2.0/geo3d/docs/geo3d_v2.md)
(branch `geo3d-v2.0` of V9968_Cartridge). v2.0 is not the version in HRA!'s
official V9968 distribution, which is v1.0.0, and has not run on hardware.

- 1023 vertices, edges and faces (v1.0.0: 255): 10-bit counts and write
  pointers, their high bits at 68h-6Eh.
- XCTRL (6Fh) bit 0, the extended mode: the write pointers count on their 10
  bits, an edge takes 3 bytes and a face 12, with 10-bit indices. Read, bits
  7-4: 10 (1024 entries in each RAM).
- VFIRST (54h), FFIRST (56h), EFIRST (66h): where the transform, face and
  edge phases of a RUN start.
- Index 49h reads 20h (v1.0.0: FFh).

A v1.0.0 program sees no difference: every new register resets to 0, and
`tools/geo3d_replay` gives the v1.0.0 logs for the v1.0.0 test sets as
before. It also gives the logs of the reference model for the v2.0 scenes
(`sim/gen_v2_scenes.py`: 77,390 lines, with the registers read back) and for
the benchmark's frames. A savestate made before v2.0 still loads.

What v2.0 does for speed in the FPGA (the order of the faces from a heap, a
faster divider) changes nothing here: in this device the geometry takes no
emulated time.

openMSX built from this branch (Linux) answers as v2.0 in a running
`C-BIOS_V9968_JP` machine (ID 20h, XCTRL A0h, a 10-bit NVERT and VFIRST
read back) and `tools/geo3d_smoke.tcl` gives its expected values. The
Windows build (`make staticbindist OPENMSX_TARGET_OS=mingw-w64
OPENMSX_TARGET_CPU=x86_64`) answers the same way, and GEO FIGHTER, a
geo3d v1.0.0 program with a resident scene, passes its own test scenarios
on it. No v2.0 program has run in it yet (none exists).

## What is here

| Files | What |
|---|---|
| `src/video/Geo3DCore.hh/.cc` | geo3d itself: register window, vertex/edge/face/texture RAMs, transform, clipping, back-face culling, lighting, painter's sort, LINE and LRMM command lists. A 1:1 port of the Python reference model the RTL matches bit for bit, with no openMSX dependency. |
| `src/video/Geo3D.hh/.cc` | the openMSX device (`Geo3D`): two I/O ports, feeds the commands to the VDP |
| `share/extensions/geo3d.xml`, `geo3d88.xml` | the extensions: `-ext geo3d` (98h profile), `-ext geo3d88` (88h cartridge profile) |
| `src/video/VDP.hh/.cc` | a fix for the V9968 (see below) |
| `tools/geo3d_replay.cc` | runs a geo3d stimulus file through `Geo3DCore` and writes the command log, to diff against the reference model |
| `tools/geo3d_smoke.tcl` | a quick check of the device in a running machine |

## Using it

1. Build openMSX as usual (`./configure && make`).
2. Get the `C-BIOS_V9968_JP` machine from renatus-xxxx's
   [openmsx-v9968-windows-setup](https://github.com/renatus-xxxx/openmsx-v9968-windows-setup)
   (`config/machines/C-BIOS_V9968_JP.xml`) into `share/machines`.
3. Build `GEO3D_98.ROM` in V9968_Cartridge (`geo3d/rom/build_rom.py --base 0x98`)
   and run:

```
openmsx -machine C-BIOS_V9968_JP -ext geo3d -cart GEO3D_98.ROM -romtype ASCII16
```

For the ROM's music add `-ext scc`, or a MoonSound (`-ext moonsound`, which needs
its wave ROM) or `-ext OPL3Cartridge_Moonsound_compatible`.

## The device

- Ports: **9Dh** index write / status read, **9Fh** data, next to a V9968 on
  98h-9Ch (`-ext geo3d`). The register map is the one in the header of
  `geo3d/rtl/geo3d_engine.v`.
- Cartridge profile: `-ext HRA_V9968 -ext geo3d88` puts geo3d at **8Dh/8Fh**,
  next to the fork's V9968 cartridge at 88h-8Ch, on any machine (the order
  matters: geo3d88 looks up the VDP named `V9968`). Checked on an MSX1 and an
  MSX2+: geo3d answers and the V9968 reports ID 3 once R#21 bit 0 = 0. The
  picture of that second VDP has not been checked yet.
- `<vdp>` names the VDP device the commands go to (default `VDP`).
- Writing RUN computes the whole command list of the frame at once. The device
  then writes each command into the VDP command registers through
  `VDP::changeRegister` (the same path as a Z80 write), whenever the command
  engine is idle (CE = 0): LINE as R#36..R#46, LRMM as R#32..R#45, R#47..R#50
  (VX, VY) and R#46 last. While RUN is busy the device checks CE every 16 VDP
  clocks and on every status read. RUN busy (status bit 0) clears once the last
  command has finished, like the RTL's drain state, so a program that waits for
  it can flip pages right away.
- Savestates keep the whole geo3d state (checked: saved during the crawl,
  loaded back, the crawl and its music go on).
- Filled-face spans in SCREEN 8: as in HRA!'s V9968 (v0.93 and later, with
  `cmd_fill_span` from `geo3d_engine.v`), every untextured filled-face span is
  tagged, and the command engine draws a tagged LINE + IMP in SCREEN 8 (not in
  the YJK modes) as a one-row HMMV of NX + 1 bytes, then leaves DY, NX, NY and
  ARG with their LINE values. The pixels are the same; only the time changes.
  Edges, textured faces (LRMM), other screen modes and logical operations stay
  LINE. Checked by replaying the random solid scenes of V9968_Cartridge (43
  frames, 52164 spans) in SCREEN 8 with the tag and without it: the VRAM is
  identical after every frame, with exact, high-speed and approximate command
  timing; the spans took 7 to 8% less time (the per-command overhead dominates
  short spans); SCREEN 5 is unchanged, times included; a savestate saved and
  loaded mid-frame gives the same pictures.

## The V9968 fix

In `v9968`, `version=V9968` means the new register layout (`V9968_NEW`). There,
`hasECOM()`, `hasEVR()` and `hasFID()` only held for `V9968_OLD`, so the S#1 ID
stayed 2, the command registers kept V9958 widths, R#47..R#58 did not reach the
command engine and VRAM stopped at 192 KB. This branch makes them hold for both
layouts (the `is*()` functions already switch on R#21 bit 0 for `V9968_NEW`) and
lets R#21 bit 0 = 0 also select the 256 KB VRAM mode, as `reg_vram256k_mode`
does in the FPGA (`vdp_cpu_interface.v`). The R#20 bits that switch these
features on `V9968_OLD` stay as they were. With it, renatus-xxxx's PROBE ROM
reports `VDP ID=3 / V9968 IDENTIFIED` on the `C-BIOS_V9968_JP` machine.

LRMM: outside the source window the command takes the colour from CLR. It is
now masked to the pixel width first (`COL & COLOR_MASK`), as LINE already did
and as HRA!'s `vdp_command.v` does; with CLR = 90h in SCREEN 5 a pixel at an odd
X wrote the whole byte and changed its neighbour.

LFMM: the state of the command (character, row and dot) is kept while it is
interrupted. It was recalculated from NX and DX, so with more than one
character the result depended on the timing and could be too wide. It follows
`vdp_command.v` at the screen edges too, and since the font address is one as
the CPU sees it, it is interleaved in SCREEN 7/8 (V9968 v0.99.7 and later).

## 4 MB of VRAM

The `V9968` (new register layout) has 4 MB of VRAM in 16 banks of 256 KB, as
HRA!'s V9968. `<vram>` in the machine description is ignored for it.

| Register | Bits 7-4 | Bits 3-0 |
|---|---|---|
| R#28 | - | CPU (ports 98h) |
| R#29 | sprites | background |
| R#30 | command destination | command source |

- The bank is added after the SCREEN 7/8 interleaving, and every address wraps
  inside its bank. A logical operation reads its destination from the
  destination bank; POINT, SRCH and the LFMM font read the source bank.
- With R#21 bit 0 = 1 (V9958 mode) the three registers are 0 and can't be
  written.
- geo3d does not write R#30: it draws in the destination bank, with textures
  from the source bank, that the program has selected.
- The debuggable `physical VRAM` shows the whole 4 MB; `VRAM` shows the first
  128 KB of the CPU's bank. The bitmap, tile and sprite viewers follow R#29.
- Savestates made with 256 KB still load.
- Not emulated: the FPGA ignores these registers (and R#20, R#21) until the
  extended registers are unlocked by writing bit 7 = 0 to the fifth port
  (9Ch). Here they always work, so test the unlocking on the real cartridge.

## Checks

- `tools/geo3d_replay` (build: `g++ -std=c++23 -O2 -Isrc/video
  tools/geo3d_replay.cc src/video/Geo3DCore.cc -o geo3d_replay`) reproduces,
  byte for byte, the command logs of the reference model for every test set of
  V9968_Cartridge: the random wireframe, solid and textured scenes, the three
  Z80 demo programs and the showcase scenes (hundreds of thousands of LINE and
  LRMM commands).
- `tools/geo3d_smoke.tcl`: loads the extension, checks the idle status and one
  RUN with a known LINE.
- `tools/lfmm_test.tcl` (no extension needed): 1000 pseudo-random LFMM commands
  in SCREEN 5-8 (screen edges, DIX/DIY, NX = 0, NY = 0, strings) give the same
  VRAM as HRA!'s `vdp_command.v`; a savestate in the middle of a command.
- `tools/vram4m_test.tcl` (no extension needed): the VRAM banks for the CPU, the
  commands, the sprites, the V9958 mode and savestates.
- The demo ROM runs through all its demos; its music chip detection finds the
  PSG, an SCC, an OPL3 and a MoonSound (OPL4) as expected.

## Limits

- geo3d here is not cycle exact: the geometry takes no emulated time, and each
  command is issued as soon as the VDP is idle. The fork's VDP timing is itself
  approximate (see `src/video/ToDo.txt`).
- The demo ROM for real hardware (88h) has not been run on the cartridge profile yet.

## Building for Windows

A static Windows build cross-compiles from Linux or WSL with MinGW-w64 (posix
threads):

```
make staticbindist OPENMSX_TARGET_OS=mingw-w64 OPENMSX_TARGET_CPU=x86_64
```

With GCC 15 as the host compiler, the `pkg-config` that the 3rd-party build
compiles needs `-std=gnu17` added to its `CFLAGS` in `build/3rdparty.mk` (its
bundled glib does not build as C23).

## License

openMSX is GPL-2.0. The new geo3d files carry `SPDX-License-Identifier: MIT`
(compatible with the GPL), copyright Alex Moncks.
