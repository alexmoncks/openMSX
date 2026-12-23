# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Alex Moncks
# LFMM against HRA!'s RTL: openmsx -machine C-BIOS_V9968_JP -script tools/lfmm_test.tcl
# Replays pseudo-random LFMM commands in SCREEN 5-8 and compares the CRC of the
# VRAM with the one that vdp_command.v (V9968 v0.99.16) gives for the same list.
# Writes lfmm_test.txt; the last line is "ALL PASS" or the number of failures.
# With LFMM_DUMP=<dir> it also writes the command lists (the format of
# geo3d/sim/hra/tb_hra_cmd.v in V9968_Cartridge), the initial and the final VRAM.
set crc {5 bcf4735d 6 87af5bb0 7 dbd0acc9 8 2589139b}
set dump [expr {[info exists env(LFMM_DUMP)] ? $env(LFMM_DUMP) : ""}]
set renderer none
set throttle off
set too_fast_vram_access ignore
set P "physical VRAM"
set fails 0
set log [open lfmm_test.txt w]
set seed 1
proc rnd {n} {
	set ::seed [expr {($::seed * 1103515245 + 12345) & 0x7FFFFFFF}]
	return [expr {($::seed >> 12) % $n}]
}
proc wait {t} { after time $t [info coroutine]; yield }
proc wreg {r v} {
	debug write ioports 0x99 $v; debug write ioports 0x99 [expr {0x80 | $r}]
	if {$r >= 32 || $r == 12} { append ::list "W $r [format %02x $v]\n" }
}
proc wword {r v} { wreg $r [expr {$v & 255}]; wreg [expr {$r + 1}] [expr {$v >> 8}] }
proc save {name data} {
	if {$::dump eq ""} return
	set f [open $::dump/$name w]; fconfigure $f -translation binary; puts -nonewline $f $data; close $f
}
proc main {} {
	set a 0xC000; foreach v {0xF3 0x18 0xFE} { debug write memory $a $v; incr a }; reg pc 0xC000
	wait 0.01; wreg 20 0; wreg 21 0; wreg 25 0
	set init ""
	for {set i 0} {$i < 131072} {incr i} { lappend init [rnd 256] }
	set init [binary format c* $init][string repeat "\0" 131072]
	save init.bin $init
	foreach {scr want} $::crc {
		wreg 0 [dict get {5 0x06 6 0x08 7 0x0A 8 0x0E} $scr]
		wreg 1 0; wreg 8 0x0A; wait 0.04
		set w [expr {$scr in {6 7} ? 512 : 256}]
		set ::list ""; set ::seed [expr {1000 + $scr}]
		debug write_block $::P 0 $init
		for {set n 0} {$n < 250} {incr n} {
			set arg [expr {[rnd 4] ? 0 : [rnd 4] << 2}]
			# one in four goes on where the previous command stopped
			if {$n == 0 || [rnd 4]} {
				set f [rnd 262144]
				wreg 32 [expr {$f & 255}]; wreg 33 [expr {($f >> 8) & 255}]; wreg 34 [expr {$f >> 16}]; wreg 35 0
				wword 36 [expr {[rnd 3] ? [rnd $w] : [rnd 2] ? [rnd 24] : [rnd 6] ? $w - 1 - [rnd 40] : [rnd 512]}]
				wword 38 [expr {[rnd 4] ? [rnd 2048] : [rnd 16]}]
			}
			wword 40 [expr {[rnd 40] ? [rnd 7] + 1 : 0}]
			wword 42 [expr {$n % 60 == 59 ? 0 : [rnd 20] + 1}]
			wreg 12 [rnd 256]; wreg 44 [rnd 256]; wreg 45 $arg
			wreg 46 [expr {0x10 | [lindex {0 0 0 1 2 3 4 8 8 9 10 11 12} [rnd 13]]}]
			for {set i 0} {[debug read "VDP status regs" 2] & 1} {incr i} {
				if {$i > 20000} { error "LFMM does not end" }
				wait 0.0001
			}
			append ::list "E\n"
		}
		set got [debug read_block $::P 0 262144]
		save list$scr.txt $::list; save vram$scr.bin $got
		set c [format %08x [zlib crc32 $got]]
		if {$c eq $want} { puts $::log "PASS SCREEN $scr" } else { incr ::fails; puts $::log "FAIL SCREEN $scr: CRC $c, want $want" }
	}
	# a savestate in the middle of a command, SCREEN 8
	debug write_block $::P 0 $init
	foreach {r v} {32 1 33 2 34 0 35 0 36 3 37 0 38 0 39 2 40 25 41 0 42 200 43 0 12 5 44 250 45 0 46 16} { wreg $r $v }
	wait 0.001
	set ::busy [expr {[debug read "VDP status regs" 2] & 1}]
	savestate lfmm_test_state
	wait 1
	set ::ref [debug read_block $::P 0 262144]
	after realtime 0.01 {
		loadstate lfmm_test_state
		after time 1 {
			if {$busy && [debug read_block $P 0 262144] eq $ref} { puts $log "PASS savestate" } else { incr fails; puts $log "FAIL savestate, busy=$busy" }
			puts $log [expr {$fails ? "$fails FAILED" : "ALL PASS"}]; close $log; exit
		}
	}
}
after time 3 { if {[catch {coroutine co main} e]} { puts $log "ERROR $errorInfo"; close $log; exit } }
proc bgerror {m} { puts $::log "ERROR $m $::errorInfo"; close $::log; exit }
