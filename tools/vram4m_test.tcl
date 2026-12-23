# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Alex Moncks
# V9968 4MB VRAM banks (R#28-R#30): openmsx -machine C-BIOS_V9968_JP -script tools/vram4m_test.tcl
# Writes vram4m_test.txt; the last line is "ALL PASS" or the number of failures.
set renderer none
set throttle off
set too_fast_vram_access ignore
set P "physical VRAM"
set BANK 262144
set fails 0
set log [open vram4m_test.txt w]

proc out {port val} { debug write ioports $port $val }
# the VDP ports can't be read with 'debug read ioports': let the Z80 do it
# IN A,(port) ; LD (C100h),A ; JR $
proc in {port} {
	set a 0xC010
	foreach v [list 0xDB $port 0x32 0x00 0xC1 0x18 0xFE] { debug write memory $a $v; incr a }
	debug write memory 0xC100 0; reg pc 0xC010
	wait 0.00003
	return [debug read memory 0xC100]
}
proc vreg {r v} { out 0x99 $v; out 0x99 [expr {0x80 | $r}] }
proc stat {n} { debug read "VDP status regs" $n } ;# no side effects
proc setaddr {addr write} {
	vreg 14 [expr {$addr >> 14}]
	out 0x99 [expr {$addr & 255}]
	out 0x99 [expr {(($addr >> 8) & 63) | ($write ? 64 : 0)}]
}
proc phys {bank addr} { debug read $::P [expr {$bank * $::BANK + $addr}] }
proc bank {b} { debug read_block $::P [expr {$b * $::BANK}] $::BANK }
proc setbank {b data} { debug write_block $::P [expr {$b * $::BANK}] $data }
proc check {name got want} {
	if {$got eq $want} { puts $::log "PASS $name" } else {
		incr ::fails
		puts $::log "FAIL $name: got [string range $got 0 200], want [string range $want 0 200]"
	}
	flush $::log
}
proc wait {t} { after time $t [info coroutine]; yield }
# sx sy dx dy nx ny col arg cmd
proc cmd {sx sy dx dy nx ny col arg c} {
	set r 32
	foreach w [list $sx $sy $dx $dy $nx $ny] {
		vreg $r [expr {$w & 255}]; vreg [expr {$r + 1}] [expr {$w >> 8}]; incr r 2
	}
	vreg 44 $col; vreg 45 $arg; vreg 46 $c
	for {set i 0} {[stat 2] & 1} {incr i} {
		if {$i > 5000} { error "command $c does not end" }
		wait 0.0002
	}
}
proc noise {seed} {
	expr {srand($seed)}
	set s ""
	for {set i 0} {$i < 1024} {incr i} { append s [binary format c [expr {int(rand() * 256)}]] }
	# no two rows alike: rotate the block by a different amount each time
	set o ""
	for {set i 0} {$i < 256} {incr i} {
		set k [expr {($i * 37) % 1024}]
		append o [string range $s $k end] [string range $s 0 [expr {$k - 1}]]
	}
	return $o
}
proc rnd {n} { expr {int(rand() * $n)} }
proc screen {n} {
	vreg 0 [expr {$n == 8 ? 0x0E : $n == 7 ? 0x0A : 0x06}]
	vreg 1 0x40; vreg 2 0x1F; vreg 8 0x0A; vreg 9 0x80; vreg 25 0
	wait 0.04
}

proc main {} {
	# keep the BIOS away from the VDP: DI ; JR $
	set a 0xC000
	foreach v {0xF3 0x18 0xFE} { debug write memory $a $v; incr a }
	reg pc 0xC000
	wait 0.01
	vreg 20 0; vreg 21 0

	check "size" [debug size $::P] 4194304

	# --- CPU ------------------------------------------------------------
	foreach scr {5 8} {
		screen $scr
		debug write_block $::P 0 [string repeat "\0" 4194304]
		for {set b 0} {$b < 16} {incr b} {
			vreg 28 $b
			setaddr 0x21234 1; out 0x98 [expr {0xA0 + $b}]
			setaddr 0x3FFFF 1; out 0x98 [expr {0x50 + $b}]; out 0x98 [expr {0x10 + $b}]
		}
		set got {}; set want {}; set back {}; set bwant {}
		for {set b 0} {$b < 16} {incr b} {
			# SCREEN 7/8 interleave inside the bank
			set a [expr {$scr == 8 ? 0x20000 | (0x1234 >> 1) : 0x21234}]
			lappend got [phys $b $a] [phys $b 0x3FFFF] [phys $b 0]
			lappend want [expr {0xA0 + $b}] [expr {0x50 + $b}] [expr {0x10 + $b}]
			vreg 28 $b
			setaddr 0x21234 0; lappend back [in 0x98]
			setaddr 0x3FFFF 0; lappend back [in 0x98] [in 0x98]
			lappend bwant [expr {0xA0 + $b}] [expr {0x50 + $b}] [expr {0x10 + $b}]
		}
		check "cpu write, 16 banks, SCREEN $scr (the pointer wraps inside the bank)" $got $want
		check "cpu read, 16 banks, SCREEN $scr" $back $bwant
		set n [string length [string map [list "\0" ""] [debug read_block $::P 0 4194304]]]
		check "cpu: nothing else written, SCREEN $scr" $n 48
	}
	vreg 28 6
	debug write VRAM 2 0x77
	check "VRAM debuggable follows R#28" [list [phys 6 1] [debug read VRAM 2]] {119 119}
	vreg 28 0

	# --- commands: a random list in banks s,d gives what it gives in bank 0 ----
	# LRMM: step 1.0 in X, 0.25 in Y, source window = everything
	foreach {r v} {47 0 48 1 49 64 50 0 51 0 52 0 53 0 54 0 55 255 56 1 57 255 58 7} { vreg $r $v }
	set n0 [noise 1]; set n1 [noise 2]
	foreach scr {5 7 8} {
		screen $scr
		set w [expr {$scr == 7 ? 512 : 256}]; set h [expr {$scr == 5 ? 2048 : 1024}]
		expr {srand(100 + $scr)}
		set list {}
		foreach c {0x80 0x83 0x90 0x93 0x98 0xC0 0xD0 0xE0 0x70 0x73 0x50 0x10 0x18 0x30 0x33 0x80 0xD0 0x90} {
			# LFMM: one character wide, wider ones depend on the timing (an
			# interrupted command starts again with the full width)
			lappend list [list [rnd $w] [rnd $h] [rnd $w] [rnd $h] \
				[expr {($c & 0xF0) == 0x10 ? 1 : [rnd 60] + 1}] [expr {[rnd 40] + 1}] [rnd 256] 0 $c]
		}
		foreach b {0 11 15} {
			setbank $b $n0
			vreg 30 [expr {$b * 17}]
			foreach c $list { cmd {*}$c }
			set res($b) [bank $b]
		}
		check "commands changed bank 0, SCREEN $scr" [expr {$res(0) ne $n0}] 1
		check "commands in bank 11 == bank 0, SCREEN $scr" [expr {$res(11) eq $res(0)}] 1
		check "commands in bank 15 == bank 0, SCREEN $scr" [expr {$res(15) eq $res(0)}] 1

		# source and destination in different banks
		setbank 3 $n0; setbank 12 $n1; setbank 0 $n1
		vreg 30 0xC3
		foreach c {0x10 0x30} name {LFMM LRMM} nx {1 40} {
			# reference: source and destination in bank 1, which holds the
			# source data in its first half and the destination in the other
			vreg 30 0x11
			setbank 1 [string repeat "\0" $::BANK]
			setbank 2 [string repeat "\0" $::BANK]; setbank 4 [string repeat "\0" $::BANK]
			debug write_block $::P $::BANK [string range $n0 0 32767]
			debug write_block $::P [expr {2 * $::BANK}] [string range $n0 0 32767]
			set y [expr {$h / 2 + 20}]
			cmd 8 4 16 $y $nx 24 0xFF 0 $c
			set r1 [bank 1]
			vreg 30 0x42
			cmd 8 4 16 $y $nx 24 0xFF 0 $c
			set r4 [bank 4]
			set r1 [string replace $r1 0 32767 [string repeat "\0" 32768]]
			check "$name bank 2 -> 4 == inside bank 1, SCREEN $scr" \
				[list [expr {$r4 eq $r1}] [expr {$r4 ne [string repeat "\0" $::BANK]}]] {1 1}
		}
		vreg 30 0xC3
		# whole lines, high-speed copy
		cmd 0 10 0 20 $w 30 0 0 0xD0
		set bpl [expr {$scr == 5 ? 128 : 256}]
		set wantD $n1
		if {$scr == 5} {
			set wantD [string replace $n1 [expr {20*128}] [expr {50*128-1}] [string range $n0 [expr {10*128}] [expr {40*128-1}]]]
		} else {
			foreach half {0 65536} {
				set wantD [string replace $wantD [expr {$half+20*128}] [expr {$half+50*128-1}] \
					[string range $n0 [expr {$half+10*128}] [expr {$half+40*128-1}]]]
			}
		}
		check "HMMM bank 3 -> 12, SCREEN $scr" [expr {[bank 12] eq $wantD}] 1
		check "HMMM leaves the source and bank 0 alone, SCREEN $scr" \
			[list [expr {[bank 3] eq $n0}] [expr {[bank 0] eq $n1}]] {1 1}
		# XOR twice gives the destination back: it reads the destination bank
		cmd 0 100 0 100 $w 20 0 0 0x93
		check "LMMM XOR changed bank 12, SCREEN $scr" [expr {[bank 12] ne $wantD}] 1
		cmd 0 100 0 100 $w 20 0 0 0x93
		check "LMMM XOR twice, SCREEN $scr" [expr {[bank 12] eq $wantD}] 1
		# POINT reads the source bank
		setbank 3 [string repeat "\x99" $::BANK]
		cmd 4 5 0 0 1 1 0 0 0x40
		check "POINT reads bank 3, SCREEN $scr" [stat 7] [expr {$scr == 8 ? 0x99 : 9}]
		vreg 30 0x3C; setbank 12 [string repeat "\x44" $::BANK]
		cmd 4 5 0 0 1 1 0 0 0x40
		check "POINT reads bank 12, SCREEN $scr" [stat 7] [expr {$scr == 8 ? 0x44 : 4}]
	}
	vreg 30 0

	# --- V9958 mode ---------------------------------------------------------
	screen 5
	vreg 28 5; vreg 29 0x67; vreg 30 0x89
	check "registers" [list [vdpreg 28] [vdpreg 29] [vdpreg 30]] {5 103 137}
	vreg 21 1
	check "V58 = 1 clears the banks" [list [vdpreg 28] [vdpreg 29] [vdpreg 30]] {0 0 0}
	vreg 28 5; vreg 29 0x67; vreg 30 0x89
	check "V58 = 1 ignores writes" [list [vdpreg 28] [vdpreg 29] [vdpreg 30]] {0 0 0}
	debug write $::P 0x100 0; debug write $::P [expr {5 * $::BANK + 0x100}] 0
	setaddr 0x100 1; out 0x98 0x5A
	check "V58 = 1 writes in bank 0" [list [phys 0 0x100] [phys 5 0x100]] {90 0}
	vreg 21 0
	check "back to V58 = 0: still bank 0" [list [vdpreg 28] [vdpreg 29] [vdpreg 30]] {0 0 0}

	# --- sprites: they collide only in the bank that has them ----------------
	debug write_block $::P 0 [string repeat "\0" 4194304]
	foreach b {0 9} { ;# attributes at 0x7600, colours 0x7400, patterns 0x7800
		set base [expr {$b * $::BANK}]
		debug write $::P [expr {$base + 0x7600}] 216
	}
	set base [expr {9 * $::BANK}]
	debug write_block $::P [expr {$base + 0x7600}] [binary format c12 {50 100 0 0  50 102 0 0  216 0 0 0}]
	debug write_block $::P [expr {$base + 0x7400}] [string repeat "\x0F" 32]
	debug write_block $::P [expr {$base + 0x7800}] [string repeat "\xFF" 8]
	vreg 5 0xEF; vreg 11 0; vreg 6 0x0F; vreg 8 0x08
	foreach {r29 want} {0x00 0 0x90 1 0x09 0 0x00 0} {
		vreg 29 $r29; wait 0.04; in 0x99; wait 0.04
		check "sprite collision, R#29 = $r29" [expr {([stat 0] >> 5) & 1}] $want
	}

	# --- savestate ----------------------------------------------------------
	setbank 13 $n0; vreg 28 13; vreg 29 0x95; vreg 30 0xD0
	setaddr 0x20010 1; out 0x98 0xC3
	set ::before [debug read_block $::P 0 4194304]
	savestate vram4m_test_state
	debug write_block $::P 0 [string repeat "\x11" 4194304]
	vreg 28 0; vreg 29 0; vreg 30 0
	after realtime 0.01 afterload
}
proc afterload {} {
	loadstate vram4m_test_state
	check "savestate: 4MB back" [expr {[debug read_block $::P 0 4194304] eq $::before}] 1
	check "savestate: banks" [list [vdpreg 28] [vdpreg 29] [vdpreg 30]] {13 149 208}
	coroutine co2 finish
}
proc finish {} {
	setaddr 0x20010 0
	check "savestate: cpu bank and 256kB addresses" [in 0x98] 195
	set d [bank 13]
	cmd 0 0 0 200 256 1 0x77 0 0xC0
	check "savestate: command bank" [phys 13 [expr {200 * 128}]] 119
	vreg 8 0x08; wait 0.04; in 0x99; wait 0.04
	check "savestate: sprite bank" [expr {([stat 0] >> 5) & 1}] 1
	puts $::log [expr {$::fails ? "$::fails FAILED" : "ALL PASS"}]
	close $::log
	exit
}
proc bgerror {m} { puts $::log "ERROR $m $::errorInfo"; flush $::log; exit }
after time 3 { if {[catch {coroutine co main} e]} { puts $log "ERROR $errorInfo"; flush $log; exit } }
