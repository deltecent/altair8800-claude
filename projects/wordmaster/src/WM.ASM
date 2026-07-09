; WordMaster 5.55A  (MicroPro, 1978)  -- disassembly of WM.COM
; Reassembles byte-exact under CP/M ASM + LOAD.

	ORG	0100H

BEL	EQU	7H
BS	EQU	8H
TAB	EQU	9H
LF	EQU	0AH
CR	EQU	0DH
EOF	EQU	1AH
ESC	EQU	1BH
DEL	EQU	7FH
BDOS	EQU	5H
CRLFB	EQU	143H
RELMSG	EQU	146H
PFNOLD	EQU	19FH
PADCLS	EQU	1C1H
PADROW	EQU	1C2H
PGINIT	EQU	200H
VEROLD	EQU	2B2H
SKIPB8	EQU	32BH
BAKTYP	EQU	443H
SETFWD	EQU	774H
RESVMEM	EQU	0D80H
RFDCX	EQU	0FD4H
KEYDISP	EQU	119FH


;START -- the CP/M entry point.  Two jumps select how WordMaster will
;exit when editing ends: the normal entry (0100 -> RUN) returns to
;CP/M via a warm boot, while the alternate entry (0103 -> RUNDBG, used
;by debug/monitor loaders) sets DBGFLG and returns via RST 7.  Both
;point the stack at L29B6 and fall into INIT to set up and run.
START:
	JMP	RUN
	JMP	RUNDBG
BANNER:
	DB	' COPYRIGHT (C) 1978  MICROPRO INTERNATIONAL CORPORATION      '
	DB	0DH,0AH,0H,0DH
	DB	'MicroPro WORDMASTER release 5.55A serial # KF2222KF   '
	DB	0DH,0AH,0H

;**************************************************
;*                                                *
;*   USER-MODIFYABLE ROUTINES AND CONSTANTS FOR   *
;*  HARDWARE-DEPENDENT TERMINAL CHARACTERISTICS   *
;*       AND FUNCTIONS USED BY WORD-MASTER.       *
;*                  RELEASE 1.07                  *
;**************************************************
;(Banner mirrored from overlays/*.ASM.  The 0180H block below is the
;per-terminal screen driver -- assembled separately and overlaid onto
;the editor.  This build is the ANSI/VT100 one, byte-identical to
;WM100.COM.  Generic overlay comments are mirrored here;
;terminal-specific ones are not.)
;*** SUBROUTINE TO CLEAR SCREEN AND HOME CURSOR ***
;CLRSCRN / TCURSOR / HOME -- the terminal output layer (ANSI/VT100
;here; patched for other terminals at install).  CLRSCRN clears the
;screen (ESC[2J) and homes; HOME sends ESC[1;1H; TCURSOR emits
;ESC[<L+1>;<H+1>H to address the cursor (HL packs H=column, L=row).
;CLS clears, resets CURROW and waits PADDLY; GOROW addresses a row
;only when it changed, then waits a per-move pad.  The pad counts come
;from L01C1 (=0EFH) and L01C2 (=01H) -- bytes of the 'CALL OUTCHR' at
;HOME, reused as constants.  HITE/WID/EREOL can also be auto-set from
;an IMSAI VIO video board (SCRINIT/SCRGEOM, F7FFH).
CLRSCRN:
	MVI	A,ESC
	CALL	OUTCHR
	MVI	A,'['
	CALL	OUTCHR
	MVI	A,'2'
	CALL	OUTCHR
	MVI	A,'J'
	JMP	HOME
	DB	0H,0H	;..

;*** SUBROUTINE TO POSITION CURSOR AT LINE L (0=TOP), COLUMN H
;(0=LEFT) ***
;overlay TCURSOR (mirrored from overlays/*.ASM).  This ANSI/VT100
;build emits ESC[<L+1>;<H+1>H; the ADM-3A/Soroc overlay instead
;sends ESC = <L+20H> <H+20H>.
TCURSOR:
	MVI	A,ESC
	CALL	OUTCHR
	MVI	A,'['
	CALL	OUTCHR
	MOV	A,L
	INR	A
	CALL	DECOUT
	MVI	A,';'
	CALL	OUTCHR
	MOV	A,H
	INR	A
	CALL	DECOUT
	MVI	A,'H'
	JMP	OUTCHR
	DB	0H,0H,1H	;...

;PBEGMEM POINTS TO BEGINNING OF MEMORY TO USE FOR EDIT BUFFER AND
;SCRATCHPAD.  IF SPACE IS NEEDED FOR PATCHES, PUT THEM WHERE THIS
;POINTS AND INCREASE THIS POINTER.  REMEMBER TO USE A LARGE ENOUGH
;'SAVE' COMMAND.  (overlay PBEGMEM; here it points to TXTBUF at 29D5.)
PBEGMEM:
	DB	0D5H	;.
L01B8:
	DB	29H	;)

;SCREEN SIZE: TAKEN FROM THE FOLLOWING, EXCEPT SET AUTOMATICALLY TO
;MATCH HARDWARE VALUES WHEN AN IMSAI VIO VIDEO DISPLAY IS IN USE
;(DETECTED BY THE VIO ROM AT F7FFH AND CON: IOBYTE FIELD = 2 OR 3).
;HITE -- MUST BE EXACT SCREEN HEIGHT IN LINES; TXTROWS is derived as
;HITE-2.  Followed by WID (width) and EREOL (the erase-to-EOL seq).
HITE:
	DB	18H	;.

;overlay WID: screen width in columns (50H=80); <= EXACT WIDTH
WID:
	DB	50H	;P

;EREOL CONTAINS THE CHARACTER(S) TO ERASE THE SCREEN TO END-OF-LINE
;WITHOUT MOVING THE CURSOR, IF THE TERMINAL HARDWARE HAS SUCH A
;CHARACTER; IF 0 IT IS SIMULATED IN SOFTWARE.  AUTOMATICALLY SET TO
;CTL-U WHEN THE VIO IS IN USE.  (Here: ESC[K, FFH-terminated.)
EREOL:
	DB	1BH,5BH	;.[
L01BD:
	DB	4BH,0FFH,0H	;K..

;cursor home (ESC[1;1H)
HOME:
	CALL	OUTCHR
	MVI	A,ESC
	CALL	OUTCHR
	MVI	A,'['
	CALL	OUTCHR
	MVI	A,'1'
	CALL	OUTCHR
	MVI	A,';'
	CALL	OUTCHR
	MVI	A,'1'
	CALL	OUTCHR
	MVI	A,'H'
	JMP	OUTCHR
	DB	0H,0H,0H,0H,0H,0H,0H,0H,0H,0H,0H,0C3H,4FH,2H	;............O.

;--- end of the 0180H terminal overlay (the user-modifiable region
;above) ---
;OUTCHR (the overlay's 'OUTCHR EQU 01EFH') is the console-output
;entry every overlay routine CALLs; it jumps to OUTCH0.  The
;release-1.07 overlay also defines, after EREOL, a NOVIO flag (non-0
;=> do not probe for the IMSAI VIO) and DELCLR/DELCUS/DELERE pad
;delays (after clear / cursor-address / erase, for terminals that
;drop characters at high baud).  In this VT100 build those bytes are
;taken by the HOME routine and the EREOL string.
OUTCHR:
	JMP	OUTCH0

;clear screen, reset CURROW, then pad-delay
CLS:
	LXI	H,0H
	SHLD	CURROW
	PUSH	B
	PUSH	D
	PUSH	H
	CALL	CLRSCRN
	LDA	PADCLS
	CALL	PADDLY
	POP	H
	POP	D
	POP	B
	RET

;position the cursor to row SAVROW
GOSAV:
	LHLD	SAVROW

;GOROW -- position the cursor to the screen row whose value is in HL.
;Returns immediately if it already equals CURROW; otherwise stores HL
;to CURROW, emits the TCURSOR escape, waits the per-move pad delay, and
;polls input (GETKEY) before returning.  GOSAV enters it with SAVROW.
GOROW:
	XRA	A
	STA	LASTCH
	PUSH	D
	XCHG
	LHLD	CURROW
	CALL	CMP16
	XCHG
	POP	D
	RZ
	SHLD	CURROW
	PUSH	B
	PUSH	D
	PUSH	H
	CALL	TCURSOR
	LDA	PADROW
	CALL	PADDLY
	POP	H
	POP	D
	POP	B
	JMP	GETKEY

;move the cursor left one column
CURLEFT:
	PUSH	H
	LHLD	CURROW
	DCR	H
	CALL	GOROW
	POP	H
	RET

;emit the erase-to-EOL escape (the EREOL data) to the console
PUTEOL:
	PUSH	PSW
	MVI	A,ESC
	CALL	OUTCHR
	MVI	A,'['
	CALL	OUTCHR
	MVI	A,'K'
	CALL	OUTCHR
	POP	PSW
	NOP
	NOP
	NOP
	NOP
	RET

;terminal pad / delay loop (A = count; polls input)
PADDLY:
	INR	A
;stop when the pad count reaches 0
L0250:
	DCR	A
	RZ
	PUSH	PSW
	CALL	GETKEY
	XRA	A
	NOP
;inner busy-wait delay loop
L0258:
	DCR	A
	JNZ	L0258
	POP	PSW
	JMP	L0250

;debug entry (from 0103): DBGFLG=FF, run, exit via RST 7
RUNDBG:
	LXI	SP,L29B6
	MVI	A,0FFH
	CALL	INIT
	RST	7

;normal entry (from 0100): DBGFLG=0, run, exit to CP/M
RUN:
	LXI	SP,L29B6
	XRA	A
	CALL	INIT
	CALL	BDOSC
	DB	0H	;.

;INIT -- program initialization, entered via RUN (normal) or RUNDBG
;(debug entry, which sets DBGFLG so the command-mode ^D traps to RST
;7).  Steps: save the stack (SAVSP) for
;ABORT; print the sign-on BANNER; sanity-check the CP/M version via the
;BIOS area; set the screen-config gate L2749 and run SCRINIT; point all
;the buffer pointers at PBEGMEM (BUFBEG, empty QBEG/QEND, TXTBAS and
;TXTBEG..TXTEND), with a 0 sentinel at PBEGMEM; zero the work-variable
;area (TXTROWS..2730); set BUFEND from the BDOS top-of-TPA at 0006H
;(FATAL 'NOT ENOUGH MEM' if the buffer would be too small).  It then
;derives the memory-scaled paging-tuning constants from the buffer
;size: BUFLO (1024 reserve), BUFHI (1024/2048 fill target), IOBATCH
;(8/16 records per batch), PGSCALE and PGSCAL2 (=2*PGSCALE) used by
;SPILL/SPILLB arithmetic, PGMARGN (=max(PGSCALE,8)) and the write-only
;L272C(=8).
;Finally it builds the FCBs (OUTFCB = copy of the source FCB at 005C,
;BAKFCB = WMBACKUP$$$, DSTDRV if the output drive differs), opens the
;source (NEWFIL + 'NEW FILE' if absent), FILLBUFs the start of the
;file, and drops into CMDLP.
INIT:
	STA	DBGFLG
	LXI	H,0H
	DAD	SP
	SHLD	SAVSP
	LXI	D,RELMSG
	CALL	PUTSTR
	LXI	D,BANNER
	CALL	PUTSTR
	LHLD	1H
	LXI	D,30H
	DAD	D
	MOV	A,M
	INX	H
	ORA	A
	JNZ	L029F
	MOV	A,M
	INR	A
	JZ	VEROLD
	DCX	H
	MOV	A,M
	INX	H
;check the CP/M version is 2.x (else abort)
L029F:
	CPI	2H
	JNZ	L02AF
	MOV	A,M
	CPI	64H
	JNC	L02AF
	CPI	1H
	JNC	VEROLD

;Version gate.  Falling through sets CPMNEW=0FFH (CP/M 2.x+); the
;version-check branches instead jump to VEROLD -- the 0AFH byte inside
;this CPI 0AFH -- which runs as XRA A; STA CPMNEW, leaving CPMNEW=0 to
;select the old-CP/M fallback paths (PFNOLD, the L2052 dead paths).
L02AF:
	MVI	A,0FFH
	CPI	0AFH
	STA	CPMNEW
	LDA	L01BD
	ORA	A
	JNZ	L02C7
	LXI	H,0FFFDH
	MOV	B,M
	MVI	A,0A9H
	MOV	M,A
	XRA	M
	MOV	M,B
	INR	A
;set SCRGATE from the CP/M IOBYTE
L02C7:
	LXI	H,SCRGATE
	MOV	M,A
	LDA	3H
	ANI	3H
	CPI	2H
	JNC	L02D7
	MVI	M,0FFH
;run SCRGEOM; aim the region pointers at PBEGMEM
L02D7:
	CALL	SCRGEOM
	LHLD	PBEGMEM
	XCHG
	LXI	H,BUFBEG
	MVI	A,4H
;copy PBEGMEM into each region base pointer
L02E3:
	MOV	M,E
	INX	H
	MOV	M,D
	INX	H
	DCR	A
	JNZ	L02E3
	XRA	A
	STAX	D
	INX	D
	XCHG
	SHLD	TXTBAS
;reset the gap pointers to TXTBAS (per-file re-init entry)
L02F2:
	LHLD	TXTBAS
	SHLD	TXTBEG
	SHLD	GAPBEG
	SHLD	GAPEND
	SHLD	TXTEND
	LXI	D,TXTROWS
	MVI	C,0B1H
	XRA	A
;clear the work-variable area
L0307:
	STAX	D
	INX	D
	DCR	C
	JNZ	L0307
	STA	5BH
	STA	68H
	STA	6BH
	STA	7DH
	LHLD	6H
	MOV	A,L
	CPI	6H
	JZ	L0326
	MOV	A,H
	SUI	7H
	MOV	H,A
;set BUFEND from the top of the TPA; check free memory
L0326:
	DCX	H
	SHLD	BUFEND
	LDA	L01B8
	ADI	0FH
	CMP	H
	JC	PGCONST
	CALL	FATAL
	DB	'NOT ENOUGH MEM',0H

;Derive the memory-scaled virtual-buffer paging constants from H, the
;high byte of BUFEND -- i.e. the size of the text buffer in 256-byte
;pages.  (ORA A then three RARs make A = H>>3, roughly the buffer size
;in 2K units.)
;  PGSCALE = ((H>>3) + 2) AND 3CH -- a batch count, forced to a
;    multiple of 4 and capped at 60 (3CH); PGSCAL2 = PGSCALE*2.  Both
;    feed SPILL's write-behind record arithmetic.
;  PGMARGN = max(PGSCALE, 8) -- the paging low-water margin in pages;
;    PGNEED reads it as PGMARGN*256 bytes via the word at L272F.
;  BUFLO   = 1024, a fixed free-space reserve.
;A buffer of at least 64H (100) pages -- about 25K -- counts as
;'large': then BUFHI = 2048 and IOBATCH = 16 records per read-ahead /
;write-behind batch; a smaller buffer gets BUFHI = 1024 and IOBATCH =
;8.  (L272C is also set to 8 here, but nothing ever reads it.)
;Bigger machines thus page in larger gulps and keep a deeper margin,
;so a given edit triggers fewer, larger disk transfers.
PGCONST:
	MOV	A,H
	ORA	A
	RAR
	RAR
	RAR
	INR	A
	INR	A
	ANI	3CH
	MOV	B,A
	STA	PGSCALE
	RLC
	STA	PGSCAL2
	MOV	A,B
	CPI	BS
	JNC	L035E
	MVI	A,BS
;store PGMARGN; choose BUFLO by memory size
L035E:
	STA	PGMARGN
	MOV	A,H
	CPI	64H
	LXI	H,L0400
	SHLD	BUFLO
	JC	L036E
	DAD	H
;store BUFHI; compute IOBATCH
L036E:
	SHLD	BUFHI
	MVI	A,BS
	STA	L272C
	JC	L037A
	ADD	A
;store IOBATCH; require a command-line filename
L037A:
	STA	IOBATCH
	LXI	H,5DH
	MOV	A,M
	DCX	H
	CPI	' '
	JNZ	L0397
	CALL	FATAL
	DB	'NO FILE NAME',0H
;build OUTFCB as a copy of the source FCB
L0397:
	MOV	A,M
	CALL	DRVMAP
	MOV	M,A
	LXI	D,OUTFCB
	PUSH	D
	LXI	B,10H
	CALL	MEMCPY
	MOV	A,M
	POP	H
	ORA	A
	JZ	L03B0
	CALL	DRVMAP
	DB	'w'
;flag DSTDRV when the output drive differs
L03B0:
	LDA	5CH
	CMP	M
	JZ	L03BC
	MVI	A,0FFH
	STA	DSTDRV
;build BAKFCB as WMBACKUP$$$
L03BC:
	MOV	A,M
	LXI	D,BAKFCB
	STAX	D
	LXI	H,L043B
	LXI	B,0BH
	INX	D
	CALL	MEMCPY
	LDA	DSTDRV
	ORA	A
	JZ	L03FD
	LXI	D,OUTFCB
	CALL	OPENF
	JZ	L03FD
	CALL	FATAL
	DB	'FILE EXISTS ON DESTINATION DSK',0H
;open the source file
L03FD:
	LXI	D,5CH
L0400:
	CALL	OPENF
	MVI	A,0FFH
	JZ	L040E
	STA	5BH
	JMP	L0421
;source not found: set NEWFIL, print 'NEW FILE'
L040E:
	STA	NEWFIL
	CALL	IPRINT
	DB	0AH,'NEW FILE',0DH,0AH,0AH,0H
;delete any stale output, then read the file in (FILLBUF)
L0421:
	LXI	D,OUTTYP
	PUSH	D
	CALL	CPYBAK
	LXI	D,OUTFCB
	CALL	DELF
	POP	D
	LXI	H,BAKTYP
	CALL	CPYTYP
	CALL	FILLBUF
	JMP	CMDLP
L043B:
	DB	'WMBACKUP$$$'

;'H': end this edit and start over on another file
EDNEXT:
	CALL	ENDEDIT
	CALL	CLSBAK
	DB	'!\',0H
	MOV	A,M
	STA	6CH
;point at the next file and re-init the buffer
L0453:
	LDA	OUTFCB
	MOV	M,A
	JMP	L02F2

;'E': end the edit (save) and exit
EDEND:
	CALL	ENDEDIT
	LXI	D,BAKFCB
	CALL	DELF

;ABORT -- unwind: reload SP from SAVSP and RET, dropping back to the
;main command loop after a fatal error.
ABORT:
	LHLD	SAVSP
	SPHL
	RET

;ENDEDIT -- finish the current file: the save half of the lifecycle
;INIT/CMDLP opened.  SAVCLO flushes all remaining buffered text to
;OUTFCB and closes it.  Then, unless this is a NEWFIL, the original
;source (005C) is RENAMEd to type BAKEXT ('BAK'), creating name.BAK;
;finally OUTFCB is RENAMEd to the original type (at 0065) so the freshly
;written file takes the original name.  EDEND ('E') calls it, deletes
;WMBACKUP$$$ and exits; EDNEXT ('H') calls it then re-inits for the
;next file.
ENDEDIT:
	CALL	SAVCLO
	LXI	H,NEWFIL
	MOV	A,M
	ORA	A
	LXI	D,5CH
	LXI	H,BAKEXT
	CZ	RENAME
	LXI	D,OUTFCB
	LXI	H,65H
	JMP	RENAME

;'O': abandon changes, return to the original file
EDORIG:
	CALL	ASKABRT
	JNZ	CMDLP
	CALL	CLSBAK
	LXI	D,OUTFCB
	CALL	CLOSEC
	DB	'!l',0H
	JMP	L0453

;prompt 'ABORT (Y/N)?'; Z if confirmed
ASKABRT:
	CALL	IPRINT
	DB	0DH,0AH,'ABORT (Y/N)? ',0H
	CALL	RDLINE
	CALL	UPCASE
	CPI	'Y'
	RET

;'Q': quit -- abandon the edit (after ASKABRT)
EDQUIT:
	CALL	ASKABRT
	JZ	ABORT

;CMDLP -- the top-level command loop.  Reloads the stack from SAVSP (so
;any ABORT lands back here), re-pushes itself as the return address,
;checks for a pending ^C (CKBRK), CMDINI-resets the scan window, prompts
;with '*', reads a command line with RDLINE, and runs it via CMDISP --
;looping until an end/quit command (EDEND/EDQUIT/...) returns to CP/M.
CMDLP:
	LHLD	SAVSP
	SPHL
	LXI	H,CMDLP
	PUSH	H
	CALL	CKBRK
	CALL	CMDINI
	LXI	H,LPONCE
	MOV	A,M
	ORA	A
	JNZ	CMDPRMT
	DCR	M
	LXI	H,L286C
	MVI	M,0H
	SHLD	L274D
	CALL	VIDEO
	CALL	CMDINI

;CMDLP: prompt '*' and read a command line
CMDPRMT:
	MVI	A,'*'
	CALL	CONOUT
	CALL	RDLINE
	SHLD	L274D
	MOV	A,M
	ORA	A
	JNZ	L04F6
	LDA	L286B
	CPI	LF
	JZ	L078D
;dispatch a single-letter edit command (H/Q/O/E)
L04F6:
	MOV	B,A
	PUSH	H
	INX	H
	CALL	SKIPWS
	POP	H
	ORA	A
	JNZ	L0519
	MOV	A,B
	CALL	UPCASE
	CPI	'H'
	JZ	EDNEXT
	CPI	'Q'
	JZ	EDQUIT
	CPI	'O'
	JZ	EDORIG
	CPI	'E'
	JZ	EDEND
;run the command line through CMDISP
L0519:
	CALL	CMDISP
	RZ
;report ' ???' for an unrecognized command
L051D:
	CALL	IPRINT
	DB	0DH,0AH,' ???',0H
;re-echo the command line and loop
L0527:
	LHLD	L274D
	XCHG
	CALL	PUTSTR
	CALL	CRLF
	JMP	CMDLP

;print the inline message after the CALL, abort to CMDLP
ERRMSG:
	CALL	ATBOT
	CALL	CRLF
	POP	D
	CALL	PUTSTR
	JMP	L051D

;CMDISP -- WordMaster's command-mode interpreter (the line-editor
;side; 'V' switches to full-screen VIDEO mode).  CMDINI resets the
;scan limits, then each command is read with CGETU and dispatched.
;Most commands take an optional [+/-][count|'#'] prefix parsed by CNUM
;into CMDCNT / DIRFLG ('#' = 65535/whole file, '-' = backward).
;Command letters (per WM.HLP):
;  C move chars (CHRPOS)   D delete chars (DELLN/DELTO)
;  L move lines (GOLINE)   K kill lines    T type lines
;  P move/type pages       @ move lines+type 1   B move top/bottom
;  I/A insert/append (CMDINS/APPEND)   <..>/M loop or macro (CMDLOOP)
;  F/N find short/long (FIND/FINDA)    S/R subst short/long (SUBS/SUBSA)
;  Q Q-buffer ops (QBUFOP)  Z sleep (SLEEP)   N! put char (PUTCHR)
;  Y yank/read file         W write lines to file
;  V enter video   H/E/O/Q end-restart/end/orig/quit   ^Q help   ; comment
;The dispatch ladder is at 0556..0624; '/' before F/N/S/R sets the
;exit-if-not-found option flag L275E.  The loop body is at 0636/054E.
CMDISP:
	PUSH	B
	PUSH	D
	PUSH	H
	SHLD	CMDPTR
	CALL	CMDINI
	LXI	H,CMDNEXT
	PUSH	H

;CMDISP: parse one command (clear count, skip spaces, read letter)
CMDSCAN:
	LHLD	CMDPTR
	CALL	CLRCNT
	CALL	SKIPWS
	SHLD	L274D
	PUSH	H
	CALL	CGETU
	SHLD	CMDPTR
	POP	H
	ORA	A
	JZ	CMDDONE
	CPI	'>'
	JZ	CMDDONE
	CPI	';'
	JZ	SKIPEOL
	CPI	11H
	JZ	KEYJ
	CPI	4H
	JZ	L062C
	CPI	'V'
	JZ	VIDEO
	CALL	CNUM
	CALL	SKIPWS
	SHLD	L2754
;read the command letter and dispatch it
L0588:
	LHLD	L2754
	CALL	CGETU
	SHLD	L2752
	SHLD	CMDPTR
	ORA	A
	JZ	L0790
	CPI	'C'
	JZ	L072C
	CPI	'D'
	JZ	L0732
	CPI	'K'
	JZ	DELLN
	CPI	'L'
	JZ	MVLLOOP
	CPI	'P'
	JZ	L07CD
	CPI	'T'
	JZ	L079A
	PUSH	H
	LHLD	CMDCNT
	XCHG
	LXI	H,2H
	CALL	CMP16
	POP	H
	JNC	L05CA
	CPI	'B'
	JZ	L0747
;'/' prefix: set the exit-if-not-found OPTFLG
L05CA:
	CPI	'/'
	JNZ	L05DD
	MVI	A,0FFH
	STA	OPTFLG
	CALL	CGETU
	SHLD	CMDPTR
	SHLD	L2752
;dispatch the F/N/R/S and remaining commands
L05DD:
	CPI	'F'
	JZ	L0835
	CPI	'N'
	JZ	L083B
	CPI	'R'
	JZ	L0847
	CPI	'S'
	JZ	L0841
	CALL	NOBACK
	CPI	'Q'
	JZ	QBUFOP
	CALL	OPTSET
	JNZ	CMDDONE
	CPI	'A'
	JZ	APPEND
	CPI	'I'
	JZ	CMDINS
	CPI	'Z'
	JZ	SLEEP
	CPI	'<'
	JZ	CMDLOOP
	CPI	'M'
	JZ	CMDLOOP
	CPI	'!'
	JZ	PUTCHR
	CPI	'W'
	JZ	WRITEF
	CPI	'Y'
	JZ	YANKF

;CMDISP: command finished -> restore and return
CMDDONE:
	POP	H
	ORA	A
	JMP	POPRET
;^D: trap to the debugger via RST 7 (if DBGFLG)
L062C:
	LDA	DBGFLG
	ORA	A
	JZ	CMDDONE
	JMP	38H

;CMDISP: after a command, re-init and continue to the next
CMDNEXT:
	DCX	SP
	DCX	SP
	CALL	CMDINI
	CALL	CNTTST
	JNZ	L0588
	JMP	CMDSCAN

;fetch next command-line char, advance CMDPTR (Z at end)
CGETC:
	MOV	A,M
	ORA	A
	RZ
	INX	H
	RET

;CGETC, upper-cased if a letter
CGETU:
	CALL	CGETC

;fold A (a-z) to upper case
UPCASE:
	CPI	'a'
	RC
	CPI	'{'
	RNC
	ANI	0DFH
	RET

;abort the command if DIRFLG is backward; A preserved
NOBACK:
	PUSH	PSW
	LDA	DIRFLG
	ORA	A
	JM	L051D
	POP	PSW
	RET

;NZ if the '/' command option (OPTFLG) is set; A preserved
OPTSET:
	PUSH	B
	MOV	B,A
	LDA	OPTFLG
	ORA	A
	MOV	A,B
	POP	B
	RET

;reset the paging-window limits for a whole-file command scan
CMDINI:
	LXI	H,PGINIT
	SHLD	WRLIM
	SHLD	RDLIM
	LXI	H,0H
	SHLD	OPTFLG
	DCR	L
	SHLD	L26A5
	RET

;';' command: skip the rest of the command line (to CR)
SKIPEOL:
	SHLD	CMDPTR
	CALL	CGETC
	RZ
	CPI	CR
	RZ
	JMP	SKIPEOL

;'<'..'>' / 'M': repeat command group n times (loop/macro)
CMDLOOP:
	XCHG
	CALL	CKSTACK
	LHLD	L275A
	XCHG
;run the looped command group once
L0691:
	CALL	CMDISP
	RC
	CPI	'>'
	JZ	L069E
	ORA	A
	JNZ	L051D
;decrement the loop count; stop at 0
L069E:
	MOV	A,D
	ORA	E
	RZ
	DCX	D
	MOV	A,D
	ORA	E
	RZ
	CALL	POLLBRK
	JMP	L0691

;QBUFOP -- the 'Q' command: operations on the Q-buffer, a SECOND gap
;buffer (QBEG..QEND, with QEND as its gap/insertion point) used for
;block move/copy, repeated text and macros.  The next letter selects
;the operation (a leading CMDCNT and a '/' append flag still apply):
;  QP (QPUT)  put CMDCNT lines into the Q-buffer, deleting from the file
;  QG (QGET)  copy the Q-buffer into the file at the cursor
;  QL (QLOAD) load the command-line text$ into the Q-buffer
;  QT (QTYPE) type the Q-buffer to the console
;  QK (QKILL) clear the Q-buffer (QEND := QBEG)
;  QX (QEXEC) run the Q-buffer contents as commands (macro), CMDCNT x
;Without '/', QP/QL first clear the buffer (QCLRNEW); with '/' they
;append.  QPUT/QLOAD grow the Q-buffer through the same gap machinery
;as the text (MKGAP, then INSSTR / INSBLK / CPYGAP), guarded by QROOM
;('QBUF FULL').  QEXEC feeds QBEG to CMDISP under a CKSTACK guard, so a
;runaway macro raises 'STACK OVFL' rather than crashing.
QBUFOP:
	CALL	CGETU
	SHLD	CMDPTR
	SHLD	L2752
	CPI	'P'
	JZ	QPUT
	CPI	'X'
	JZ	QEXEC
	PUSH	PSW
	CALL	CNTDEC
	POP	PSW
	CPI	'L'
	JZ	QLOAD
	CPI	'T'
	JZ	QTYPE
	CPI	'K'
	JZ	QKILL
	CPI	'G'
	JZ	QGET
	JMP	L051D

;QX: run the Q-buffer contents as commands (macro)
QEXEC:
	CALL	CKSTACK
	LHLD	CMDPTR
	PUSH	H
	LHLD	L2754
	PUSH	H

;QX macro replay loop: run the Q-buffer through CMDISP once
QXLOOP:
	LHLD	CMDCNT
	PUSH	H
	CALL	HOLEQ
	LHLD	QBEG
	CALL	CMDISP
	JC	QXNEXT
	JNZ	QXERR

;restore the count and repeat the QX macro CMDCNT times
QXNEXT:
	POP	H
	SHLD	CMDCNT
	CC	CLRCNT
	CALL	CNTDEC
	JNZ	QXLOOP
	POP	H
	SHLD	L2754
	POP	H
	SHLD	CMDPTR
	RET

;' QX?' macro error
QXERR:
	CALL	IPRINT
	DB	' QX?',0H
	JMP	L0527

;stack-overflow guard ('STACK OVFL')
CKSTACK:
	LXI	H,0D6C4H
	DAD	SP
	RC
	CALL	ERRMSG
	DB	'STACK OVFL',0H
;'C' command: move CMDCNT chars, then scroll
L072C:
	CALL	CHRPOS
	JMP	SCRLST
;'D' command: delete CMDCNT chars
L0732:
	CALL	CHRPOS

;Delete primitives.  DELTO removes the text between the cursor and
;address HL by swallowing it into the gap (extending GAPBEG backward or
;GAPEND forward per the sign), then UPDMARK + page.  DELLN = GOLINE then
;DELTO (delete CMDCNT lines); the video deletes are the single-char
;cases -- DELL (char left, via SETGAPB) and DELR (char right).
DELTO:
	JM	L073E
	SHLD	GAPEND
	JMP	L0741
;backward delete: set GAPBEG to the target
L073E:
	SHLD	GAPBEG
;commit the delete (UPDMARK) and page
L0741:
	CALL	UPDMARK
	JMP	PAGESTP
;'B' command: move to top/bottom of file
L0747:
	LDA	DIRFLG
	CMA

;move to the far end (DIRFLG=FF, count=FFFF)
MVLMAX:
	LXI	H,0FFFFH

;set DIRFLG=A and CMDCNT=HL, then move lines
MVLINED:
	STA	DIRFLG

;set CMDCNT=HL, then move that many lines (MVLLOOP)
MVLINES:
	SHLD	CMDCNT

;loop GOLINE + SCRLST until the line count runs out
MVLLOOP:
	CALL	GOLINE
	CALL	SCRLST
	CALL	CNTTST
	JNZ	MVLLOOP
	RET

;move one line forward, preserving CMDCNT
MVL1:
	LXI	D,1H
	LHLD	CMDCNT
	PUSH	H
	XCHG
	CALL	MVLINES
	POP	H
	SHLD	CMDCNT
	RET

;set up a backward move (DIRFLG=FF), then MVLINED
SETBWD:
	MVI	A,0FFH
	CPI	0AFH
	JMP	MVLINED

;delete CMDCNT lines from the cursor (GOLINE + DELTO)
DELLN:
	CALL	GOLINE
	JMP	DELTO

;CMDCNT=1, forward (DIRFLG=0)
SETC1:
	LXI	H,1H

;CMDCNT=HL, forward (DIRFLG=0)
SETC0:
	XRA	A

;CMDCNT=HL, DIRFLG=A, clear L271E
SETCNT:
	STA	DIRFLG
	XRA	A
	STA	L271E
	SHLD	CMDCNT
	RET
;bare LF: set the count to 1
L078D:
	CALL	SETC1
;CR / '@': move lines and type one
L0790:
	CALL	MVLLOOP
	LXI	H,1H

;display the current line ('T' / scroll helper)
SHOWLN:
	XRA	A
	CALL	SETCNT
;'T' command: type CMDCNT lines
L079A:
	CALL	LINEPOS
	XCHG
	JM	L07B3
	LHLD	GAPEND
	XCHG
	JNC	TYPRNG0
	CALL	TYPRNG0
	MVI	A,'}'

;output the char in A to the console twice
CONOUT2:
	CALL	CONOUT
	JMP	CONOUT
;before the cursor: mark with '{'
L07B3:
	LHLD	GAPBEG
	MVI	A,'{'
	CC	CONOUT2

;clear the count, then TYPERNG
TYPRNG0:
	CALL	CLRCNT

;type the buffer range DE..HL to the console
TYPERNG:
	CALL	CMP16
	RZ
	LDAX	D
	CALL	CONOUT
	INX	D
	CALL	POLLBRK
	JMP	TYPERNG
;'P' command: move / type CMDCNT pages
L07CD:
	LHLD	CMDCNT
	PUSH	H
	LHLD	DIRFLG
	PUSH	H
	CALL	CNTTST
	LHLD	HITE
	MVI	H,0H
	DCX	H
	PUSH	H
	CNZ	MVLINES
	POP	H
	CALL	SHOWLN
	POP	H
	SHLD	DIRFLG
	POP	H
	SHLD	CMDCNT
	CALL	CNTDEC
	CALL	MOREIN
	RNZ
	LDA	DIRFLG
	ORA	A
	LXI	H,GAPEND
	JP	L0802
	LXI	H,TXTBEG
;compute the span; return if empty
L0802:
	CALL	PRSPAN
	RNZ

;clear the command count (CMDCNT) and direction
CLRCNT:
	PUSH	H
	LXI	H,0H
	CALL	SETC0
	POP	H
	RET

;'Z': sleep n seconds (busy-delay loop)
SLEEP:
	LXI	H,0A000H
;sleep delay loop (decrement a 16-bit counter)
L0812:
	XTHL
	XTHL
	DCX	H
	MOV	A,H
	ORA	L
	JNZ	L0812

;decrement CMDCNT, then CNTTST
CNTDEC:
	PUSH	H
	LHLD	CMDCNT
	MOV	A,H
	ORA	L
	JZ	L0824
	DCX	H
;store the decremented count
L0824:
	SHLD	CMDCNT
	POP	H

;Z when CMDCNT (and L271E) reach 0; also polls for break
CNTTST:
	PUSH	H
	LHLD	CMDCNT
	LDA	L271E
	ORA	H
	ORA	L
	POP	H
	JMP	POLLBRK
;'F': short find, then handle the result
L0835:
	CALL	FIND
	JMP	L084A
;'N': whole-file find
L083B:
	CALL	FINDA
	JMP	L084A
;'S': substitute after a short find
L0841:
	CALL	SUBS
	JMP	L084A
;'R': substitute after a whole-file find
L0847:
	CALL	SUBSA
;found -> advance; not found -> error / option exit
L084A:
	JNC	CNTDEC
	CALL	OPTSET
	JNZ	L085E
	CALL	IPRINT
	DB	' ## ',0H
	JMP	L0527
;not found: skip the command, abort with carry
L085E:
	CALL	SKIPCMD
	CALL	CLRCNT
	POP	H
	ORA	A
	STC
	JMP	POPRET
;stack check, then skip a command
L086A:
	CALL	CKSTACK
	CALL	SKIPCMD

;skip over one command in a loop / macro body
SKIPCMD:
	LHLD	CMDPTR
	CALL	CGETU
	SHLD	CMDPTR
	CPI	'<'
	JZ	L086A
	CPI	'M'
	JZ	L086A
	CPI	'A'
	JZ	L08CE
	CPI	'F'
	JZ	L08CE
	CPI	'I'
	JZ	L08CE
	CPI	'N'
	JZ	L08CE
	CPI	'R'
	JZ	L08CB
	CPI	'S'
	JZ	L08CB
	CPI	'W'
	JZ	L08CE
	CPI	'Y'
	JZ	L08CE
	CPI	';'
	CZ	SKIPEOL
	JZ	SKIPCMD
	CPI	'Q'
	JNZ	L08C3
	CALL	CGETU
	SHLD	CMDPTR
	CPI	'L'
	JZ	L08CE
;stop skipping at '>' (loop end)
L08C3:
	CPI	'>'
	RZ
	ORA	A
	RZ
	JMP	SKIPCMD
;skip a search-string argument
L08CB:
	CALL	RDSTR
;skip a string argument, keep skipping
L08CE:
	CALL	RDSTR
	JMP	SKIPCMD

;'A': do 1L then enter insert (append to next line)
APPEND:
	CALL	MVL1

;'I': insert text from the command line ("Itext$")
CMDINS:
	LHLD	L2752
	MOV	A,M
	ORA	A
	JZ	L0ACE
	CALL	RDSTR2
	CALL	INSREPL
	LDA	SRCHLEN
	ORA	A
	LXI	D,CRLFB
	MVI	A,2H
	CZ	INSCNT
	JMP	CNTDEC

;'N!': put character code N straight into the file
PUTCHR:
	LDA	CMDCNT
	PUSH	PSW
	CALL	CLRCNT
	POP	PSW
	ANI	7FH
	CALL	PUTGAP
	CPI	EOF
	RNZ

;print ' TURKEY ' (the ^Z easter egg)
TURKEY:
	CALL	IPRINT
	DB	' TURKEY ',0DH,0AH,0H
	RET

;RDSTR for the replacement string (source ptr L2752)
RDSTR2:
	PUSH	H
	LHLD	L2752
	JMP	L091E

;RDSTR -- copy a delimiter-terminated string from the command line
;into SRCHBUF, translating the escapes ^N (0EH) -> CR,LF and ^Y (19H)
;-> ESC, and recording the length in SRCHLEN.  RDSTR reads the search
;string (via CMDPTR); RDSTR2 reads the replacement (via L2752).
RDSTR:
	PUSH	H
	LHLD	CMDPTR
;begin reading a delimited string into SRCHBUF
L091E:
	PUSH	B
	PUSH	PSW
	LXI	D,SRCHBUF
	PUSH	D
	MVI	C,0FFH
;scan a string char; ^N -> CR,LF
L0926:
	CALL	CGETC
	CPI	0EH
	JNZ	L093B
	MVI	A,CR
	INR	C
	INX	D
	STAX	D
	MVI	A,LF
;store CR (or ESC) and continue
L0935:
	INR	C
	INX	D
	STAX	D
	JMP	L0926
;^Y -> ESC
L093B:
	CPI	19H
	JNZ	L0945
	MVI	A,ESC
	JMP	L0935
;store the char; stop at a terminator
L0945:
	CALL	PUTSKC
	JNZ	L0926
	STA	SRCHLEN
	SHLD	CMDPTR
	XRA	A
	STAX	D
	POP	D
	MOV	A,C
	STAX	D
	INX	D
	POP	PSW
	POP	B
	POP	H
	RET

;store a search-key char, then test for a terminator
PUTSKC:
	INR	C
	INX	D
	STAX	D

;Z if A terminates a search string (^Z or ESC)
ISTERM:
	CPI	EOF
	RZ
	CPI	ESC
	RZ
	ORA	A
	RET

;parse a [d:]name.typ from the command line into the FCB at DE
GETFCB:
	PUSH	B
	PUSH	D
	PUSH	H
	PUSH	D
	XRA	A
	MVI	C,10H
;clear the 16-byte FCB
L096D:
	STAX	D
	INX	D
	DCR	C
	JNZ	L096D
	POP	D
	PUSH	D
	LHLD	CMDPTR
	CALL	SKIPWS
	LDA	CPMNEW
	ORA	A
	JNZ	L099A
	PUSH	D
	SHLD	CMDPTR
	LXI	B,PFNOLD
	LXI	D,CMDPTR
	CALL	5H
	LHLD	CMDPTR
	POP	D
	JM	L09AC
	STAX	D
	JMP	L09AC
;handle the 'd:' drive prefix
L099A:
	INX	H
	MOV	A,M
	DCX	H
	CPI	':'
	JNZ	L09AC
	CALL	GETFNC
	JZ	L09AC
	SUI	40H
	STAX	D
	INX	H
;copy the 8-char name, then the type
L09AC:
	INX	D
	MVI	C,8H
	CALL	CPYNAME
	CPI	'.'
	PUSH	PSW
	PUSH	H
	LXI	H,L09F0
	CNZ	CPYTYP
	POP	H
	POP	PSW
	MVI	C,3H
	CZ	CPYNAM0
	POP	D
	INX	D
	LDAX	D
	DCX	D
	CPI	' '
	JZ	L09DB
	CALL	SKIPWS
	CALL	CGETC
	SHLD	CMDPTR
	CALL	ISTERM
	JZ	POPRET
;'INVALID FILE NAME' error
L09DB:
	CALL	ERRMSG
	DB	'INVALID FILE NAME',0H
L09F0:
	MOV	C,H
	MOV	C,C
	MOV	B,D

;advance, then copy a name field
CPYNAM0:
	INX	H

;copy a filename field into the FCB (GETFNC chars)
CPYNAME:
	CALL	GETFNC
	JZ	L0A07
	STAX	D
	INX	D
	DCR	C
	JNZ	CPYNAME
;skip the rest of an over-long field
L0A00:
	CALL	GETFNC
	JNZ	L0A00
	RET
;pad the field with spaces
L0A07:
	PUSH	PSW
;space-pad loop
L0A08:
	MVI	A,' '
	STAX	D
	INX	D
	DCR	C
	JNZ	L0A08
	POP	PSW
	RET

;next filename char, upper-cased; Z at a delimiter
GETFNC:
	MOV	A,M
	CALL	ISFNSEP
	RZ
	INX	H
	CALL	UPCASE
	ORA	A
	RET

;Z if A is a filename delimiter (. : * ? or space)
ISFNSEP:
	CPI	'.'
	RZ
	CPI	':'
	RZ
	CPI	'*'
	RZ
	CPI	'?'
	RZ
	CPI	' '
	RNC
	CMP	A
	RET

;QL: load command-line text into the Q-buffer
QLOAD:
	CALL	QCLRNEW
	CALL	RDSTR2
	LXI	H,QEND
	JMP	INSSTR

;QT: type the Q-buffer to the console
QTYPE:
	LXI	H,QBEG
	CALL	LDPAIR
	JMP	TYPERNG

;clear the Q-buffer unless append ('/') mode is set
QCLRNEW:
	CALL	OPTSET
	RNZ

;QK: clear the Q-buffer (QEND := QBEG)
QKILL:
	LHLD	QBEG
	SHLD	QEND
	RET

;QG: copy the Q-buffer into the file at the cursor
QGET:
	LXI	H,QBEG
	CALL	PRSPAN
	CALL	LDHLI
	XCHG
	JMP	INSBLK

;QP: move lines from the file into the Q-buffer
QPUT:
	CALL	QCLRNEW
;QPUT loop: make room, take one line into the Q-buffer
L0A5E:
	LXI	H,QEND
	CALL	MKGAP
	CALL	GOLINE
	XCHG
	LHLD	GAPEND
	XCHG
	CALL	SPANBC
	LXI	H,QEND
	CALL	QCOPY
	CALL	HOLEQ
	CALL	PAGESTP
	CALL	CNTTST
	JNZ	L0A5E
	RET

;copy a span from the file into the Q-buffer, deleting it
QCOPY:
	CALL	CKLEN
	RZ
;QCOPY loop: copy a chunk into the Q-buffer, deleting it
L0A86:
	CALL	MKGAP
	CALL	QROOM
	XCHG
	LHLD	GAPEND
	XCHG
	CALL	CPYGAP
	XCHG
	SHLD	GAPEND
	XCHG
	CALL	UPDMARK
	DCR	B
	JNZ	L0A86
	RET

;ensure the Q-buffer has room ('QBUF FULL' otherwise)
QROOM:
	PUSH	B
	PUSH	D
	PUSH	H
	LXI	H,QBEG
	CALL	PRSPAN
	LHLD	BUFBEG
	XCHG
	LHLD	BUFEND
	CALL	SUBHD
	CALL	NEGBC
	DAD	B
	LXI	D,RESVMEM
	CALL	CMP16
	JC	POPRET
	CALL	ERRMSG
	DB	'QBUF FULL',0H
;begin inserting typed text at the cursor
L0ACE:
	CALL	CLRCNT
	CALL	MKGAPB
;read & insert characters until a terminator
L0AD4:
	CALL	POLLKEY
	PUSH	PSW
	CC	LINEBEG
	POP	PSW
	JC	L0AD4
	CALL	CONOUTC
	CALL	POLLBRK
	CPI	EOF
	RZ
	CPI	ESC
	RZ
	LXI	H,L0AD4
	PUSH	H
	CPI	1FH
	JZ	L0AF9
	CPI	DEL
	JNZ	L0B06
;rubout: delete the char to the left
L0AF9:
	CALL	PEEKLX
	CALL	CONOUT

;commit a new GAPBEG (store + UPDMARK)
SETGAPB:
	SHLD	GAPBEG
	CALL	UPDMARK
	RET
;dispatch a control char typed during insert
L0B06:
	CPI	' '
	JNC	PUTGAP
	CPI	19H
	JNZ	L0B12
	MVI	A,ESC
;^E / ^U / ^X handling during insert
L0B12:
	CPI	5H
	JZ	CRLF
	CPI	15H
	JZ	L0B21
	CPI	18H
	JNZ	L0B30
;insert the leading whitespace of the line
L0B21:
	CALL	CRLF
;copy leading whitespace, stop at LF
L0B24:
	CALL	PEEKLX
	CPI	LF
	RZ
	SHLD	GAPBEG
	JMP	L0B24
;^H during insert: delete back a char
L0B30:
	CPI	BS
	JNZ	L0B49
	LDA	CURCOL
	ORA	A
	RZ
	CALL	PEEKLX
	CPI	LF
	RZ
	CPI	CR
	RZ

;erase one char on screen (BSCHAR) and commit GAPBEG
BSGAP:
	CALL	BSCHAR
	JMP	SETGAPB
;^\ during insert: delete back a word
L0B49:
	CPI	1CH
	JNZ	L0B7D
;delete back over the current word
L0B4E:
	LDA	CURCOL
	ORA	A
	RZ
	CALL	PEEKLX
	CPI	CR
	RZ
	CPI	LF
	RZ
	PUSH	PSW
	CALL	BSGAP
	POP	PSW
	CPI	TAB
	JZ	L0B4E
	CPI	' '
	JZ	L0B4E
;delete back over the preceding whitespace
L0B6B:
	LDA	CURCOL
	ORA	A
	RZ
	CALL	PEEKLX
	CALL	ISALNUM
	RNC
	CALL	BSGAP
	JMP	L0B6B
;^R during insert: re-display from line start
L0B7D:
	CPI	12H
	JNZ	L0B9D
	CALL	CRLF

;find the buffer start of the current line (scan back to LF)
LINEBEG:
	LHLD	GAPBEG
;scan back to the start of the line
L0B88:
	DCX	H
	CALL	CKLOW
	JC	L0B95
	MOV	A,M
	CPI	LF
	JNZ	L0B88
;type from the line start to the cursor
L0B95:
	INX	H
	XCHG
	LHLD	GAPBEG
	JMP	TYPERNG
;CR -> insert CR,LF; else store the char
L0B9D:
	CPI	CR
	JNZ	PUTGAP

;insert a CR,LF at the cursor with screen echo
PUTCRLF:
	MVI	A,CR
	CALL	PUTGAP
	MVI	A,LF
	CALL	CONOUT

;PUTGAP -- the low-level insert: ensure a free gap byte (GAPRSV),
;store the character in A at the gap, then advance and record GAPBEG
;(updating the file-record position map via 1D9B).
PUTGAP:
	PUSH	PSW
	CALL	GAPRSV
	CALL	LDHLI
	POP	PSW
	MOV	M,A
	INX	H
	JMP	SETGAPB

;visually erase the last displayed char (tab = many columns)
BSCHAR:
	CPI	TAB
	JNZ	L0BD6
	XCHG
	LHLD	TABPTR
	MOV	B,M
	XCHG
	INR	B
	RZ
	DCR	B
	RZ
;tab-backspace loop (erase one column each)
L0BC8:
	CALL	BSCOL
	DCR	B
	JNZ	L0BC8
	XCHG
	DCX	H
	SHLD	TABPTR
	XCHG
	RET
;backspace a non-tab char (one column)
L0BD6:
	CPI	ESC
	JZ	BSCOL
	CPI	' '
	CC	BSCOL

;erase one screen column (left, space, left)
BSCOL:
	CALL	CURLEFT
	MVI	A,' '
	CALL	PUTCC
	JMP	CURLEFT

;CY if HL is below TXTBEG (buffer low-bound check)
CKLOW:
	XCHG
	LHLD	TXTBEG
	CALL	CMP16
	XCHG
	RNC
	XCHG
	LHLD	GAPBEG
	CALL	SUBDH
	PUSH	H
	CALL	REWIND
	LHLD	GAPBEG
	POP	D
	PUSH	PSW
	DAD	D
	POP	PSW
	RET

;PEEKL -- read the character immediately left of the cursor (the byte
;at GAPBEG-1) into A; carry is set (and A is 0) when already at TXTBEG.
;The wrapper at 0C14 calls this and, if at the edge, drops its return
;address to abort the calling edit command.
PEEKL:
	LHLD	GAPBEG
	DCX	H
	PUSH	D
	CALL	CKLOW
	POP	D
	RC
	MOV	A,M
	ORA	A
	RET

;PEEKL; on edge (CY) drop caller's return (mirror of RPEEKX)
PEEKLX:
	CALL	PEEKL
	RNC
	INX	SP
	INX	SP
	RET

;insert the SRCHBUF string at the cursor
INSREPL:
	LXI	H,GAPBEG

;insert the SRCHBUF string into the buffer at HL
INSSTR:
	LXI	D,SRCHBUF
	LDAX	D
	INX	D

;insert C bytes (from [DE]) into the buffer at HL
INSCNT:
	MOV	C,A
	MVI	B,0H
	JMP	L0C2C

;Gap-insertion path.  INSBLK splices a BC-counted byte range at [DE]
;into the text at the cursor; INSSTR / INSREPL do the same for the
;SRCHBUF string (into a given buffer / at the cursor).  All funnel
;through one loop that, per chunk, MKGAPs room then CPYGAPs the bytes
;into the gap (masking bit 7) and advances the gap pointer; MARKGB
;updates the record marks when the target is the main text gap.
INSBLK:
	LXI	H,GAPBEG
;insert: note GAPBEG, check the length
L0C2C:
	CALL	MARKGB
	CALL	CKLEN
	RZ
;insert loop: make gap room, copy a chunk
L0C33:
	CALL	MKGAP
	CALL	CPYGAP
	DCR	B
	JNZ	L0C33
	ORA	A
	RET

;copy C bytes [DE]->gap (masking bit 7), advance the pointer
CPYGAP:
	PUSH	H
	CALL	LDHLI
;copy-into-gap loop (mask bit 7)
L0C43:
	LDAX	D
	ANI	7FH
	MOV	M,A
	INX	D
	INX	H
	DCR	C
	JNZ	L0C43
	XCHG
	XTHL
	MOV	M,E
	INX	H
	MOV	M,D
	DCX	H
;restore DE and return
L0C53:
	POP	D
	RET

;GAPRSV -- guarantee at least one free byte in the gap before an insert:
;if the gap is non-empty just return &GAPBEG, otherwise fall into MKGAP
;to make room (relocating text, or paging it out to disk).
GAPRSV:
	PUSH	D
	LHLD	GAPBEG
	XCHG
	LHLD	GAPEND
	CALL	CMP16
	POP	D
	LXI	H,GAPBEG
	RC

;make gap room at GAPBEG
MKGAPB:
	LXI	H,GAPBEG

;MKGAP -- enlarge the gap when it is empty: first try relocating text
;(PUTHOLE); if the buffer is full, PAGEOUT text to disk to free RAM.
;FATAL-style 'MEM FULL' (via 0534) only if no room can be made.
MKGAP:
	PUSH	B
	PUSH	D
	PUSH	H

;MKGAP retry loop: relocate text / page out to free the gap
MKGAPL:
	CALL	PRSPAN
	MOV	A,B
	ORA	A
	JNZ	POPRET
	CALL	BUFSUM
	MOV	A,D
	ORA	A
	JNZ	MOVGAP
	CALL	MKROOM
	JNC	MKGAPL
	CALL	ERRMSG
	DB	'MEM FULL',0H

;Z if the BC byte count is zero (CKCOPY first)
CKLEN:
	CALL	CKCOPY
	INR	B
	INR	C
	DCR	C
	RNZ
	DCR	B
	RET

;'N': find scanning forward through the whole file
FINDA:
	CALL	FINDB
	RNC
	CALL	SCRLST
	JNC	FINDA
;search exhausted: set 'not found'
L0CA0:
	LDA	DIRFLG
	CALL	MVLMAX
	STC
	RET

;'R': substitute scanning through the whole file
SUBSA:
	CALL	SUBB
	RNC
	CALL	SCRLST
	JNC	SUBSA
	JMP	L0CA0

;'F': find one occurrence, paging the window as needed
FIND:
	CALL	FINDB
	RNC
	CALL	PAGEWIN
	RC

;Find / substitute engine.  The pattern lives in SRCHBUF; DIRFLG
;picks the scan direction.  Layers:
;  FINDB  -- one search within the in-RAM window; MATCHF (forward) or
;            MATCHB (backward) locate the pattern, then PUTCUR moves
;            the cursor to the hit.  CY if not found in the window.
;  SUBB   -- FINDB, then splice the replacement string into the gap.
;  FIND/SUBS (F,S)  -- retry FINDB/SUBB after paging one window in.
;  FINDA/SUBSA (N,R) -- loop over the whole file, scrolling the window
;            (1A87) until a hit or end-of-file (then flag 'not found').
;MATCHF/MATCHB walk the text with SCANF/SCANB (which find the next
;candidate first char) and compare the rest through WCMATCH so search
;wildcards work.  GOLINE (line moves) and CHRPOS (char moves) reuse
;SCANF/SCANB and feed PUTCUR for the C/D/L cursor commands.
FINDB:
	CALL	RDSTR2
	LDA	DIRFLG
	ORA	A
	JM	L0CD8
	LXI	H,GAPEND
	CALL	FWDCNT
	LHLD	GAPEND
	RC
	CALL	MATCHF
;carry -> not found; else position the cursor
L0CD4:
	RC
	JMP	PUTCUR
;backward-search setup (scan toward TXTBEG)
L0CD8:
	LXI	H,TXTBEG
	CALL	FWDCNT
	LHLD	GAPBEG
	RC
	CALL	SUBLEN
	CALL	MATCHB
	JMP	L0CD4

;'S': substitute one occurrence, paging the window
SUBS:
	CALL	SUBB
	RNC
	CALL	PAGEWIN
	RC

;find + replace once within the buffer window
SUBB:
	CALL	FINDB
	LDA	SRCHBUF
	CALL	RDSTR
	RC
	MOV	B,A
	LDA	DIRFLG
	ORA	A
	MOV	A,B
	JM	L0D12
	LHLD	GAPBEG
	CALL	SUBHA
	SHLD	GAPBEG
	JMP	INSREPL
;forward replace: open the gap, splice in the text
L0D12:
	LHLD	GAPEND
	CALL	ADDAHL
	SHLD	GAPEND
	CALL	INSREPL
	CALL	GBSUBL
	JMP	PUTCUR

;compute the forward-available byte count into BC
FWDCNT:
	CALL	PRSPAN
	INX	B
	DCX	D
	LDAX	D
	INX	D
	PUSH	B
	MOV	B,A
	MOV	A,C
	SUB	B
	POP	B
	MOV	C,A
	MOV	A,B
	SBI	0H
	MOV	B,A
	RET

;HL = GAPBEG - search-string length
GBSUBL:
	LHLD	GAPBEG

;HL = HL - search-string length
SUBLEN:
	LDA	SRCHBUF

;HL = HL - A
SUBHA:
	PUSH	H
	MOV	H,A
	MOV	A,L
	SUB	H
	POP	H
	MOV	L,A
	MOV	A,H
	SBI	0H
	MOV	H,A
	RET
	DB	3AH,63H,27H	;:c'

;ADDAHL -- HL <- HL + A, unsigned (8-bit index into a table at HL).
ADDAHL:
	ADD	L
	MOV	L,A
	MOV	A,H
	ACI	0H
	MOV	H,A
	RET

;forward string-match of SRCHBUF in the text
MATCHF:
	LDAX	D
	ORA	A
	RZ
	PUSH	D
	CALL	SCANF
	JC	L0D77
	DCR	B
	DCR	C
	PUSH	H
;match the rest of the pattern (forward)
L0D5E:
	INX	D
	LDAX	D
	ORA	A
	JZ	L0D76
	CMP	M
	INX	H
	JZ	L0D5E
	DCX	H
	CALL	WCMATCH
	INX	H
	JZ	L0D5E
	POP	H
	POP	D
	JMP	MATCHF
;pattern matched: drop the saved pointer
L0D76:
	POP	D
;restore and return (failed match)
L0D77:
	POP	D
	RET

;backward string-match
MATCHB:
	LDAX	D
	ORA	A
	RZ
	INX	H
;scan backward for the first pattern char
L0D7D:
	PUSH	D
	LDAX	D
	CALL	SCANB
	JC	L0D77
	DCR	B
	DCR	C
	PUSH	H
;match the rest of the pattern (backward)
L0D88:
	INX	D
	INX	H
	LDAX	D
	ORA	A
	JZ	L0D99
	CMP	M
	JZ	L0D88
	CALL	WCMATCH
	JZ	L0D88
;mismatch: restore and retry one position back
L0D99:
	POP	H
	POP	D
	ORA	A
	JNZ	L0D7D
	RET

;buffer position CMDCNT characters from the cursor
CHRPOS:
	PUSH	B
	PUSH	D
	LXI	B,0H
	LHLD	CMDCNT
	XCHG
	LDA	DIRFLG
	ORA	A
	JM	L0DC7
	LHLD	GAPEND
	DAD	D
	JNC	L0DBD
	INX	H
	MOV	B,H
	MOV	C,L
	LXI	H,0FFFFH
;forward: clamp the move to TXTEND
L0DBD:
	XCHG
	LHLD	TXTEND
	CALL	SUBCLP2
	JMP	L0DDF
;backward: compute the move toward TXTBEG
L0DC7:
	LHLD	GAPBEG
	CALL	SUBHD
	JC	L0DD8
	CALL	NEGHL
	DB	'DM!',0H
	NOP
;clamp the backward move to TXTBEG
L0DD8:
	XCHG
	LHLD	TXTBEG
	CALL	SUBCLP
;add the in-gap offset; finish
L0DDF:
	DAD	B
	JMP	L0E4C

;locate a line position, backward / max count
LINPOSB:
	MVI	A,0FFH
	CALL	SETCNT

;locate the buffer position CMDCNT lines away
LINEPOS:
	PUSH	D
	LHLD	CMDCNT
	PUSH	H
	CALL	GOLINE
	POP	D
	JNC	L0C53
	PUSH	PSW
	CALL	PAGEWIN
	JNC	L0DFE
	POP	PSW
	POP	D
	RET
;store the located position
L0DFE:
	POP	PSW
	XCHG
	SHLD	CMDCNT
	POP	D

;GOLINE -- move CMDCNT lines from the cursor: forward (DIRFLG>=0) it
;scans for newlines with NLFWD, backward with NLBACK, paging the
;buffer window as the scan runs off either end.  Returns the target
;buffer address; the L/move-line commands hand it to PUTCUR.
GOLINE:
	PUSH	B
	PUSH	D
	LHLD	CMDCNT
	XCHG
	LXI	H,DIRFLG
	MOV	A,D
	ORA	E
	JNZ	L0E13
	DCR	M
;forward: count newlines toward TXTEND
L0E13:
	MOV	A,M
	ORA	A
	JM	L0E2F
	CALL	AFTLEN
	CALL	LDHLI
;forward newline-count loop
L0E1E:
	CALL	NLFWD
	JC	L0E4B
	DCR	B
	DCR	C
	DCX	D
	MOV	A,D
	ORA	E
	JNZ	L0E1E
	JMP	L0E4B
;backward: count newlines toward TXTBEG
L0E2F:
	INX	D
	LXI	H,TXTBEG
	CALL	PRSPAN
	LHLD	GAPBEG
;backward newline-count loop
L0E39:
	CALL	GETKEY
	CALL	NLBACK
	JC	L0E76
	DCR	B
	DCR	C
	DCX	D
	MOV	A,D
	ORA	E
	JNZ	L0E39
	INX	H
;swap to the result pointer
L0E4B:
	XCHG
;finish: store the position and remaining count
L0E4C:
	XRA	A
;store L271E; note if more input remains
L0E4D:
	STA	L271E
	CALL	MOREIN
	JNZ	L0E5C
	LXI	H,0H
	SHLD	L271E
;save CMDCNT and the target position
L0E5C:
	SHLD	CMDCNT
	XCHG
	SHLD	L2756
	LDA	DIRFLG
	ORA	A
	PUSH	H
	LXI	H,0FFFFH
	DAD	D
	JC	POPRET
	LHLD	NEWFIL
	DAD	H
	JMP	POPRET
;step back one and retry the backward count
L0E76:
	DCX	D
	XCHG
	MVI	A,0FFH
	JMP	L0E4D

;scan forward to the next newline (A=0AH, -> SCANF)
NLFWD:
	MVI	A,LF

;scan forward over BC bytes for a char (wildcard-aware)
SCANF:
	INR	B
	INR	C
	JMP	L0E8A
;forward char-scan compare (wildcard-aware)
L0E84:
	CMP	M
	CNZ	WCMATCH
	INX	H
	RZ
;forward char-scan loop counter
L0E8A:
	DCR	C
	JNZ	L0E84
	DCR	B
	JNZ	L0E84
	STC
	RET

;scan backward to a newline (-> SCANB)
NLBACK:
	MVI	A,LF

;scan backward over BC bytes for a char
SCANB:
	INR	B
	INR	C
	JMP	L0EA1
;backward char-scan compare
L0E9B:
	DCX	H
	CMP	M
	CNZ	WCMATCH
	RZ
;backward char-scan loop counter
L0EA1:
	DCR	C
	JNZ	L0E9B
	DCR	B
	JNZ	L0E9B
	STC
	RET

;WCMATCH -- match one search wildcard against the text byte at [HL].
;Per WM.HLP (showing the key typed into the search string):
;  01H (^A) matches ANY character;
;  13H (^S) matches a SEPARATOR -- any non-alphanumeric char (ISALNUM);
;  0FH (^O) matches NOT the following pattern byte (^OX = 'not X').
;Returns Z on a match.  Ordinary (>=20H) pattern bytes are compared
;verbatim by the caller; ^N/^Y in a key are pre-translated to CRLF/ESC.
WCMATCH:
	CPI	13H
	JZ	L0EC7
	RNC
	CPI	1H
	RZ
	CPI	0FH
	RNZ
	INX	D
	LDAX	D
	DCX	D
	ORA	A
	JZ	L0EC5
	CMP	M
	MVI	A,0FH
	JZ	L0ED0
	INX	D
;wildcard: report a match
L0EC5:
	CMP	A
	RET
;^S: match a separator (non-alphanumeric)
L0EC7:
	MOV	A,M
	CALL	ISALNUM
	MVI	A,13H
	JNC	L0EC5
;wildcard: report a mismatch
L0ED0:
	ORA	A
	RET

;whitespace or non-alphanumeric word-break test
ISWBRK:
	CALL	ISWHITE
	STC
	RZ

;test whether a char is a letter or digit
ISALNUM:
	CALL	ISDIGIT
	RC
	CALL	UPCASE
	CPI	'A'
	CMC
	RNC
	CPI	'['
	RET

;PUTCUR -- move the edit cursor to the buffer address in DE by sliding
;the gap to it.  DE is range-checked (TXTBEG..TXTEND, never inside the
;gap) and then the gap is shifted left (1E28, target <= GAPBEG) or
;right (1E05, target >= GAPEND) so GAPBEG/GAPEND straddle DE.  FATAL
;'PUTCUR ERR' on an out-of-range address.
PUTCUR:
	PUSH	B
	PUSH	D
	PUSH	H
	XCHG
	LHLD	TXTBEG
	CALL	CMP16
	CC	PUTCERR
	LHLD	TXTEND
	INX	H
	CALL	CMP16
	CNC	PUTCERR
	LHLD	GAPBEG
	INX	H
	CALL	CMP16
	JNC	PUTCRT
	XCHG
	LXI	D,TXTBEG
	JMP	GAPLF

;PUTCUR: target after the gap -> slide the gap right
PUTCRT:
	LHLD	GAPEND
	CALL	CMP16
	CC	PUTCERR
	XCHG
	LXI	D,GAPEND
	JMP	GAPRT

;'PUTCUR ERR' stub (bad cursor buffer address)
PUTCERR:
	CALL	ERRMSG
	DB	'PUTCUR ERR',0H

;REFRESH -- repaint the edit window and reposition the cursor.  Flow:
;SCRINIT ensures the screen is set up; DRWFLAG reads the up-to-date
;flags; a set DSPADJ triggers SCRLFIX; LAYOUT places the visible lines
;(scrolling so the cursor row fits).  If SCRNOK is clear it CLS-es and
;streams characters from the buffer (17FA / RGET) through CONOUT line
;by line, then sets SCRNOK.  If CURLOK is clear it walks the cursor
;line and repositions; it finishes with GOSAV and the insert-mode
;indicator, setting CURLOK.  RPOLL is consulted throughout so pending
;type-ahead can cut a slow repaint short.
REFRESH:
	CALL	SCRINIT
	CALL	DRWFLAG
	DCX	H
	ANA	M
	MVI	M,0H
	JNZ	PAINT
	LXI	H,DSPADJ
	MOV	A,M
	MVI	M,0H
	ORA	A
	PUSH	PSW
	CNZ	SCRLFIX
	POP	PSW
	JNZ	L0F57
	LXI	H,WINROW
	MOV	A,M
	ORA	A
	JP	L0F54
	XRA	A
	MOV	M,A
	STA	SCRNOK
;lay out the window
L0F54:
	CALL	LAYOUT
;detect a cursor-row change -> reposition
L0F57:
	LDA	MCROWP
	LHLD	MCROW
	SHLD	MCROWP
	CMP	L
	CNZ	NOTEMOV

;PAINT -- repaint the window body.  CLS-clears the screen, then streams
;the buffered text from the window top through CONOUT one char at a time
;(GETCNT for the before-gap run, RGET past the gap), a screen line per
;loop, polling RPOLL so pending type-ahead can cut a slow repaint short.
;On completion it sets SCRNOK so REFRESH won't repaint the body again
;until something dirties it.
PAINT:
	LDA	SCRNOK
	ORA	A
	JNZ	L0FA4
	CALL	CLRCURL
	CALL	CLS
	LHLD	WINROW
	CALL	MEASLO
	MVI	A,'{'
	CC	CONOUT2
	LXI	D,0H
;body-paint loop: poll, fetch the next char
L0F7F:
	CALL	RPOLL
	ANI	0C0H
	JNZ	L1055
	CALL	GETCNT
	JZ	L0F99
	CPI	LF
	JNZ	L0F93
	INX	D
;output the char, continue painting
L0F93:
	CALL	CONOUT
	JMP	L0F7F
;body painted: set SCRNOK
L0F99:
	XCHG
	SHLD	WINROW
	MVI	A,0FFH
	STA	SCRNOK
	MVI	E,0H
;skip the cursor-line paint if it is current
L0FA4:
	LDA	CURLOK
	ORA	A
	JNZ	L1039
	LHLD	CURSPOS
	CALL	GOROW
	CALL	RGET0
	CALL	RPOLL
	ANI	0E8H
	JNZ	L1055
;paint the cursor line
L0FBC:
	CALL	RGET
	JC	L0FD0
	CPI	LF
	JZ	RFDCX
	CALL	PUTDSP
	CALL	GETKEY
	JMP	L0FBC
;end the cursor line; check for more rows
L0FD0:
	CALL	ENDLN

;LDA-skip trick.  Read normally this 'LDA SKIPB8' just absorbs the next
;two bytes as its address operand and discards A; the JZ at 0FC4 instead
;targets RFDCX (0FD4, mid-operand), running those bytes as DCX H; INX B
;before both paths re-read L269D.  SKIPB8 is not real data.
	LDA	SKIPB8
	LDA	L269D
	ORA	A
	JNZ	L1039
	CALL	RPOLL
	ANI	0E8H
	JNZ	L1055
;extend painting toward the window bottom
L0FE5:
	PUSH	D
	XCHG
	LHLD	WINBOT
	CALL	CMP16
	XCHG
	POP	D
	JNC	L1006
	CALL	RPOLL
	ANI	0D4H
	JNZ	L1055
	CALL	RGET
	JC	L1006
	CALL	PUTDSP
	JMP	L0FE5
;feed newlines so the cursor row is on screen
L1006:
	LHLD	CURROW
	PUSH	H
;newline-feed loop
L100A:
	CALL	ENDLN
	LDA	CURROW
	LXI	H,OLDROW
	CMP	M
	JZ	L101A
	JNC	L1035
;stop feeding at the bottom row
L101A:
	LXI	H,TXTROWS
	CMP	M
	JNC	L1035
	CALL	RPOLL
	ANI	80H
	POP	H
	JNZ	L1055
	PUSH	H
	MVI	A,LF
	CALL	CONOUT
	MVI	E,0FFH
	JMP	L100A
;record OLDROW
L1035:
	POP	H
	SHLD	OLDROW
;set CURLOK; position the cursor; show insert mode
L1039:
	LXI	H,0FFFFH
	SHLD	CURLOK
	MVI	E,0H
	CALL	GOSAV
	LXI	H,INSMOD
	MOV	A,M
	ORA	A
	RZ
	INX	H
	MVI	M,0FFH
	MVI	A,'<'
	CALL	PUTCC
	JMP	GOSAV
;abort the repaint (a key is pending)
L1055:
	MVI	A,LF
	CALL	CONOUT
	JMP	GOSAV

;RPOLL -- during a repaint, scan the type-ahead buffer (25B7/25B9) and
;build a bit-mask (via the table at 10D6, keyed by REPACC / CURKEY /
;INSMOD / SAVROW) of which repaint phases may be skipped because a
;relevant key is already pending -- so a slow redraw yields promptly.
RPOLL:
	PUSH	B
	PUSH	D
	PUSH	H
	CALL	GETKEY
	LXI	B,6H
	LHLD	KBTAIL
	XCHG
	DCX	D
;type-ahead scan loop (build the redraw mask)
L106B:
	DCR	C
	JZ	L1084
	INX	D
	LDAX	D
	INR	A
	JNZ	L107A
	LXI	D,KBRING
	LDAX	D
	INR	A
;mask in one pending key
L107A:
	DCR	A
	JZ	L1084
	CALL	KEYMASK
	JMP	L106B
;include the current key when repeating
L1084:
	LDA	REPACC
	CPI	2H
	JC	L1092
	LDA	CURKEY
	CALL	KEYMASK
;fold in the INSMOD / SAVROW mask bits
L1092:
	LDA	INSMOD
	ORI	0F3H
	ANA	B
	MOV	B,A
	LDA	SAVROW
	ORA	A
	MOV	A,B
	JZ	L10A3
	ANI	0BFH
;clamp the mask near the screen bottom
L10A3:
	MOV	B,A
	RAR
	MOV	A,B
	JNC	L10B8
	LDA	SAVROW
	ADI	4H
	LXI	H,TXTROWS
	CMP	M
	MOV	A,B
	JC	L10B8
	ANI	0C3H
;return the redraw-skip mask
L10B8:
	JMP	POPRET

;OR a key's redraw-skip mask bits into B (RPOLL)
KEYMASK:
	CPI	DEL
	JNZ	L10C5
	MVI	A,' '
	ORA	B
	MOV	B,A
	RET
;clamp the key to the printable range
L10C5:
	CPI	' '
	JC	L10CC
	MVI	A,' '
;look the mask byte up in the table
L10CC:
	LXI	H,L10D6
	CALL	ADDAHL
	MOV	A,M
	ORA	B
	MOV	B,A
	RET
L10D6:
	DB	0H,40H,0H,80H,0H,80H,0H,20H,0H,8H,1H,40H,1H,5H,30H,20H	;.@..... ...@..0 
	DB	0H,0H,80H,0H,0H,0H,0H,0H,0H,30H,1H,80H,20H,0H,0H,20H	;.........0.. .. 
	DB	8H	;.

;VIDEO -- enter WordMaster's full-screen (video) edit mode (the 'V'
;command).  Sets TXTROWS = HITE-2 and WINROW = TXTROWS/4 (the cursor
;starts a quarter down), REFRESHes, then loops one keystroke at a time
;(loop top 1125): read a key (WAITKEY) into CURKEY and dispatch it via
;VKTAB / INSCHR / RUBOUT.  An auto-repeat machine speeds a held key:
;REPACC ramps 1 -> 4 -> 10H -> 40H, and PREVKEY remembers the last key
;so a repeat can be detected.  Exits video mode on the appropriate key.
VIDEO:
	LXI	H,0FF00H
	SHLD	L26A5
	XRA	A
	STA	REPACC
	LDA	HITE
	SUI	2H
	STA	TXTROWS
	RAR
	ORA	A
	RAR
	STA	WINROW
	CALL	SETRDRW
	CALL	PEEKL
	JC	L1125
	CPI	CR
	JNZ	L1125
	CALL	RPEEK
	CPI	LF
	CZ	KEYD
;video loop top: refresh, then read a key
L1125:
	CALL	REFRESH
	XRA	A
	STA	L275F
	LDA	CURKEY
	LXI	H,PREVKEY
	CMP	M
	JNZ	L1138
	MVI	A,0FFH
;store PREVKEY; arm the loop
L1138:
	MOV	M,A
	LXI	H,L1125
	PUSH	H
	LXI	H,REPACC
	DCR	M
	JZ	L1147
	JP	L1175
;set the repeat phase to 1
L1147:
	MVI	M,1H
;read a key; dispatch a non-zero key
L1149:
	CALL	WAITKEY
	STA	CURKEY
	CPI	0H
	JNZ	L1175
	LXI	H,REPACC
	MOV	A,M
	PUSH	PSW
	MVI	M,0H
	CALL	PAINT
	POP	PSW
	LXI	H,REPACC
	MVI	M,4H
	CPI	4H
	JNZ	L116B
	MVI	M,10H
;ramp the auto-repeat accelerator
L116B:
	CPI	10H
	JNZ	L1172
	MVI	M,40H
;loop for the next repeat tick
L1172:
	JMP	L1149
;char-at-cursor display (vestigial L26A4)
L1175:
	LXI	H,L26A4
	MOV	A,M
	MVI	M,0H
	ORA	A
	JZ	L11A8
	CALL	RPEEK
	JC	L11A0
	CPI	CR
	JZ	L11A0
	CPI	TAB
	JZ	L11A0
	CPI	DEL
	JNZ	L1196
	MVI	A,'~'
;show a control char as '^'
L1196:
	CPI	' '
	JNC	L119D
	MVI	A,'^'
;go display the char
L119D:
	JMP	L11A2
;show a blank at the cursor
L11A0:
	MVI	A,' '
;draw the cursor cell, then reposition
L11A2:
	CALL	PUTCC
	CALL	GOSAV
;read & dispatch the command key (VKTAB)
L11A8:
	CALL	GETKEY
	LDA	CURKEY
	CPI	DEL
	JZ	RUBOUT
	CPI	' '
	JNC	INSCHR
	PUSH	PSW
	ADD	A
	LXI	H,VKTAB
	CALL	ADDAHL
	CALL	LDHLI
	POP	PSW

;PCHL to the selected key handler
DISPKEY:
	PCHL

;VKTAB -- video-mode control-key handler table: one word per key
;^@..^_ (00..1FH), dispatched by KEYDISP.  Printable keys (>=20H) go
;to INSCHR and 7FH to RUBOUT instead.  Functions per WM.HLP:
;  ^E  cursor up line      ^X  cursor down line
;  ^S  cursor left char    ^D  cursor right char   (^S=^H, ^D=^L)
;  ^A  cursor left word    ^F  cursor right word
;  ^B  cursor right/left line (end/start)   ^Q  cursor right to tab
;  ^^  cursor top/bottom of screen
;  ^W  file down 1 line    ^Z  file up 1 line
;  ^R  file down a screen  ^C  file up a screen
;  RUB del char left       ^G  del char right
;  ^\  del word left        ^T  del word right
;  ^U  del to line start   ^K  del to line end     ^Y  del whole line
;  ^I  put TAB in file     ^N  put CRLF in file (open line)
;  ^O  insert mode on/off  ^P  put next char in file (^]=^P)
;  ^M  carriage return     ^J  display help (WM.HLP)
;  ESC exit video mode
;  ^@  do next char 4x     ^V  echo next char(s) to video
;(^@ and ^V are handled in the keyboard-input layer; KEYAT is their
;no-op fallthrough.  Handlers are labeled KEY<key> by control char.)
VKTAB:
	DW	KEYAT
	DW	KEYA
	DW	KEYB
	DW	KEYC
	DW	KEYD
	DW	KEYE
	DW	KEYF
	DW	KEYG
	DW	KEYH
	DW	INSCHR
	DW	KEYJ
	DW	KEYK
	DW	KEYD
	DW	KEYM
	DW	KEYN
	DW	KEYO
	DW	KEYP
	DW	KEYQ
	DW	KEYR
	DW	KEYH
	DW	KEYT
	DW	KEYU
	DW	KEYAT
	DW	KEYW
	DW	KEYX
	DW	KEYY
	DW	KEYZ
	DW	KEYESC
	DW	KEYFS
	DW	KEYP
	DW	KEYRS
	DW	RUBOUT

;^[  (ESC)
KEYESC:
	POP	H
	CALL	CLRCNT

;position to the bottom row if the (vestigial) L26A6 is set
ATBOT:
	LXI	H,L26A6
	MOV	A,M
	ORA	A
	RZ
	INR	M
	LHLD	TXTROWS
	JMP	GOROW

;^D  (also ^L)
KEYD:
	CALL	MVPREP
	CALL	RPEEKX
	CALL	ROWDN
	PUSH	PSW
	CALL	PUTCUR
	POP	PSW
	CPI	CR
	RNZ
	JMP	KEYD

;^H  (also ^S)
KEYH:
	CALL	PEEKLX
	CALL	ROWUP
	CALL	PUTCUR
	CALL	PEEKL
	CPI	CR
	RNZ
	CALL	NOTEMOV
	JMP	KEYH

;^F
KEYF:
	CALL	MVPREP
	CALL	RGET0
;^F: skip the current word
L1245:
	CALL	RGET
	JC	PUTCUR
	CALL	ISALNUM
	JC	L1245
	CALL	ROWDN
;^F: skip the following whitespace
L1254:
	CALL	RGET
	JC	PUTCUR
	CALL	ROWDN
	CALL	ISWHITE
	JZ	L1254
	DCX	H
	JMP	PUTCUR
;^A: step left over whitespace
L1267:
	CALL	ROWUP
	CALL	PUTCUR

;^A
KEYA:
	CALL	NOTEMOV
	CALL	PEEKLX
	CALL	ISWHITE
	JZ	L1267
	CALL	ROWUP
;^A: step left over the word
L127C:
	CALL	PUTCUR
	CALL	PEEKLX
	CALL	ISALNUM
	JC	L127C
	RET

;^B
KEYB:
	CALL	ISREP
	JZ	L12AC
	XRA	A
	STA	GOALCOL
	LHLD	CURROW
	PUSH	H
	LXI	H,0H
	SHLD	CURROW
	CALL	MEASCUR
	LHLD	L2756
	CALL	PUTCUR
	LDA	CURROW
	JMP	L132E
;^B repeat: go to end of line (GOALCOL=F0H)
L12AC:
	MVI	D,0H
	MVI	A,0F0H
;set GOALCOL and reposition on the line
L12B0:
	STA	GOALCOL
	JMP	L12F7

;^Q
KEYQ:
	MVI	D,0H
	LDA	GOALCOL
	ORI	7H
	INR	A
	JMP	L12B0

;^X
KEYX:
	CALL	GETREP
;^X: scroll if the cursor would leave the window
L12C4:
	PUSH	PSW
	LXI	H,SAVROW
	ADD	M
	LXI	H,TXTROWS
	SUB	M
	JC	L12F5
	INR	A
	LXI	H,WINROW
	CMP	M
	JNC	L12F5
	MOV	A,M
	DCR	A
	JM	L12F5
	CALL	DRWFLAG
	JZ	L12F5
	LXI	H,REPACC
	MVI	M,1H
	CALL	KEYZ
	CALL	MEASURE
	CALL	GOSAV
	POP	PSW
	JMP	L12C4
;restore A after the scroll check
L12F5:
	POP	PSW

;cursor-down body: reposition to GOALCOL one row down
MOVEDN:
	MOV	D,A
;move to GOALCOL on the row below
L12F7:
	LHLD	CURROW
	PUSH	H
	MVI	L,0H
	CALL	MVPREP
	JMP	L1332

;^E
KEYE:
	CALL	GETREP

;cursor-up body (^E)
CURUP:
	CALL	NOTEMOV
	LHLD	CURROW
	PUSH	H
	LXI	H,0H
	SHLD	CURROW
	PUSH	PSW
	MOV	L,A
	CALL	MEASCUR
	LHLD	L2756
	CALL	PUTCUR
	POP	PSW
	MOV	B,A
	LXI	H,WINROW
	CALL	SUBM
	LDA	CURROW
	SUB	B
	JP	L132E
	XRA	A
;clamp the up-move row to 0
L132E:
	MOV	D,A
	LXI	H,0H
;reposition to the target row / column
L1332:
	SHLD	CURROW
	CALL	RGET0
	CALL	TOROW
	CALL	TOCOL
	CALL	PUTCUR
	POP	H
	SHLD	CURROW

;^@  (also ^V)
KEYAT:
	RET

;^^
KEYRS:
	CALL	ISREP
	JZ	L1362
	LHLD	WINROW
	CALL	SETBWD
	LXI	H,0H
	SHLD	WINROW

;if the cursor line isn't current, flag a reposition
NOTEMOV:
	PUSH	PSW
	LDA	CURLOK
	ORA	A
	CZ	MRKCURE
	POP	PSW
	RET
;^^ repeat: go to the bottom of the screen
L1362:
	PUSH	D
	LHLD	BOTROWS
	DCX	H
	PUSH	H
	CALL	SETFWD
	POP	D
	LHLD	WINROW
	DAD	D
	SHLD	WINROW
	POP	D

;before a cursor move: force a redraw if the line isn't current
MVPREP:
	LDA	CURLOK
	ORA	A
	RNZ
	JMP	SETRDRW

;^Z
KEYZ:
	LDA	REPACC
	CPI	11H
	JNC	L1401
	CALL	DRWFLAG
	JZ	L1401

;^Z: step the cursor down a line until it reaches the window top
ZSTEP:
	LDA	WINROW
	DCR	A
	JP	ZROLL
	CALL	RPEEKX
	MVI	A,1H
	CALL	MOVEDN
	CALL	MEASURE
	CC	SETRDRW
	JMP	ZSTEP

;^Z: roll the screen up and paint the new bottom line
ZROLL:
	CALL	REDRAWQ
	XRA	A
	STA	ROWTMP
	LHLD	OLDROW
	CALL	GOROW
	LDA	CURROW
	LXI	H,LINTOP
	ADD	M
	MOV	D,A
	LHLD	WINAFT
	CALL	RECOUNT
;paint the new bottom line (before the cursor)
L13BD:
	CALL	RGET
	JC	L13EA
	CALL	CONOUT
	LDA	CURROW
	PUSH	H
	LXI	H,ROWTMP
	ADD	M
	POP	H
	CMP	D
	JC	L13BD
;paint the new bottom line (after the cursor)
L13D3:
	CALL	RGET
	JC	L13EA
	CALL	COLADV
	JC	L13EA
	CPI	LF
	JZ	L13EA
	CALL	CONOUT
	JMP	L13D3
;finish the ^Z scroll; adjust WINROW
L13EA:
	LHLD	CURROW
	SHLD	OLDROW
	CALL	FEEDNL
	CALL	DECWROW
	LDA	LINTOP
	LXI	H,MCROWP

;[HL] = [HL] - A
SUBM:
	CMA
	INR	A
	ADD	M
	MOV	M,A
	RET
;negate the count for a ^W scroll
L1401:
	CALL	GETREP
	CMA
	INR	A
	JMP	WSCRL

;^W
KEYW:
	CALL	GETREP

;^W: add the count to WINROW
WSCRL:
	LXI	H,WINROW
	ADD	M
	MOV	M,A
	JMP	MRKDRAW

;^R
KEYR:
	CALL	PEEKLX
	LHLD	WINROW
	INX	H
	CALL	SETBWD
	LHLD	TXTROWS
	DCX	H
	SHLD	WINROW

;request a full body repaint (SCRNOK := 0)
SETRDRW:
	PUSH	PSW
	XRA	A
	STA	SCRNOK
	POP	PSW
	RET

;^C
KEYC:
	XRA	A
	STA	BRKFLG
	CALL	RPEEKX
	LHLD	WINROW
	XCHG
	LHLD	BOTROWS
	DAD	D
	XRA	A
	CALL	MVLINED

;flag a body redraw + scroll fixup (SETRDRW + DSPADJ)
MRKDRAW:
	CALL	SETRDRW
	MVI	A,0FFH
	STA	DSPADJ
	RET

;DEL (7FH) / ^_ : delete char left
RUBOUT:
	CALL	PEEKLX

;delete the one character left of the cursor
DELL:
	CALL	SETGAPB
	CALL	MARKCUR
	CALL	ROWUP
	CALL	PEEKL
	CPI	CR
	JZ	RUBOUT
	RET
;^\ : delete one char back first
L145D:
	CALL	DELL

;^\
KEYFS:
	CALL	PEEKLX
	CALL	ISWHITE
	JZ	L145D
;^\ : delete back over the word
L1469:
	CALL	DELL
	CALL	PEEKLX
	CALL	ISALNUM
	JC	L1469
	RET

;^T
KEYT:
	CALL	RPEEKX
	CALL	ISWHITE
	JNZ	L148E
;^T: delete the whitespace at the cursor
L147F:
	CALL	DELR
	CALL	RPEEKX
	CALL	ISWHITE
	JZ	L147F
	JMP	DELWORD
;^T: delete the word at the cursor
L148E:
	CALL	DELWORD
	CALL	PEEKL
	JC	L149B
	CALL	ISWHITE
	RNZ
;^T: delete the trailing whitespace
L149B:
	CALL	RPEEKX
	CPI	' '
	JZ	L14A6
	CPI	TAB
	RNZ
;delete a space / tab
L14A6:
	CALL	DELR
	JMP	L149B
;delete-word loop
L14AC:
	CALL	DELR
	CALL	RPEEKX

;delete-word-right inner loop (word chars then break)
DELWORD:
	CALL	ISALNUM
	JC	L14AC
	CALL	ISWBRK
	CNC	DELR
	RET

;^U
KEYU:
	CALL	CLRCNT
	CALL	DELLN

;mark the cursor line for reposition (CURLOK := 0)
MARKCUR:
	MVI	E,0FFH

;mark the cursor line for reposition (CURLOK=0), A=0
MRKCURA:
	PUSH	PSW
	XRA	A
	STA	CURLOK
	POP	PSW
	RET

;^Y
KEYY:
	CALL	KEYU
	CALL	MRKCURE
	CALL	SETC1
	PUSH	D
	CALL	DELLN
	POP	D
	RET

;^K
KEYK:
	CALL	RPEEKX
	CPI	CR
	RZ
	CPI	LF
	RZ
	CALL	DELR
	JMP	KEYK

;^G
KEYG:
	CALL	RPEEKX

;delete the one character right of the cursor
DELR:
	CALL	MARKCUR

;commit a delete-right (GAPEND := HL, UPDMARK)
DELRC:
	SHLD	GAPEND
	CALL	UPDMARK
	CPI	CR
	JZ	KEYG
	CPI	LF
	RNZ

;set E=FF, then clear CURLOK
MRKCURE:
	MVI	E,0FFH

;clear CURLOK (cursor line needs reposition)
CLRCURL:
	PUSH	H
	LXI	H,0H
	SHLD	CURLOK
	POP	H
	RET

;^O
KEYO:
	LXI	H,INSMOD
	MOV	A,M
	CMA
	MOV	M,A
;force a full redraw (REDRAW=FFFF)
L1511:
	PUSH	H
	LXI	H,0FFFFH
	SHLD	REDRAW
	POP	H
	RET

;^P  (also ^])
KEYP:
	CALL	PAINT
	CALL	WAITKEY
	CPI	EOF
	JNZ	L1530
	CALL	TURKEY
	CALL	SLEEP
	CALL	MARKCUR
	MVI	A,EOF
;^P: CR -> Enter; else insert the literal char
L1530:
	CPI	CR
	JZ	KEYM
	CPI	LF
	CZ	SETRDRW

;insert printable char (also ^I tab)
INSCHR:
	PUSH	PSW
	LHLD	CURSPOS
	CALL	GOROW
	POP	PSW
	PUSH	D
	MVI	E,0H
	CALL	PUTDSP
	POP	D
	CALL	PUTGAP
	MOV	D,A
	CALL	RPEEK
	JC	L1579
	CPI	CR
	JZ	L1579
	MOV	B,A
	LDA	INSMOD
	ORA	A
	MOV	A,B
	JNZ	MRKCURA
	CMP	D
	JZ	L1573
	CPI	' '
	JC	DELR
	MOV	A,D
	CPI	' '
	CC	MRKCURA
	JC	DELRC
;overtype: replace the char and advance
L1573:
	CALL	DELRC
	JMP	L1583
;insert-at-end only if on the saved row
L1579:
	LDA	CURROW
	LXI	H,SAVROW
	CMP	M
	JNZ	MRKCURA
;after an edit: re-measure and save the cursor pos
L1583:
	PUSH	H
	CALL	MEASEND
	SHLD	CURSPOS
	LHLD	CURROW
	SHLD	SAVROW
	POP	H
	JMP	L1511

;^N
KEYN:
	CALL	GETREP
;^N loop: insert one CR,LF and step back
L1597:
	PUSH	PSW
	CALL	INSCRLF
	LHLD	GAPBEG
	DCX	H
	DCX	H
	CALL	PUTCUR
	POP	PSW
	DCR	A
	JNZ	L1597
	JMP	MRKCURE

;^M
KEYM:
	CALL	INCWROW
	LDA	INSMOD
	ORA	A
	JZ	L15CB
	CALL	RPEEK
	JC	L15C2
	CPI	CR
	JZ	L15C2
	MVI	E,0FFH
;Enter (insert): split the line, mark redraw
L15C2:
	CALL	ENDLN
	CALL	PUTCRLF
	JMP	MARKCUR
;Enter (overtype): move to the next line
L15CB:
	CALL	MVPREP
	CALL	RGET0
;scan forward to the line end
L15D1:
	CALL	RGET
	JC	L15DF
	CPI	LF
	JNZ	L15D1
	JMP	PUTCUR
;position at the line end
L15DF:
	CALL	PUTCUR

;insert a CR,LF pair into the text at the cursor
INSCRLF:
	MVI	A,CR
	CALL	PUTGAP
	MVI	A,LF
	JMP	PUTGAP

;read and clear REPACC (the auto-repeat phase)
GETREP:
	LXI	H,REPACC
	MOV	A,M
	MVI	M,0H
	RET

;Z if this key repeats PREVKEY
ISREP:
	LXI	H,PREVKEY
	CMP	M
	RET
;advance one display position (row tracking)
L15F8:
	CALL	STEPPOS
	CALL	ROWDN

;TOROW / TOCOL -- move the cursor to a target position within the text.
;TOROW advances down to screen row D (stepping chars, counting wraps);
;TOCOL then advances along that row until CURCOL reaches GOALCOL (or the
;line ends).  The vertical-movement commands use them to hold the cursor
;near its goal column when changing lines.
TOROW:
	LDA	CURROW
	CMP	D
	RNC
	CALL	RGET
	RC
	CALL	COLWRAP
	JNC	L15F8
	DCX	H
	INX	B
	JMP	TOROW

;advance the cursor toward GOALCOL on the current line
TOCOL:
	LDA	GOALCOL
	INR	A
	MOV	D,A
	LDA	CURCOL
	CMP	D
	RNC
	CALL	RGET
	RC
	CALL	COLADV
	JC	L1649
;stop the column scan at CR / LF
L1626:
	CPI	LF
	JZ	L1649
	CPI	CR
	JZ	L1649
	CALL	COLADV
	JC	L1647
	CALL	STEPPOS
	LDA	CURCOL
	CMP	D
	JNC	L1649
	CALL	RGET
	RC
	JMP	L1626
;back up one and count it
L1647:
	DCX	H
	INX	B
;back up one and count it (entry)
L1649:
	DCX	H
	INX	B
	RET

;if A is LF, WINROW++ (account a line crossed going down)
ROWDN:
	CPI	LF
	RNZ

;WINROW += 1
INCWROW:
	PUSH	H
	LXI	H,WINROW
	INR	M
	POP	H
	RET

;if A is LF, WINROW-- (account a line crossed going up)
ROWUP:
	CPI	LF
	RNZ

;WINROW -= 1
DECWROW:
	PUSH	H
	LXI	H,WINROW
	DCR	M
	POP	H
	RET

;Redraw-flag helpers.  SETRDRW clears SCRNOK to force a full body
;repaint; DRWFLAG returns the AND of the three up-to-date flags
;(269D & CURLOK & SCRNOK) so REFRESH can tell at a glance whether
;anything needs drawing; REDRAWQ runs LAYOUT only when REDRAW is set.
DRWFLAG:
	LXI	H,L269D
	MOV	A,M
	DCX	H
	ANA	M
	DCX	H
	ANA	M
	RET

;LAYOUT only if REDRAW is set
REDRAWQ:
	LDA	REDRAW
	ORA	A
	RZ
	JMP	LAYOUT
;request a redraw, then re-lay-out
L1671:
	CALL	SETRDRW

;LAYOUT -- run MEASURE and, if the cursor line does not fit, scroll
;the window (adjusting WINROW) until it does, then clear REDRAW.  FATAL
;'FILE LINE LONGER THAN ENTIRE SCRN ???' if a single line is taller
;than the whole window.  REDRAWQ is the 'only if REDRAW set' wrapper.
LAYOUT:
	CALL	MEASURE
	JNC	L1722
	CALL	DECWROW
	JP	L16A9
;'FILE LINE LONGER THAN ENTIRE SCRN' error
L1680:
	CALL	ERRMSG
	DB	'FILE LINE LONGER THAN ENTIRE SCRN ???',0H
;decide whether the layout still fits
L16A9:
	LDA	SCRNOK
	LXI	H,LINTOP
	ANA	M
	JZ	L1671
	LDA	SAVROW
	LXI	H,TXTROWS
	SUB	M
	JC	L16C7
	JNZ	L1671
	LDA	GOALCOL
	ORA	A
	JNZ	L1671
;scroll up a line and re-lay-out
L16C7:
	CALL	FEEDNL0
	CALL	CLRCURL
	JMP	LAYOUT

;reset ROWTMP, then FEEDNL
FEEDNL0:
	XRA	A
	STA	ROWTMP

;FEEDNL -- scroll the screen by sending line feeds until the tracked row
;reaches LINTOP (the cursor line's target row).  Used by the scroll
;commands and LAYOUT to roll fresh lines onto the display.
FEEDNL:
	MVI	A,LF
	CALL	CONOUT
	LDA	ROWTMP
	ORA	A
	JZ	L16E8
	LXI	H,OLDROW
	DCR	M
	JP	L16E8
	INR	M
;feed newlines until the row reaches LINTOP
L16E8:
	LXI	H,LINTOP
	CMP	M
	JC	FEEDNL
	RET

;SCRLFIX -- reconcile WINROW after an edit left the cursor off-window:
;while WINROW is negative pull the view back (RPEEK / move up), then
;MEASURE until the cursor line fits.  Invoked by REFRESH when DSPADJ
;was set.
SCRLFIX:
	LXI	H,WINROW
	MOV	A,M
	ORA	A
	JP	L170D
	PUSH	H
	CALL	RPEEK
	POP	H
	JNC	L1705
	MVI	M,0H
	JMP	L170D
;scroll up by the overflow and retry
L1705:
	XRA	A
	SUB	M
	CALL	MOVEDN
	JMP	SCRLFIX
;re-measure; scroll until the cursor line fits
L170D:
	CALL	MEASURE
	JNC	L1722
	PUSH	PSW
	LDA	WINROW
	ORA	A
	JZ	L1680
	POP	PSW
	CALL	CURUP
	JMP	L170D
;clear REDRAW and return
L1722:
	LXI	H,REDRAW
	MVI	M,0H
	RET

;MEASURE -- walk the buffer around the cursor and compute where every-
;thing lands on screen, filling the layout-snapshot variables read by
;REFRESH and the scroll commands.  Driven by WINROW (the cursor line's
;row in the window) and MEASCUR (the cursor's row/column within its
;line).  It also bumps the PAGEOUT write-limit (L2745) up to the
;window top so visible text is never spilled to disk.  The layout-
;snapshot variables it fills (read by REFRESH and the scroll commands):
;  BOTROWS -- screen rows from the cursor line to the window bottom
;  WINBOT  -- buffer address of the last visible char (window bottom)
;  WINAFT  -- buffer address of the first after-cursor char shown
;  LINTOP  -- the cursor line's top screen row (scroll/feed target)
;  CURSPOS -- the cursor's measured screen position (col,row), to GOROW
;  MCROW   -- the measured cursor-line row; MCROWP keeps its previous
;             value so REFRESH can tell when it changed (-> reposition)
MEASURE:
	PUSH	B
	PUSH	D
	PUSH	H
	LHLD	CURROW
	PUSH	H
	XRA	A
	STA	LINTOP
	LDA	WINROW
	DCR	A
	CALL	SETROW
	INR	A
	JC	L1785
	LXI	H,0H
	SHLD	BOTROWS
	SHLD	CURROW
	LHLD	WINROW
	CALL	MEASCUR
	SHLD	CURSPOS
	MOV	A,D
	STA	LINTOP
	LHLD	CURROW
	SHLD	SAVROW
	LHLD	L2756
	XCHG
	LHLD	GAPBEG
	CALL	SUBHD
	INR	H
	SHLD	WRLIM
	CALL	SCANEOL
	XCHG
	LHLD	CURROW
	SHLD	MCROW
	XCHG
	CALL	MEASAFT
	SHLD	WINBOT
	CALL	AFTOFF
	SHLD	WINAFT
	LDA	MCROW
	CALL	SETROW
;restore CURROW and return
L1785:
	POP	H
	SHLD	CURROW
	JMP	POPRET

;scan forward to the end of the line (measuring)
SCANEOL:
	CALL	RGET0
;scan to the line end (measuring)
L178F:
	CALL	RGET
	RC
	CPI	LF
	JZ	L1649
	CALL	STEPPOS
	JMP	L178F

;MEASAFT / SCANEOL -- line measurement for layout.  SCANEOL scans
;forward to the next newline; MEASAFT measures the on-screen width of
;the line after the cursor (tab expansion + WID wrap), so MEASURE
;knows how many screen rows the cursor's line occupies and where the
;window bottom falls.
MEASAFT:
	CALL	ROWROOM
	JC	L17C9
	CALL	RGET
	RC
	CPI	LF
	CZ	INCBOT
	CPI	' '
	JC	L17C3
	PUSH	H
	LXI	H,CURCOL
	INR	M
	LDA	WID
	DCR	A
	CMP	M
	POP	H
	JNC	MEASAFT
	DCX	H
	MOV	A,M
	INX	H
;advance the column and continue
L17C3:
	CALL	STEPPOS
	JMP	MEASAFT
;measure the wrapped continuation
L17C9:
	CALL	RGET
	RC
	CALL	COLADV
	JC	L1649
	CPI	LF
	JZ	L17DE
	CALL	STEPPOS
	JMP	L17C9
;back up one column at the line end
L17DE:
	DCX	H
	INX	B
	CPI	LF
	RNZ

;BOTROWS += 1
INCBOT:
	PUSH	H
	LXI	H,BOTROWS
	INR	M
	POP	H
	RET

;compute the low scan bound for the cursor line
MEASLO:
	PUSH	D
	CALL	LINPOSB
	PUSH	PSW
	XCHG
	LHLD	GAPBEG
	CALL	SPANBC
	XCHG
	POP	PSW
	POP	D
	RET

;next byte of a BC-counted run ([HL]++); Z if BC=0
GETCNT:
	MOV	A,B
	ORA	C
	RZ
	MOV	A,M
	INX	H
	DCX	B
	RET

;CURROW := A-1, then ROWROOM
SETROW:
	DCR	A
	STA	CURROW
	ORA	A
	RM

;CY + overflow if no room for CURROW+2 rows in TXTROWS
ROWROOM:
	LDA	CURROW
	INR	A
	INR	A
	MOV	D,A
	LDA	TXTROWS
	SUB	D
	RNC
	CMA
	INR	A
	STC
	RET

;MEASCUR -- find where the cursor sits on screen.  Scans the text from
;the window's low bound up to the cursor, advancing a virtual column /
;row (STEPPOS, wrapping at WID and expanding tabs) so CURCOL/CURROW
;land on the cursor's screen cell; returns that (col,row) word.  MEASURE
;uses it to place the window and the cursor.
MEASCUR:
	CALL	MEASLO
	MVI	A,'{'
	CC	STEP2
	MVI	D,0H
;measure forward to the cursor's line start
L1820:
	CALL	GETCNT
	JZ	MEASEND
	CALL	STEPPOS
	CPI	LF
	JNZ	L1820
	LDA	CURROW
	MOV	D,A
;measure the cursor's column on its line
L1832:
	MOV	A,B
	ORA	C
	JZ	MEASEND
	MOV	A,M
	INX	H
	DCX	B
	CPI	' '
	JC	L1850
	PUSH	H
	LXI	H,CURCOL
	INR	M
	LDA	WID
	DCR	A
	CMP	M
	POP	H
	JNC	L1832
	DCX	H
	MOV	A,M
	INX	H
;advance the measured column
L1850:
	CALL	STEPPOS
	JMP	L1832

;finish measuring the cursor's column / row
MEASEND:
	CALL	RPEEK
	LHLD	CURROW
	RC

;advance the column (COLADV), wrapping to the next row
COLWRAP:
	CALL	COLADV
	RNC
	PUSH	H
	LHLD	CURROW
	INR	L
	MVI	H,2H
	SHLD	CURROW
	POP	H
	STC
	RET

;RGET0 / RGET / RPEEK -- the right-hand (after-cursor) text scan, the
;mirror of PEEKL on the left.  RGET0 sets HL to the first char past
;the gap (GAPEND) and BC to the count up to TXTEND.  RGET returns the
;next char and, when BC is exhausted, pages more input in (1C0B) and
;recomputes the count; carry marks true end-of-text.  RPEEK does a
;fresh RGET0+RGET; RPEEKX additionally drops the caller's return on
;EOF to abort the edit command (as 0C14 does for PEEKL).
RGET0:
	CALL	AFTLEN
	CALL	LDHLI
	RET

;RPEEK; on EOF drop caller's return (abort the edit command)
RPEEKX:
	CALL	RPEEK
	RNC
	INX	SP
	INX	SP
	RET

;RGET0 then RGET: fresh read of the char right of the cursor
RPEEK:
	CALL	RGET0

;next char to the right [HL++], BC--; pages in at end; CY at EOF
RGET:
	MOV	A,B
	ORA	C
	JNZ	L1895
	CALL	AFTOFF
	PUSH	H
	CALL	NEEDIN
	POP	H
	PUSH	PSW
	CALL	GETKEY
	CALL	RECOUNT
	POP	PSW
	RC
;return the next after-cursor char
L1895:
	MOV	A,M
	DCX	B
	INX	H
	RET

;HL = the GAPEND-relative offset of HL
AFTOFF:
	PUSH	D
	XCHG
	LHLD	GAPEND
	CALL	SUBDH
	POP	D
	RET

;recompute the after-cursor byte count after a refill
RECOUNT:
	PUSH	D
	XCHG
	CALL	AFTLEN
	CALL	LDHLI
	DAD	D
	MOV	A,C
	SUB	E
	MOV	C,A
	MOV	A,B
	SBB	D
	MOV	B,A
	POP	D
	RET

;WAITKEY -- return the next keystroke, calling REFRESH to repaint the
;screen while no key is available (POLLKEY is the non-blocking probe).
WAITKEY:
	CALL	POLLKEY
	RNC
	CALL	REFRESH
	JMP	WAITKEY

;non-blocking key poll (CY if none)
POLLKEY:
	PUSH	B
	PUSH	D
	PUSH	H
;poll: drain the keyboard while idle
L18C1:
	LDA	SCRGATE
	ORA	A
	JNZ	L18DD
	CALL	SCRINIT
	JC	POPRET
	MVI	D,0C9H
;timed key-poll countdown
L18D0:
	DCR	D
	JZ	L18C1
	CALL	GETKEY
	JZ	L18D0
	CALL	SCRINIT
;fetch a buffered key
L18DD:
	CNC	GETBUF
	JMP	POPRET

;SCRINIT -- when auto-config is enabled (the L2749 gate is 0), read the
;byte at absolute address F7FFH and, if it differs from the cached
;TERMID, reconfigure: bit 0 picks 80- vs 40-column (WID), bit 1
;picks 24- vs 12-row (HITE; TXTROWS=HITE-2), set EREOL, clear the
;screen, and cache the byte in TERMID.
;F7FFH is a MEMORY location (LDA, never written by WM), above the
;WM.COM image up in the CP/M system / high-RAM area, so it is supplied
;by the host -- most likely a memory-mapped video/terminal config
;register, or a byte planted by the BIOS/installer, on the particular
;system this copy was set up for.  WM issues no IN/OUT at all, so this
;(with the FFFD RAM-presence probe run at startup) is the only fixed
;absolute address it touches outside its own image.  L2749 is derived
;at startup from a config byte (01BD), that FFFD probe, and the CP/M
;IOBYTE (0003H); ordinary serial-terminal systems leave it nonzero,
;skipping auto-config and using the install-patched HITE/WID.
SCRINIT:
	LDA	SCRGATE
	ORA	A
	RNZ
	LDA	0F7FFH
	LXI	H,TERMID
	CMP	M
	RZ
	LDA	SCRGATE
	ORA	A
	RNZ
	CALL	SETRDRW
	CALL	CLS
	LXI	H,TABHIST
	SHLD	TABPTR

;set WID/HITE (and EREOL=CTL-U) from the IMSAI VIO board (F7FFH bit0 = 80/40 cols)
SCRGEOM:
	LDA	SCRGATE
	ORA	A
	RNZ
	LDA	0F7FFH
	PUSH	PSW
	RAR
	PUSH	PSW
	MVI	A,50H
	JNC	L1913
	MVI	A,28H
;store WID; pick the row count
L1913:
	STA	WID
	POP	PSW
	RAR
	MVI	A,18H
	JNC	L191F
	MVI	A,0CH
;store HITE / TXTROWS; set EREOL
L191F:
	STA	HITE
	SUI	2H
	STA	TXTROWS
	MVI	A,15H
	STA	EREOL
	POP	PSW
	STA	TERMID
	STC
	RET
L1932:
	DB	0H,57H,4DH,20H,20H,20H,20H,20H,20H,48H,4CH,50H,0H,0H,0H,0H	;.WM      HLP....
	DB	0H,0H,0H,0H,0H,0H,0H,0H,0H,0H,0H,0H,0H,0H,0H,0H	;................
	DB	0H,0H	;..

;^J
KEYJ:
	CALL	CLS
	CALL	SETRDRW
	LXI	H,L1932
	LXI	D,AUXFCB
	LXI	B,21H
	CALL	MEMCPY
	LXI	D,AUXFCB
	CALL	OPENF
	JNZ	L19A2
	MVI	A,1H
	STA	AUXFCB
	LXI	D,AUXFCB
	CALL	OPENF
	JNZ	L19A2
	CALL	ERRMSG
	DB	'WM.HLP NOT FOUND ON DEFAULT OR A:',0H
;help: read & display the next HLP record
L19A2:
	LXI	D,AUXFCB
	LXI	H,SECBUF
	CALL	RDNEXT
	JC	L19DE
	LXI	D,AUXFCB
	LXI	H,SECBUF
	CALL	CLNSEC
	LXI	H,SECBUF
;help display loop (stop at 11H = page break)
L19BA:
	PUSH	PSW
	MOV	A,M
	INX	H
	CPI	11H
	JZ	L19CD
	CALL	CONOUT
;help: next char
L19C5:
	POP	PSW
	DCR	A
	JNZ	L19BA
	JMP	L19A2
;help page break: wait for a key
L19CD:
	CALL	WAITKEY
	CPI	LF
	JNZ	L19DD
	PUSH	H
	CALL	CLS
	POP	H
	JMP	L19C5
;help done
L19DD:
	POP	PSW
;return
L19DE:
	RET

;YANKF / WRITEF -- the Y and W commands move blocks between the edit
;buffer and a separate named file (GETFCB parses [d:]name.typ from the
;command line into AUXFCB).  YANKF (Y) opens the file and reads it
;record by record into SECBUF, cleaning each (CLNSEC) and splicing it
;in at the cursor (INSBLK) -- 'FILE NOT FOUND' if it can't be opened.
;WRITEF (W) walks CMDCNT lines from the cursor (GOLINE), writing full
;128-byte records with WRBLK, scrolling the window with SCRLST as it
;goes, then flushes the final partial sector (STAGSEC) and closes.
YANKF:
	LXI	D,AUXFCB
	CALL	GETFCB
	CALL	OPENF
	JNZ	L19FD
	CALL	ERRMSG
	DB	'FILE NOT FOUND',0H
;Y read loop: read a record, insert it
L19FD:
	CALL	POLLBRK
	LXI	D,AUXFCB
	LXI	H,SECBUF
	CALL	RDNEXT
	JC	L1A1D
	CALL	CLNSEC
	PUSH	PSW
	MVI	B,0H
	MOV	C,A
	LXI	D,SECBUF
	CALL	INSBLK
	POP	PSW
	JC	L19FD
;advance the count and return
L1A1D:
	JMP	CNTDEC

;'W': write CMDCNT lines from the cursor to a named file
WRITEF:
	CALL	CNTTST
	JZ	L051D
	LXI	D,L26F6
	XRA	A
	STAX	D
	INX	D
	INX	D
	CALL	GETFCB
	LXI	D,0H
;W: copy out one line's records
L1A33:
	LXI	H,GAPEND
	CALL	HOLEUP
	CALL	LDHLI
	CALL	SUBHD
	XCHG
	CALL	GOLINE
;W: write each full 128-byte record
L1A43:
	LHLD	L2756
	XCHG
	PUSH	H
	LXI	B,81H
	DAD	B
	CALL	CMP16
	DCX	H
	XTHL
	JC	L1A5E
	LXI	D,AUXFCB
	CALL	WRBLK
	POP	D
	JMP	L1A43
;W: handle the partial tail, scroll on
L1A5E:
	CALL	SUBDH
	POP	B
	XCHG
	CALL	CNTTST
	JZ	L1A74
	PUSH	H
	LHLD	L2756
	CALL	SCRLST
	POP	H
	JNC	L1A33
;W: write the final partial record and close
L1A74:
	MOV	A,E
	CALL	STAGSEC
	LXI	D,AUXFCB
	CALL	WRRECA
	CALL	CLOSEF
	LHLD	L2756
	JMP	PUTCUR

;SCRLST -- advance the editing window by one step and keep the cursor
;placed: poll for ^C, move the cursor to HL (PUTCUR), and -- if the
;CMDCNT step counter is not yet exhausted -- page the window in the
;current direction via PAGEDIR (REWIND backward, FILLBUF forward).
;This is what lets a whole-file search (FINDA/SUBSA) or a block write
;(WRITEF) sweep past the in-RAM window into the rest of the file.
SCRLST:
	CALL	POLLBRK
	CALL	PUTCUR

;page one step in the scroll direction (count-limited)
PAGESTP:
	CALL	CNTTST
	RZ

;PAGEDIR -- bring more text into the window in the current scroll
;direction: REWIND (re-read text previously spilled to OUTFCB) when
;DIRFLG is backward, else FILLBUF (read more input) when forward.
;SCRLST calls it after repositioning so a scroll or whole-file search
;can run past the buffered window.
PAGEDIR:
	CALL	POLLBRK
	LDA	DIRFLG
	ORA	A
	JM	REWIND
	JMP	FILLBUF

;MKROOM -- free space in the text buffer when the gap is exhausted
;(MKGAP calls it): depending on DIRFLG it SPILLs the top edge to
;OUTFCB and/or SPILLBs the bottom edge to the input side, returning NC
;once room exists.  PAGEWIN
;is the search-time counterpart -- it pages the window in the DIRFLG
;direction while PGNEED reports the active edge (TXTBEG backward,
;GAPEND forward) is still within PGMARGN (PGMARGN*256 bytes, read as
;the word at L272F) of the buffer end.
MKROOM:
	LDA	DIRFLG
	ORA	A
	STC
	CM	SPILLB
	RNC
	CALL	SPILL
	RNC
	JMP	SPILLB

;PAGEWIN / PGNEED -- keep enough text buffered around the cursor for a
;search.  PGNEED returns carry while the active edge (TXTBEG scanning
;back, GAPEND scanning forward) is still within PGMARGN*256 bytes of the
;buffer end; PAGEWIN then PAGEDIRs one increment at a time until the
;margin is met or the input runs out.
PAGEWIN:
	CALL	PGNEED
	RC
	CALL	PAGEDIR
	RC
	CALL	PGNEED
	CNC	PAGEDIR
	ORA	A
	RET

;CY if the active edge is within PGMARGN of the buffer end
PGNEED:
	PUSH	B
	PUSH	D
	PUSH	H
	LDA	DIRFLG
	ORA	A
	LXI	D,TXTBEG
	JM	L1ACE
	LXI	D,GAPEND
;compute the active edge minus the margin
L1ACE:
	LHLD	L272F
	XCHG
	CALL	PRSPAN
	MOV	H,B
	MOV	L,C
	CALL	CMP16
	JMP	POPRET

;SPILL -- write-behind a whole batch of text sectors to OUTFCB at once,
;freeing several KB at the bottom of the buffer rather than one 128-byte
;record per call.  PAGEOUTs the first sector, then loops PAGEOUTing more
;(the batch size scaled from PGSCAL2 / IOBATCH).  Stops early with carry
;when PAGEOUT can write no further (the gap / still-visible-text limit,
;CKWRLIM).  MKROOM calls SPILL when the gap runs dry.
SPILL:
	PUSH	B
	PUSH	D
	PUSH	H
	CALL	PAGEOUT
	JC	POPRET
	LXI	H,L275F
	INR	M
	MOV	B,M
	LXI	H,PGSCAL2
	XRA	A
;sum the spill batch step
L1AEF:
	ADD	M
	DCR	B
	JNZ	L1AEF
	DCR	A
	ORI	7H
	MOV	C,A
	LDA	IOBATCH
	DCR	A
	MOV	B,A
;spill batch loop (PAGEOUT each)
L1AFD:
	CALL	PAGEOUT
	DCR	B
	JZ	L1B08
	DCR	C
	JNZ	L1AFD
;spill done
L1B08:
	ORA	A
	JMP	POPRET

;WordMaster edits files larger than RAM by keeping only a WINDOW of
;the file in memory; the rest lives on disk.  The window is the gap
;buffer (TXTBEG..GAPBEG [gap] GAPEND..TXTEND, inside TXTBUF..BUFEND).
;Two disk sides feed it:
;  * input  -- the source file (FCB 005C; flag 005B) and the backup
;              file (BAKFCB; flag BAKRDY) are read forward into the
;              TXTEND side as the cursor advances (FILLBUF).
;  * output -- text that scrolls off the TXTBEG side is written
;              forward to OUTFCB (PAGEOUT/SPILL).  Because OUTFCB is
;              addressed by absolute record number (SETREC), scrolling
;              back up can re-read it (REWIND).
;All transfers are 128-byte records via the random-record engine
;(SETREC), which re-derives the extent+CR from FCB+22/23 each call so
;the files can be seeked.  DIRFLG picks the direction (PAGEDIR).

;PAGEOUT -- spill one 128-byte sector at TXTBEG to OUTFCB and bump
;TXTBEG by 128, freeing RAM at the bottom.  L1D73 guards so the gap is
;never written; the OUTREC/26CD compare skips rewriting a record that
;REWIND had pulled back in.
PAGEOUT:
	LHLD	TXTBEG
	CALL	CKWRLIM
	RC
	PUSH	H
	LHLD	L26CD
	XCHG
	LHLD	OUTREC
	CALL	CMP16
	POP	H
	LXI	D,OUTFCB
	JNC	L1B2B
	CALL	RECINC
	JMP	L1B38
;write a fresh output record; bump OUTREC
L1B2B:
	CALL	WRRECP
	XCHG
	LHLD	OUTREC
	INX	H
	SHLD	OUTREC
	XCHG
	INR	B
;advance TXTBEG past the spilled sector
L1B38:
	LXI	D,80H
	DAD	D
	SHLD	TXTBEG
	RET

;FLUSHTX -- collapse the gap (PUTHOLE to BUFEND) and PAGEOUT every
;remaining text sector to OUTFCB.  Used by SAVCLO when finishing a file.
FLUSHTX:
	PUSH	B
	PUSH	D
	PUSH	H
	LXI	H,81H
	SHLD	WRLIM
	LXI	H,BUFEND
	CALL	PUTHOLE
	LHLD	TXTEND
	CALL	PUTCUR
;flush loop: PAGEOUT until done
L1B55:
	CALL	PAGEOUT
	JNC	L1B55
	JMP	POPRET

;SPILLB -- evict a whole batch of bottom (TXTEND-side) sectors via
;PAGEBOT; the mirror of SPILL.  It pushes several KB of after-cursor
;text back to the input side at once, so a backward scroll (or a gap
;that needs room) frees RAM in one go rather than a sector at a time.
SPILLB:
	PUSH	B
	PUSH	D
	PUSH	H
	CALL	PAGEBOT
	JC	POPRET
	LDA	IOBATCH
	MOV	B,A
	DCR	B
	ADD	A
	MOV	C,A
	DCR	C
;evict-batch loop (PAGEBOT each)
L1B6F:
	CALL	PAGEBOT
	DCR	B
	JZ	L1B7A
	DCR	C
	JNZ	L1B6F
;read-ahead done
L1B7A:
	ORA	A
	JMP	POPRET

;PAGEBOT -- evict the window's bottom (TXTEND-side) sector back to the
;input side; the mirror of PAGEOUT.  If the sector still aligns with
;the original it is just un-read (rewind the source); otherwise it is
;written to WMBACKUP$$$ -- the SRCREC/BAKREC marks decide which.  Then
;TXTEND -= 128.  At EOF the final short sector is staged (STAGSEC).
PAGEBOT:
	LHLD	TXTEND
	CALL	INRDY
	JNZ	L1B96
	LDA	L26F5
	MOV	D,A
	CALL	SUBHA
	PUSH	H
	MOV	A,D
	CALL	STAGSEC
	JMP	L1B9B
;PAGEBOT: step back one sector at TXTEND
L1B96:
	LXI	D,0FF80H
	DAD	D
	PUSH	H
;check the read limit
L1B9B:
	XTHL
	CALL	CKRDLIM
	XTHL
	JNC	L1BA5
	POP	H
	RET
;read from the source file if its record is due
L1BA5:
	PUSH	H
	LHLD	SRCREC
	XCHG
	CALL	RECBASE
	CALL	CMP16
	POP	H
	JNC	L1BBD
	LXI	D,5CH
	CALL	RECDEC
	JMP	L1BE2
;else read / recycle from the backup file
L1BBD:
	PUSH	H
	LHLD	BAKREC
	XCHG
	CALL	RECBASE
	CALL	CMP16
	POP	H
	LXI	D,BAKFCB
	JNC	L1BD5
	CALL	RECINC
	JMP	L1BE2
;write back a backup record; step BAKREC
L1BD5:
	CALL	WRRECP
	PUSH	H
	LHLD	BAKREC
	DCX	H
	SHLD	BAKREC
	POP	H
	INR	B
;store the new TXTEND; note input remaining
L1BE2:
	CALL	INRDY
	ORA	A
	POP	H
	SHLD	TXTEND
	RET

;STAGSEC -- copy a short final record out of the text buffer into
;SECBUF and pad the tail with 1AH (^Z / CP/M EOF), so a partial line
;can be written as a full 128-byte sector.  A = number of valid bytes.
STAGSEC:
	PUSH	B
	PUSH	D
	LXI	D,SECBUF
	PUSH	D
	MOV	B,A
	MVI	C,82H
	INR	B
	DCX	H
	DCX	D
;copy the partial sector into SECBUF
L1BF7:
	MOV	A,M
	STAX	D
	INX	H
	INX	D
	DCR	C
	DCR	B
	JNZ	L1BF7
;pad the rest of SECBUF with ^Z
L1C00:
	MVI	A,EOF
	STAX	D
	INX	D
	DCR	C
	JNZ	L1C00
	JMP	POPRET

;page input in if the forward gap is short
NEEDIN:
	CALL	INRDY
	RZ
	PUSH	B
	PUSH	D
	PUSH	H
	CALL	BUFSUM
	LXI	H,80H
	CALL	CMP16
	XCHG
	LHLD	BUFHI
	JNC	L1C29
	CALL	SPILL
	JC	L1D1A
	XCHG
;reserve free space, then fill
L1C29:
	XCHG
	LXI	H,BUFEND
	CALL	FREEREC
	JMP	L1C5C

;fill the buffer from input, capped at 7800H
FILLBF2:
	PUSH	B
	PUSH	D
	PUSH	H
	LXI	H,BUFEND
	LXI	D,7800H
	CALL	BUFFREE
	CALL	INRDY
	JZ	L1C73
	MOV	A,C
	ORA	A
	JNZ	L1C5C
	JMP	POPRET

;FILLBUF -- top the in-RAM window up from the input file(s).  Reserves
;free space (RESVBUF, up to BUFHI), then reads records (RDIN) onto the
;TXTEND side, cleaning each (CLNSEC), until the reserve is filled or the
;input is exhausted (INRDY).  Run at startup once the file is open and
;whenever forward motion needs more text than is buffered.
FILLBUF:
	PUSH	B
	PUSH	D
	PUSH	H
	CALL	INRDY
	JZ	L1C73
	LXI	H,BUFEND
	CALL	RESVBF0
;fill from TXTEND
L1C5C:
	LHLD	TXTEND
;fill loop: read & clean one input record
L1C5F:
	CALL	RDIN
	CNC	CLNSEC
	JC	L1C6B
	STA	L26F5
;store TXTEND; loop for the next record
L1C6B:
	SHLD	TXTEND
	DCR	C
	JNZ	L1C5F
	ORA	A
;return
L1C73:
	JMP	POPRET

;RDIN -- read the next input record into [HL].  Prefers the backup
;file (BAKFCB) while BAKRDY is set, else the source file (005C) while
;its 005B flag is set; each flag is cleared at that file's EOF.
RDIN:
	CALL	POLLBRK
	LXI	D,BAKRDY
	LDAX	D
	INX	D
	ORA	A
	STC
	CNZ	RDPREV
	RNC
	LXI	D,5BH
	LDAX	D
	INX	D
	ORA	A
	STC
	CNZ	RDNEXT
	RET

;CLNSEC -- post-process a freshly read 80H-byte input sector at HL:
;mask off bit 7 of each byte (clear parity / WordStar soft markers)
;and stop at the first 1AH (^Z), returning the live byte count in A.
CLNSEC:
	MVI	B,80H
;strip-parity loop; stop at ^Z
L1C91:
	MOV	A,M
	ANI	7FH
	MOV	M,A
	CPI	EOF
	JZ	L1CA3
	INX	H
	DCR	B
	JNZ	L1C91
	STC
	MVI	A,80H
	RET
;input EOF: return the byte count
L1CA3:
	CALL	IOEOF
	MVI	A,80H
	SUB	B
	RET

;INRDY -- returns NZ while any input data is still unread: ORs the
;source-has-data flag (005B) with the backup-has-data flag (BAKRDY).
INRDY:
	PUSH	H
	LDA	5BH
	LXI	H,BAKRDY
	ORA	M
	STC
	POP	H
	RET

;NZ if more input remains in the current direction
MOREIN:
	LDA	DIRFLG
	ORA	A
	LDA	L26AA
	CP	INRDY
	ORA	A
	RET

;REWIND -- when scrolling back toward the start of the file, re-read
;the sectors previously spilled to OUTFCB (by random record, stepping
;backward) and prepend them at TXTBEG.  Enabled only when 26AA marks
;that text has actually been written out.
REWIND:
	PUSH	B
	PUSH	D
	PUSH	H
	LDA	L26AA
	ORA	A
	STC
	JZ	L1CF0
	LXI	D,SPILLB
	LXI	H,TXTBEG
	CALL	RESVBUF
	LHLD	TXTBEG
;rewind loop: re-read one output record backward
L1CD8:
	CALL	POLLBRK
	LXI	D,0FF80H
	DAD	D
	LXI	D,OUTFCB
	CALL	RDPREV
	JC	L1CEF
	SHLD	TXTBEG
	DCR	C
	JNZ	L1CD8
;clear carry
L1CEF:
	ORA	A
;return
L1CF0:
	JMP	POPRET

;reserve buffer space (SPILL variant)
RESVBF0:
	LXI	D,SPILL

;reserve free buffer space up to BUFHI
RESVBUF:
	PUSH	H
	LHLD	BUFHI
	PUSH	D
	CALL	BUFSUM
	CALL	CMP16
	POP	H
	CC	DISPKEY
	LHLD	BUFLO
	DAD	H
	INR	H
	INR	H
	XCHG
	POP	H

;compute how many records of free space remain
FREEREC:
	CALL	BUFFREE
	CPI	BS
	JC	L1D18
	SUI	4H
	MOV	C,A
;free-record count nonzero?
L1D18:
	ORA	A
	RNZ
;'MEM SHORTAGE, TRY CLEARING QBUF' error
L1D1A:
	CALL	ERRMSG
	DB	'MEM SHORTAGE, TRY CLEARING QBUF',0H

;BUFFREE / FREEREC / RESVBUF -- free-space accounting.  BUFFREE collapses
;the gap (PUTHOLE), BUFSUMs the bytes in use and subtracts from the
;buffer size (clamped) to get the free bytes; FREEREC converts that to a
;capped record count; RESVBUF grows the reserved region toward BUFHI.
;The paging code sizes read-ahead from these and raises 'MEM SHORTAGE'
;when nothing can be freed.
BUFFREE:
	CALL	PUTHOLE
	PUSH	D
	CALL	BUFSUM
	POP	H
	CALL	SUBCLP2
	XCHG
	DAD	H
;guard spin (carry)
L1D4A:
	JC	L1D4A
	XCHG
	MOV	A,D
	MOV	C,D
	RET

;SAVCLO -- finalise the output file: FILLBUF/FLUSHTX all remaining
;text out to OUTFCB, write the last partial sector (STAGSEC + WRRECP),
;then CLOSEF.  (The .BAK rename happens later in the file-finish path.)
SAVCLO:
	CALL	FILLBF2
;save loop: flush all text, refill, repeat
L1D54:
	CALL	FLUSHTX
	CALL	FILLBF2
	JNC	L1D54
	LXI	H,TXTBEG
	CALL	PRSPAN
	CALL	LDHLI
	MOV	A,C
	CALL	STAGSEC
	LXI	D,OUTFCB
	CALL	WRRECP
	JMP	CLOSEF

;CY if GAPBEG is below the PAGEOUT write limit (L2745)
CKWRLIM:
	PUSH	H
	LHLD	WRLIM
	XCHG
	LHLD	GAPBEG
	CALL	SUBHD
	XCHG
	POP	H
	JMP	CMP16

;compare GAPEND against the read limit (L2747)
CKRDLIM:
	PUSH	H
	LHLD	RDLIM
	XCHG
	LHLD	GAPEND
	DAD	D
	POP	D
	CALL	CMP16
	XCHG
	RET

;UPDMARK only when HL points at GAPBEG
MARKGB:
	PUSH	D
	LXI	D,GAPBEG
	CALL	CMP16
	POP	D
	RNZ

;UPDMARK -- after the gap moves, recompute the file-record marks that
;say which records are currently in RAM: OUTREC (the TXTBEG / output-
;write side) and SRCREC / BAKREC (the GAPEND / input-read side), via
;PTRREC + RECBASE.  PAGEOUT, PAGEBOT and SETREC consult these to decide
;when a real disk transfer is needed versus when the data is buffered.
UPDMARK:
	PUSH	B
	PUSH	D
	PUSH	H
	PUSH	PSW
	LXI	H,TXTBEG
	CALL	PTRREC
	LHLD	L26CD
	DAD	D
	XCHG
	LHLD	OUTREC
	CALL	CMP16
	XCHG
	JNC	L1DB7
	SHLD	OUTREC
;update the GAPEND-side record marks
L1DB7:
	LXI	H,GAPEND
	CALL	PTRREC
	CALL	RECBASE
	CALL	SUBHD
	XCHG
	LHLD	SRCREC
	CALL	CMP16
	XCHG
	JC	L1DD1
	SHLD	SRCREC
;lower the BAKREC mark if needed
L1DD1:
	XCHG
	LHLD	BAKREC
	CALL	CMP16
	XCHG
	JC	L1DDF
	SHLD	BAKREC
;restore and return
L1DDF:
	POP	PSW
	JMP	POPRET

;compute the disk record base for the buffer
RECBASE:
	PUSH	D
	LHLD	L26F3
	XCHG
	LHLD	7EH
	CALL	SUBHD
	LXI	D,7FFFH
	DAD	D
	POP	D
	RET

;record number for the pointer pair at HL
PTRREC:
	CALL	PRSPAN
	MOV	H,B
	MOV	L,C
	DAD	H
	MOV	E,H
	MVI	D,0H
	JNC	L1E01
	INR	D
;return
L1E01:
	RET
	PUSH	B
	PUSH	D
	PUSH	H

;Gap-slide primitives behind PUTCUR / PUTHOLE.  L1E05 moves the gap
;toward higher addresses (cursor right) by copying after-gap text down
;over the gap (MEMCPY); L1E28 moves it toward lower addresses (cursor
;left) by copying before-gap text up (MEMCPYR).  Each then rewrites the
;affected boundary pointers so GAPBEG/GAPEND straddle the new position.
GAPRT:
	XCHG
	PUSH	H
	CALL	LDHLI
	XCHG
	CALL	SPANBC
	POP	H
	PUSH	H
	CALL	LDPAIR2
	CALL	MEMCPY
	XTHL
	DCX	H
	DCX	H
	MOV	M,E
	INX	H
	MOV	M,D
	INX	H
	POP	D
	MOV	M,E
	INX	H
	MOV	M,D
	ORA	A
	JMP	POPRET
	PUSH	B
	PUSH	D
	PUSH	H

;slide the gap toward lower addresses (cursor left)
GAPLF:
	XCHG
	INX	H
	INX	H
	PUSH	H
	CALL	LDHLI
	CALL	SPANBC
	XTHL
	INX	H
	INX	H
	MOV	E,M
	INX	H
	MOV	D,M
	XTHL
	CALL	MEMCPYR
	XTHL
	MOV	M,D
	DCX	H
	MOV	M,E
	POP	D
	DCX	H
	MOV	M,D
	DCX	H
	MOV	M,E
	ORA	A
	JMP	POPRET

;PUTHOLE -- move the gap so it begins at address DE.  Validated to lie
;within the buffer-pointer set (QBEG..L2744); shifts the affected
;boundary pointers and slides text across the gap.  FATAL 'PUTHOLE
;ERR' if DE is out of range.
PUTHOLE:
	PUSH	B
	PUSH	D
	PUSH	H

;move the gap to address DE (PUTHOLE body, no register save)
MOVGAP:
	XCHG
	LXI	H,QBEG
	CALL	CMP16
	CC	PUTHERR
	LXI	H,L2744
	CALL	CMP16
	CNC	PUTHERR
	LXI	H,QBEG
;slide regions up until the gap reaches the target
L1E62:
	INX	H
	CALL	CMP16
	DCX	H
	JC	L1E73
	CALL	HOLEUP
	CALL	NEXTPR
	JMP	L1E62
;fix up the pointers past the gap
L1E73:
	LXI	H,TXTEND
;pointer fix-up loop
L1E76:
	CALL	CMP16
	JNC	POPRET
	CALL	HOLEDN
	DCX	H
	DCX	H
	DCX	H
	DCX	H
	JMP	L1E76

;'PUTHOLE ERR' fatal stub
PUTHERR:
	CALL	FATAL
	DB	'PUTHOLE ERR',0H

;Buffer pointer-array mechanics.  The buffer is described by a row of
;(base,limit) pointer pairs (BUFBEG, QBEG/QEND, ..., GAPBEG/GAPEND):
;PRSPAN returns one pair's span, NEXTPR steps to the next, AFTLEN gives
;the after-cursor length, and BUFSUM sums every span to get the total
;bytes in use.  HOLEUP / HOLEDN slide a whole region up / down and
;rewrite its pointer -- the moves PUTHOLE chains to relocate the gap.
BUFSUM:
	PUSH	B
	PUSH	H
	LXI	D,0H
	LXI	H,BUFBEG
;sum-spans loop (accumulate each region's span)
L1E9D:
	CALL	PRSPAN
	XCHG
	DAD	B
	XCHG
	CALL	NEXTPR
	JNC	L1E9D
	POP	H
	POP	B
	RET

;advance HL to the next pointer pair; CY past the array end
NEXTPR:
	PUSH	D
	INX	H
	INX	H
	INX	H
	INX	H
	LXI	D,L2742
	CALL	CMP16
	POP	D
	RET

;HOLEUP starting at the L2737 region pointer
HOLEQ:
	LXI	H,L2737

;slide one region up (MEMCPY) to grow the gap (PUTHOLE)
HOLEUP:
	PUSH	B
	PUSH	D
	PUSH	H
	CALL	PRSPAN
	CALL	LDPAIR2
	XTHL
	MOV	M,E
	INX	H
	MOV	M,D
	DCX	H
	XTHL
	CALL	MEMCPY
	POP	H
	PUSH	H
	INX	H
	INX	H
	MOV	M,E
	INX	H
	MOV	M,D
	JMP	POPRET

;slide one region down (MEMCPYR) to grow the gap (PUTHOLE)
HOLEDN:
	PUSH	B
	PUSH	D
	PUSH	H
	PUSH	H
	DCX	H
	DCX	H
	CALL	PRSPAN
	POP	H
	PUSH	H
	CALL	LDPAIR
	XCHG
	XTHL
	INX	H
	MOV	M,D
	DCX	H
	MOV	M,E
	XTHL
	CALL	MEMCPYR
	POP	H
	DCX	H
	MOV	M,D
	DCX	H
	MOV	M,E
	JMP	POPRET

;BC := after-cursor text length (GAPEND..TXTEND); HL=&GAPEND
AFTLEN:
	LXI	H,GAPEND

;BC := span (next-ptr - this-ptr) of the pointer pair at HL
PRSPAN:
	PUSH	D
	PUSH	H
	CALL	LDPAIR
	CALL	SPANBC
	POP	H
	POP	D
	RET

;copy the 'BAK' extension to the FCB type at DE
CPYBAK:
	LXI	H,BAKEXT

;copy a 3-byte file type from [HL] to [DE]
CPYTYP:
	LXI	B,3H

;copy BC bytes [HL]->[DE] forward (no-op advance if HL==DE)
MEMCPY:
	CALL	CKCOPY
	CALL	CMP16
	JNZ	L1F1C
	DAD	B
	XCHG
	DAD	B
	LXI	B,0H
	RET
;set up the forward-copy counters
L1F1C:
	INR	B
	INR	C
	JMP	L1F25
;forward copy loop
L1F21:
	MOV	A,M
	STAX	D
	INX	H
	INX	D
;forward copy loop counter
L1F25:
	DCR	C
	JNZ	L1F21
	DCR	B
	JNZ	L1F21
	RET

;copy BC bytes [HL]->[DE] backward (for overlapping up-moves)
MEMCPYR:
	CALL	CKCOPY
	CALL	CMP16
	JNZ	L1F41
	CALL	NEGBC
	DAD	B
	XCHG
	DAD	B
	LXI	B,0H
	RET
;set up the backward-copy counters
L1F41:
	INR	B
	INR	C
	JMP	L1F4A
;backward copy loop
L1F46:
	DCX	H
	DCX	D
	MOV	A,M
	STAX	D
;backward copy loop counter
L1F4A:
	DCR	C
	JNZ	L1F46
	DCR	B
	JNZ	L1F46
	RET

;the 'BAK' file-type string (for the .BAK rename)
BAKEXT:
	DB	42H,41H,4BH	;BAK

;copy-length sanity check ('COPY ERR' if absurd)
CKCOPY:
	MOV	A,B
	ORI	17H
	INR	A
	RNZ
	CALL	ERRMSG
	DB	'COPY ERR',0H

;HL := -HL
NEGHL:
	PUSH	PSW
	XRA	A
	SUB	L
	MOV	L,A
	MVI	A,0H
	SBB	H
	MOV	H,A
	POP	PSW
	RET

;BC := -BC
NEGBC:
	PUSH	PSW
	XRA	A
	SUB	C
	MOV	C,A
	MVI	A,0H
	SBB	B
	MOV	B,A
	POP	PSW
	RET

;HL := DE - HL
SUBDH:
	XCHG

;HL := HL - DE
SUBHD:
	PUSH	D
	XCHG
	CALL	NEGHL
	XCHG
	DAD	D
	POP	D
	RET

;BC := HL - DE (HL kept; Z if zero)
SPANBC:
	PUSH	H
	CALL	SUBHD
	MOV	B,H
	MOV	C,L
	POP	H
	MOV	A,B
	ORA	C
	RET

;LDPAIR starting two bytes back (pair ending at HL)
LDPAIR2:
	DCX	H
	DCX	H

;DE := word@HL, then HL := word@HL+2 (load a base/limit pair)
LDPAIR:
	MOV	E,M
	INX	H
	MOV	D,M
	INX	H

;LDHLI -- HL <- the 16-bit word pointed to by HL (load indirect).
;Used e.g. by KEYDISP to fetch a handler address out of VKTAB.
LDHLI:
	MOV	A,M
	INX	H
	MOV	H,M
	MOV	L,A
	RET
	DCX	H
	DCX	H
	JMP	LDHLI

;CMP16 -- 16-bit unsigned compare of DE against HL: sets flags from
;the high bytes (D-H), or the low bytes (E-L) when the high bytes are
;equal.  A is preserved; only the flags are returned.
CMP16:
	PUSH	B
	MOV	B,A
	MOV	A,D
	SUB	H
	JNZ	L1FA8
	MOV	A,E
	SUB	L
;restore A and return (high bytes differed)
L1FA8:
	MOV	A,B
	POP	B
	RET

;HL := max(0, HL-DE); CY if positive
SUBCLP:
	CALL	CMP16
	JC	L1FB6
;result is 0 (no carry)
L1FB1:
	LXI	H,0H
	ORA	A
	RET
;result = HL-DE (carry)
L1FB6:
	PUSH	H
	CALL	SUBHD
	POP	D
	STC
	RET

;HL := max(0, DE-HL); CY if positive
SUBCLP2:
	CALL	CMP16
	JZ	L1FB1
	JC	L1FB1
	XCHG
	CALL	SUBHD
	STC
	RET

;POPRET -- restore B, D and H from the stack and RET.  It is the shared
;epilogue for the program's PUSH B/PUSH D/PUSH H prologue, reached by
;the many 'JMP POPRET' that end a register-saving routine.
;Nearby is the 16-bit helper library the whole editor leans on:
;  MEMCPY / MEMCPYR  copy BC bytes [HL]->[DE] forward / backward
;  CKCOPY            copy-length sanity guard ('COPY ERR')
;  NEGHL / NEGBC     negate HL / BC
;  SUBHD / SUBDH     HL := HL-DE / DE-HL ;  SPANBC: BC := HL-DE
;  SUBCLP / SUBCLP2  clamped subtraction (max with 0)
;  LDPAIR / LDPAIR2  load a (base,limit) pointer pair into DE,HL
;  CMP16 / LDHLI / ADDAHL  (named earlier)
;and the gap pointer-array mechanics PRSPAN/AFTLEN/BUFSUM/NEXTPR plus
;HOLEUP/HOLEDN (the region slides PUTHOLE uses to relocate the gap).
POPRET:
	POP	H
	POP	D
	POP	B
	RET

;BDOSFN -- call BDOS with the 1-byte function number stored inline
;immediately after the CALL; BDOS result returned in A.  The inline
;byte is declared data via wm_map.INLINE_CALLS so the trace skips it.
BDOSFN:
	PUSH	D
	LXI	D,80H
	CALL	BDOSC
	DB	1AH	;.
	POP	D

;BDOSC -- call BDOS with the 1-byte function number stored inline
;immediately after the CALL, returning the BDOS result in A.  Uses
;the return address as a pointer to read the function byte, then RETs
;past it (so the inline byte is data, declared via INLINE_CALLS).  The
;caller must have already set the DMA address.  BDOSFN (1FD0) is the
;common wrapper: it first sets the DMA to the default 80H (its own
;inline fn 1AH) and then falls into BDOSC for the caller's function.
;Inline fn bytes seen at the direct BDOSC sites: 00H exit-to-CP/M,
;1AH set-DMA, 14H read-seq, 15H write-seq, 1EH/19H (drive setup).
BDOSC:
	XTHL
	PUSH	B
	MOV	C,M
	INX	H
	PUSH	D
	PUSH	H
	CALL	5H
	POP	H
	POP	D
	POP	B
	XTHL
	RET

;FATAL -- print a fatal error message and abort.  Emits CRLF, prints
;the NUL-terminated string that follows the CALL, emits CRLF, then
;jumps to ABORT.  Does not return; callers are 'CALL FATAL' + 'msg',0.
FATAL:
	CALL	CRLF
	POP	D
	CALL	PUTSTR
	CALL	CRLF
	JMP	ABORT

;OPENF -- BDOS open the FCB, then zero the FCB random-record bytes
;(FCB+22H/+23H) so the file reads from the start.
OPENF:
	CALL	BDOSFN
	DB	0FH	;.
	INR	A

;zero the FCB random-record bytes (FCB+22/23)
ZERORR:
	PUSH	H
	LXI	H,23H
	DAD	D
	MVI	M,0H
	DCX	H
	MVI	M,0H
	POP	H
	RET

;CLOSEC on BAKFCB
CLSBAK:
	LXI	D,BAKFCB

;close the file on the FCB at DE if its open flag is set
CLOSEC:
	DCX	D
	DCX	D
	LDAX	D
	INX	D
	INX	D
	ORA	A
	RZ

;CLOSEF -- BDOS close the file; FATAL 'CLOSE ERR' if it fails.
CLOSEF:
	CALL	BDOSFN
	DB	10H	;.
	INR	A
	RNZ
	CALL	FATAL
	DB	'CLOSE ERR',0H

;close then delete the WMBACKUP$$$ file (BAKFCB)
KILLBAK:
	LXI	D,BAKFCB
	CALL	CLOSEC

;DELF -- BDOS delete the file named by the FCB.
DELF:
	CALL	BDOSFN
	DB	13H	;.
	DCX	D
	CALL	IOEOF
	INX	D
	JMP	IOEOF

;delete the FCB's file, then ZERORR (prep a fresh file)
DELRST:
	CALL	DELF
	CALL	ZERORR

;MAKEF -- BDOS create the file; FATAL 'DIRECTORY FULL' if it fails.
MAKEF:
	CALL	BDOSFN
	DB	16H	;.
	INR	A
	RNZ
;'DIRECTORY FULL' fatal error
L2040:
	CALL	FATAL
	DB	'DIRECTORY FULL',0H

;translate / select the drive (CPMNEW-gated)
DRVMAP:
	PUSH	D
	MOV	E,A
	LDA	CPMNEW
	ORA	A
	MOV	A,E
	JNZ	L2062
	CALL	BDOSC
	DB	1EH	;.
	POP	D
	RET
;old-CP/M: select the drive via BDOS
L2062:
	POP	D
	ORA	A
	JNZ	L206C
	CALL	BDOSC
	DB	19H	;.
	INR	A
;return
L206C:
	RET

;RENAME -- rename the file on the FCB at DE to a new 3-byte type at HL,
;keeping the name: copy the old name into the FCB new-name field
;(FCB+16), overwrite that copy's type (FCB+25) with [HL], then RENF.
RENAME:
	PUSH	B
	PUSH	D
	PUSH	H
	PUSH	D
	LXI	H,10H
	DAD	D
	LXI	B,10H
	XCHG
	CALL	MEMCPY
	MVI	M,0H
	POP	D
	LXI	H,19H
	DAD	D
	XCHG
	POP	H
	PUSH	H
	CALL	CPYTYP
	POP	H
	POP	D
	POP	B

;RENF -- BDOS rename the file; FATAL 'RENAME FAILURE' if it fails.
RENF:
	CALL	BDOSFN
	DB	17H	;.
	INR	A
	RNZ
	LDA	CPMNEW
	ORA	A
	RNZ
	CALL	FATAL
	DB	'RENAME FAILURE',0H

;RDSEC, then advance the record number (+1)
RDNEXT:
	CALL	RDSEC
	CNC	RECINC
	RET

;step the record number (-1), then RDSEC (re-read prior)
RDPREV:
	CALL	RECDEC
	RC

;Random-record disk engine.  Every text transfer is a 128-byte record
;addressed by an absolute number in the FCB (FCB+22/23); SETREC splits
;it into extent + CR and re-opens the extent so the file can be seeked.
;  RDSEC  -- read one record into [HL] (CY on EOF);
;  RDNEXT -- RDSEC then bump the record; RDPREV -- step back, then RDSEC;
;  WRSEC  -- write one record; WRREC adds extent / 'DISK FULL' handling;
;  WRRECA / WRRECP -- write then advance / poll-break then write;
;  RECINC / RECDEC -- adjust the record number by +/-1.
;This seekability is what lets the window spill forward and REWIND back.
RDSEC:
	CALL	GETKEY
	XRA	A
	CALL	SETREC
	JC	IOEOF
	CALL	BDOSC
	DB	14H	;.
	ORA	A
	DCR	A
	RNZ

;mark an I/O read as EOF (zero count, set carry)
IOEOF:
	DCX	D
	XRA	A
	STAX	D
	INX	D
	STC
	RET

;write one record with extent / DISK FULL handling
WRREC:
	PUSH	H
	MOV	H,D
	MOV	L,E
	DCX	H
	DCX	H
	MOV	A,M
	ORA	A
	CZ	DELRST
	MVI	M,0FFH
	POP	H
	CALL	WRSEC
	RNZ
	PUSH	PSW
	PUSH	H
	LXI	H,BAKFCB
	CALL	CMP16
	POP	H
	JZ	L20F7
	LDA	BAKRDY
	ORA	A
	PUSH	D
	CZ	KILLBAK
	POP	D
	POP	PSW
	CALL	WRSEC
	RNZ
	PUSH	PSW
;'DISK FULL' on a write error
L20F7:
	POP	PSW
	CPI	2H
	JNZ	L2040
	CALL	ERRMSG
	DB	'DISK FULL',0H

;BDOS write-seq one record from [HL]; returns disk status
WRSEC:
	CALL	SETRECW
	CALL	BDOSC
	DB	15H	;.
	CPI	1H
	RZ
	CPI	0FFH
	RZ
	CPI	2H
	RET

;copy 80H text bytes into SECBUF and write one record
WRBLK:
	PUSH	B
	PUSH	H
	PUSH	D
	LXI	B,80H
	LXI	D,SECBUF
	PUSH	D
	CALL	MEMCPY
	POP	H
	POP	D
	CALL	WRRECA
	POP	H
	POP	B
	RET

;poll ^C-break, then WRREC
WRRECP:
	CALL	POLLBRK

;write a record, then advance the record number
WRRECA:
	CALL	WRREC

;FCB random-record number += 1
RECINC:
	PUSH	B
	LXI	B,1H
	JMP	L2140

;FCB random-record number += -1
RECDEC:
	PUSH	B
	LXI	B,0FFFFH
;adjust the FCB random-record number by BC
L2140:
	PUSH	D
	PUSH	H
	DCX	D
	MVI	A,0FFH
	STAX	D
	LXI	H,23H
	DAD	D
	PUSH	H
	CALL	LDHLI
	DAD	B
	MOV	A,H
	ANA	L
	INR	A
	JZ	L215E
	XCHG
	POP	H
	MOV	M,E
	INX	H
	MOV	M,D
	ORA	A
	JMP	POPRET
;wrapped / overflow: flag EOF
L215E:
	XRA	A
	STAX	D
	STC
	POP	H
	JMP	POPRET

;SETREC in write / create mode (A=FF)
SETRECW:
	MVI	A,0FFH

;SETREC -- prepare an FCB (in DE) for the next record I/O.  Reads the
;absolute record number from FCB+22/23, splits it into extent (high
;bits) and current-record CR (low 7 bits); if that extent differs from
;the open one it closes the old extent and opens (read) or creates
;(write) the new.  Sets CR and the DMA address (= HL on entry).  B!=0
;selects write/create mode; B==0 read mode returns CY if the record is
;absent.  RECINC/RECDEC bump the FCB+22/23 record number by +/-1.
SETREC:
	PUSH	B
	MOV	B,A
	PUSH	H
	LXI	H,22H
	DAD	D
	CALL	LDHLI
	MOV	A,L
	ANI	7FH
	MOV	C,A
	DAD	H
	MOV	A,H
	LXI	H,0CH
	DAD	D
	CMP	M
	JZ	SETRCR
	PUSH	H
	PUSH	PSW
	LXI	H,21H
	DAD	D
	MOV	A,M
	ORA	A
	CNZ	CLOSEF
	MVI	M,0H
	POP	PSW
	POP	H
	MOV	M,A
	CALL	BDOSFN
	DB	0FH	;.
	INR	A
	JNZ	SETRCR
	MOV	A,B
	ORA	A
	STC
	JZ	L21A9
	CALL	MAKEF

;SETREC: extent already open -> set CR and DMA
SETRCR:
	LXI	H,20H
	DAD	D
	MOV	M,C
	INX	H
	MOV	A,M
	ORA	B
	MOV	M,A
;set the DMA address (BDOS 1A)
L21A9:
	POP	H
	PUSH	PSW
	XCHG
	CALL	BDOSC
	DB	1AH	;.
	XCHG
	POP	PSW
	POP	B
	RET

;parse a [+/-][n|'#'] count/direction arg -> CMDCNT, DIRFLG
CNUM:
	LXI	D,DIRFLG
	XRA	A
	STAX	D
;skip spaces; accept a leading '+'
L21B9:
	CALL	SKIPWS
	INX	H
	CPI	'+'
	JZ	L21B9
	CPI	'-'
	JNZ	L21CD
	MVI	A,0FFH
	STAX	D
	JMP	L21B9
;parse the decimal digits
L21CD:
	DCX	H
	LXI	D,0FFFFH
	XCHG
	SHLD	L275A
	XCHG
	CALL	SKIPWS
	CPI	'#'
	INX	H
	JZ	L220F
	DCX	H
	CALL	ISDIGIT
	LXI	D,1H
	JNC	L220F
	DCX	D
;digit-accumulate loop (x10)
L21EA:
	MOV	A,M
	CALL	ISDIGIT
	JNC	L220A
	INX	H
	PUSH	H
	MOV	H,D
	MOV	L,E
	DAD	D
	DAD	H
	DAD	D
	DAD	H
	JC	L2215
	SUI	30H
	MOV	E,A
	MVI	D,0H
	DAD	D
	JC	L2215
	XCHG
	POP	H
	JMP	L21EA
;store the running value
L220A:
	XCHG
	SHLD	L275A
	XCHG
;store CMDCNT and return
L220F:
	XCHG
	SHLD	CMDCNT
	XCHG
	RET
;'NUMBER TOO LARGE' error
L2215:
	CALL	ERRMSG
	DB	'NUMBER TOO LARGE',0H

;carry set iff A is '0'..'9'
ISDIGIT:
	CPI	'0'
	CMC
	RNC
	CPI	':'
	RET

;read & edit one command line from the console
RDLINE:
	PUSH	B
	PUSH	D
	LXI	H,L26A5
	MOV	A,M
	PUSH	PSW
	XRA	A
	MOV	M,A
	LXI	H,L286C
	PUSH	H
	MOV	C,A
;line-input loop: read & echo a char
L223E:
	MOV	A,C
	CPI	DEL
	JNC	L22DA
	POP	D
	PUSH	D
	CALL	POLLKEY
	PUSH	PSW
	CC	TYPERNG
	POP	PSW
	JC	L223E
	CALL	CONOUTC
	CPI	CR
	JZ	L22DF
	CPI	LF
	JZ	L22D5
	PUSH	H
	LXI	H,L223E
	XTHL
	CPI	1FH
	JZ	L226D
	CPI	DEL
	JNZ	L2274
;rubout: drop the last char
L226D:
	CALL	LINEPOP
	RZ
	JMP	CONOUT
;^X / ^U: clear the whole line
L2274:
	CPI	18H
	JZ	L227E
	CPI	15H
	JNZ	L2283
;restart the line
L227E:
	XCHG
	MVI	C,0H
	MVI	A,5H
;^E: emit CR,LF
L2283:
	CPI	5H
	JZ	CRLF
	CPI	BS
	JNZ	L2294
	CALL	LINEPOP
	RZ
	JMP	BSCHAR
;^\ : delete back a word
L2294:
	CPI	1CH
	JNZ	L22B9
;delete back over whitespace
L2299:
	CALL	LINEPOP
	RZ
	MOV	B,A
	CALL	BSCHAR
	MOV	A,B
	CALL	ISWHITE
	JZ	L2299
;delete back over the word
L22A8:
	CALL	LINEPOP
	RZ
	MOV	B,A
	CALL	ISALNUM
	JNC	L22CA
	CALL	BSCHAR
	JMP	L22A8
;^R: re-type the line so far
L22B9:
	CPI	12H
	JNZ	L22C4
	CALL	CRLF
	JMP	TYPERNG
;^C aborts; else store the char
L22C4:
	CPI	3H
	JZ	EDQUIT
	MOV	M,A
;advance the line buffer
L22CA:
	INX	H
	INR	C
	RET

;remove the last char from the RDLINE input line
LINEPOP:
	MOV	A,C
	ORA	A
	RZ
	DCR	C
	INR	A
	DCX	H
	MOV	A,M
	RET
;CR terminator
L22D5:
	MVI	B,0DH
	JMP	L22E1
;line full: emit CR
L22DA:
	MVI	A,CR
	CALL	CONOUT
;LF terminator
L22DF:
	MVI	B,0AH
;finish the line (store terminator, echo)
L22E1:
	STA	L286B
	MVI	M,0H
	MOV	A,B
	CALL	CONOUT
	POP	H
	POP	PSW
	STA	L26A5
	POP	D
	POP	B

;advance HL past whitespace
SKIPWS:
	MOV	A,M
	CALL	ISWHITE
	RNZ
	INX	H
	JMP	SKIPWS

;Z if A is whitespace (TAB / space / LF / CR)
ISWHITE:
	CPI	TAB
	RZ
	CPI	' '
	RZ
	CPI	LF
	RZ
	CPI	CR
	RET

;print the inline NUL-string after the CALL, return past it
IPRINT:
	XTHL
	PUSH	PSW
	CALL	PUTSTR0
	POP	PSW
	XTHL
	RET

;PUTSTR -- print the NUL-terminated string pointed to by DE, one char
;at a time via CONOUT.  Preserves PSW/HL/DE.
PUTSTR:
	PUSH	PSW
	XCHG
	PUSH	H
	CALL	PUTSTR0
	POP	H
	XCHG
	POP	PSW
	RET

;inner loop of PUTSTR (no register save)
PUTSTR0:
	MOV	A,M
	ORA	A
	RZ
	CALL	CONOUT
	INX	H
	JMP	PUTSTR0

;type-ahead CONSUMER: next key from the ring (live if empty)
GETBUF:
	PUSH	H
	LHLD	KBTAIL
	MOV	A,M
	ORA	A
	JZ	L2340
	PUSH	PSW
	MVI	M,0H
	INX	H
	MOV	A,M
	INR	A
	JNZ	L2337
	LXI	H,KBRING
;advance KBTAIL; keep draining the keyboard
L2337:
	SHLD	KBTAIL
	CALL	GETKEY
	POP	PSW
	POP	H
	RET
;ring empty: read a key live
L2340:
	POP	H
;read & filter a live key (^V echo)
L2341:
	CALL	KBDIN
	ANI	7FH
	CALL	VIDECHO
	JZ	L2341
	ORA	A
	RET

;GETKEY -- the PRODUCER side of the type-ahead system.  Polled all
;over the editor (via POLLBRK and the redraw/disk loops) so keystrokes
;are captured even during long operations: if KBDST reports a key it
;is read (KBDIN, masked to 7 bits), passed through VIDECHO (^V echo),
;and appended to the ring KBRING at the write pointer KBHEAD (0 marks
;an empty slot; an FFH sentinel wraps the pointer back to KBRING).  A
;full ring beeps ('!' + BEL) and forces a redraw.  GETBUF (2322) is
;the CONSUMER: it returns the next char from the read pointer KBTAIL,
;or reads one live when the ring is empty.  WAITKEY/POLLKEY pull the
;actual command key through GETBUF; KEYDISP then stores it in CURKEY.
GETKEY:
	PUSH	H
;poll: nothing waiting -> peek the ring tail
L234F:
	CALL	KBDST
	JZ	L2395
;store the key in the ring at the head
L2355:
	LHLD	KBHEAD
	MOV	A,M
	ORA	A
	JNZ	L2383
	CALL	KBDIN
	ANI	7FH
	CNZ	VIDECHO
	JZ	L234F
	MOV	M,A
	INX	H
	MOV	A,M
	INR	A
	JNZ	L2372
	LXI	H,KBRING
;advance KBHEAD; check for room
L2372:
	SHLD	KBHEAD
	MOV	A,M
	ORA	A
	JNZ	L2383
	CALL	KBDST
	JNZ	L2355
	JMP	L2391
;ring full: beep '!' + BEL
L2383:
	MVI	A,'!'
	CALL	CONOUT
	MVI	A,BEL
	CALL	OUTLAST
	XRA	A
	STA	SCRNOK
;return (key pending)
L2391:
	POP	H
	ORI	1H
	RET
;return the ring-tail status
L2395:
	LHLD	KBTAIL
	MOV	A,M
	ORA	A
	POP	H
	RET

;VIDECHO -- the ^V (16H) 'echo next char(s) to video' handler in the
;key stream: on ^V, read the following char and echo it (OUTLAST), plus
;one more if it is ESC (so an escape pair echoes).  Returns 0 = eaten.
VIDECHO:
	CPI	16H
	RNZ
	CALL	KBDIN
	PUSH	PSW
	CALL	OUTLAST
	POP	PSW
	CPI	ESC
	JNZ	L23B2
	CALL	KBDIN
	CALL	OUTLAST
;^V handled: return 0
L23B2:
	XRA	A
	RET

;BIOS CONIN; a ^C (03H) also sets BRKFLG
KBDIN:
	MVI	A,6H
	CALL	BIOSC
	CPI	3H
	RNZ
	STA	BRKFLG
	RET

;BIOS CONST; A/flags NZ if a key is waiting
KBDST:
	MVI	A,3H
	CALL	BIOSC
	ORA	A
	RET

;BIOSC -- call a BIOS routine through the warm-boot vector.  LHLD
;0001H gives WBOOT (= BIOS base + 3); adding the offset in A and
;PCHL-ing reaches CONST (A=3 -> base+6), CONIN (A=6 -> base+9) or
;CONOUT (A=9 -> base+0CH).  C carries the char for CONOUT.  KBDIN
;(CONIN, flags a ^C into BRKFLG), KBDST (CONST) and CONO (CONOUT)
;wrap it.  POLLBRK yields to type-ahead / ^C-break inside long loops.
BIOSC:
	PUSH	B
	PUSH	D
	PUSH	H
	LXI	H,POPRET
	PUSH	H
	LHLD	1H
	CALL	ADDAHL
	MOV	A,C
	PCHL

;poll input / ^C-break during long ops (no-op if NOPOLL clear)
POLLBRK:
	PUSH	PSW
	LDA	L26A5
	ORA	A
	JNZ	L23E3
	CALL	GETKEY
	POP	PSW
	RET
;interruptible: abort on ^C
L23E3:
	CALL	CKBRK
	JNZ	L23EB
	POP	PSW
	RET
;'INTERRUPTED' error
L23EB:
	CALL	ERRMSG
	DB	'INTERRUPTED',0H

;test & clear BRKFLG; on ^C flush the type-ahead buffer
CKBRK:
	CALL	GETKEY
	PUSH	H
	LXI	H,BRKFLG
	MOV	A,M
	MVI	M,0H
	ORA	A
	POP	H
	RZ
	PUSH	B
	PUSH	H
	LXI	H,KBRING
	SHLD	KBHEAD
	SHLD	KBTAIL
	MVI	C,64H
	XRA	A
;clear the type-ahead ring
L2415:
	MOV	M,A
	INX	H
	DCR	C
	JNZ	L2415
	DCR	C
	POP	H
	POP	B
	RET

;finish the current display line (enter PUTDSP with CR)
ENDLN:
	MVI	A,CR

;Line-output helpers (refresh time).  PUTDSP emits one char of a line
;being painted via PUTCOL (COLADV + CONOUT, tracking the column); at a
;line end CLREOLN erases to the right margin -- using the terminal's
;clear-to-EOL escape (EREOL) when it has one, else padding with
;spaces.  ENDLN finishes the current line (entered with CR).
PUTDSP:
	CPI	CR
	CZ	CLREOLN
	CALL	PUTCOL
	RNC
	CALL	CLREOLN
	JMP	CONOUT

;clear cursor->end-of-line (EREOL escape, or pad spaces)
CLREOLN:
	PUSH	PSW
	INR	E
	JZ	L243F
	DCR	E
	NOP
	NOP
	NOP
	INR	E
	CPI	TAB
	JNZ	L2462
;clear to end of line (escape or spaces)
L243F:
	LDA	LASTCH
	CPI	CR
	JZ	L2462
	CALL	GETKEY
	LDA	EREOL
	ORA	A
	CNZ	PUTEOL
	JNZ	L2462
;space-fill to the line end
L2454:
	MVI	A,' '
	CALL	PUTCOL
	JC	L2462
	CALL	GETKEY
	JMP	L2454
;restore and return
L2462:
	DCR	E
	POP	PSW
	RET

;COLADV then CONOUT: output a char, tracking the column
PUTCOL:
	CALL	COLADV
	RC
	JMP	CONOUT

;COLADV -- update CURCOL for the output character in A: CR/LF are
;ignored, a tab (09H) rounds the column up to the next 8-col stop.
COLADV:
	CPI	CR
	RZ
	CPI	LF
	RZ
	PUSH	B
	MOV	B,A
	LDA	CURCOL
	MOV	C,A
	MOV	A,B
	CPI	TAB
	JNZ	L2483
	MOV	A,C
	ORI	7H
	MOV	C,A
	CMA
;count a control char's display width
L2483:
	CPI	' '
	JNC	L248E
	CPI	ESC
	JZ	L248E
	INR	C
;compare the column against WID
L248E:
	INR	C
	LDA	WID
	INR	C
	CMP	C
	MOV	A,B
	POP	B
	RET

;STEPPOS, then continue measuring a column
STEP2:
	CALL	STEPPOS

;STEPPOS -- advance the tracked screen position (CURCOL, and CURROW on
;wrap) for one scanned character: printables and tabs advance the
;column, wrapping to the next row at WID; CR/LF reset/advance the
;row.  Used by MEASURE/MEASCUR to lay text out without emitting it.
STEPPOS:
	PUSH	H
;step the screen position for the char
L249B:
	PUSH	PSW
	LXI	H,CURCOL
	CPI	' '
	JC	L24B7
;advance the column; wrap at WID
L24A4:
	INR	M
	LDA	WID
	CMP	M
	JZ	L24AF
	JNC	L24D1
;wrap to the next row
L24AF:
	MVI	M,2H
	DCX	H
	INR	M
	POP	PSW
	JMP	L249B
;handle CR / LF / tab in the position step
L24B7:
	CPI	ESC
	JZ	L24A4
	CPI	LF
	JZ	L24CF
	CPI	CR
	JZ	L24D4
	CPI	TAB
	JZ	L24DC
	INR	M
	JMP	L24A4
;LF: advance the row
L24CF:
	DCX	H
	INR	M
;restore and return
L24D1:
	POP	PSW
	POP	H
	RET
;CR: zero the column
L24D4:
	CALL	GETKEY
	MVI	M,0H
	POP	PSW
	POP	H
	RET
;tab: round the column up to the next stop
L24DC:
	MOV	A,M
	ORI	7H
	MOV	M,A
	JMP	L24A4

;CRLF -- print carriage return + line feed via CONOUT.
CRLF:
	PUSH	PSW
	MVI	A,CR
	CALL	CONOUT
	MVI	A,LF
	CALL	CONOUT
	POP	PSW
	RET

;CONOUT unless A is a bare cursor-control char
CONOUTC:
	CPI	BS
	RZ
	CPI	DEL
	RZ
	CPI	1FH
	RZ
	CPI	1CH
	RZ

;CONOUT -- display a buffer character: translate ESC->'$', DEL->'~',
;and a control char to a '^'-prefixed pair; a TAB is expanded to spaces
;out to the next 8-column stop.  As it goes it keeps a per-line tab
;history: TABHIST holds the column width of each tab displayed and
;TABPTR walks it (reset to TABHIST on CR).  BSCHAR reads that width so
;a backspace over a tab (BSCOL erases one column; CURLEFT moves left)
;removes exactly as many columns as the tab added.
CONOUT:
	PUSH	PSW
	PUSH	H
	CPI	ESC
	JNZ	L2505
	MVI	A,'$'
;DEL -> '~'
L2505:
	CPI	DEL
	JNZ	L250C
	MVI	A,'~'
;track the column; warn '>>' past the width
L250C:
	PUSH	PSW
	CALL	COLADV
	JNC	L251B
	CALL	IPRINT
	DB	0DH,0AH,'>>',0H
;CR: reset the tab-history pointer
L251B:
	LHLD	TABPTR
	CPI	CR
	JNZ	L2529
	LXI	H,TABHIST
	JMP	L255B
;tab: expand to spaces, recording the width
L2529:
	CPI	TAB
	JNZ	L2548
	INX	H
	MOV	A,M
	INR	A
	JNZ	L2535
	DCX	H
;zero the tab-width slot
L2535:
	MVI	M,0H
;tab space-fill loop (to the next stop)
L2537:
	MVI	A,' '
	CALL	PUTCC
	INR	M
	LDA	CURCOL
	ANI	7H
	JNZ	L2537
	JMP	L255B
;control char: show as '^'
L2548:
	CPI	' '
	JNC	L255B
	CPI	LF
	JZ	L255B
	MVI	A,'^'
	CALL	PUTCC
	POP	PSW
	ADI	40H
	PUSH	PSW
;store the tab pointer; send the char
L255B:
	SHLD	TABPTR
	POP	PSW
	POP	H
	CPI	TAB
	CNZ	PUTCC
	POP	PSW
	RET

;PUTCC -- output the char in A and advance the tracked screen position.
;Sends it via OUTLAST (which records it in LASTCH) then TRKPOS updates
;CURCOL/CURROW (CR resets the column, LF advances the row, clamping at
;the screen bottom).  OUTCHR (01EF) / OUTCH0 (2592) are the raw path
;used by the escape-sequence emitters, with no position tracking.
;(CONOUT at 24FC is the higher-level path with ESC/DEL translation.)
PUTCC:
	PUSH	PSW
	CALL	OUTLAST
	POP	PSW
	PUSH	PSW
	PUSH	H
	CALL	TRKPOS
	POP	H
	POP	PSW
	RET

;TRKPOS -- keep CURCOL/CURROW in step with what is actually sent to the
;terminal: CR zeroes the column, LF advances the row (scrolling the
;count at the screen bottom), any other char bumps the column.  Called
;from the raw output path (PUTCC) so the cursor model matches the glass.
TRKPOS:
	LXI	H,CURCOL
	CPI	LF
	JZ	L2586
	CPI	CR
	JNZ	L2584
	MVI	M,0H
	RET
;advance the column
L2584:
	INR	M
	RET
;LF: advance the row, scroll at the bottom
L2586:
	DCX	H
	INR	M
	LDA	HITE
	DCR	A
	CMP	M
	RNC
	DCR	M
	DCX	H
	INR	M
	RET

;raw console output (clears LASTCH, then CONO)
OUTCH0:
	PUSH	PSW
	XRA	A
	STA	LASTCH
	POP	PSW
	JMP	CONO

;console output char A, recording it in LASTCH (wraps OUTCHR)
OUTLAST:
	STA	LASTCH

;BIOS CONOUT the char in A
CONO:
	PUSH	B
	MOV	C,A
	MVI	A,TAB
	CALL	BIOSC
	POP	B
	RET

;pointer into TABHIST (reset to TABHIST on CR)
TABPTR:
	DB	0A9H,25H	;.%

;per-line history of each displayed tab's column width
TABHIST:
	DB	0FFH,0H,0H,0H,0H,0H,0H,0H,0H,0H,0H,0FFH	;............

;type-ahead ring write pointer (producer)
KBHEAD:
	DB	0B9H,25H	;.%

;type-ahead ring read pointer (consumer)
KBTAIL:
	DB	0B9H,25H	;.%

;type-ahead ring buffer (0 = empty slot, FFH = wrap sentinel)
KBRING:
	DB	0H,0H,0H,0H,0H,0H,0H,0H,0H,0H,0H,0H,0H,0H,0H,0H	;................
	DB	0H,0H,0H,0H,0H,0H,0H,0H,0H,0H,0H,0H,0H,0H,0H,0H	;................
	DB	0H,0H,0H,0H,0H,0H,0H,0H,0H,0H,0H,0H,0H,0H,0H,0H	;................
	DB	0H,0H,0H,0H,0H,0H,0H,0H,0H,0H,0H,0H,0H,0H,0H,0H	;................
	DB	0H,0H,0H,0H,0H,0H,0H,0H,0H,0H,0H,0H,0H,0H,0H,0H	;................
	DB	0H,0H,0H,0H,0H,0H,0H,0H,0H,0H,0H,0H,0H,0H,0H,0H	;................
	DB	0H,0H,0H,0H,0FFH,0H,0H,0H,0H,0H,0H,0H,0H,0H,0H,0H	;................
	DB	0H,0H,0H,0H,0H,0H,0H,0H,0H,0H,0H,0H,0H,0H,0H,0H	;................
	DB	0H,0H,0H,0H,0H,0H,0H,0H,0H,0H,0H,0H,0H,0H,0H,0H	;................
	DB	0H,0H,0H,0H,0H,0H,0H,0H,0H,0H,0H,0H,0H,0H,0H,0H	;................
	DB	0H,0H,0H,0H,0H,0H,0H,0H,0H,0H,0H,0H,0H,0H,0H,0H	;................
	DB	0H,0H,0H,0H,0H,0H,0H,0H,0H,0H,0H,0H,0H,0H,0H,0H	;................
	DB	0H,0H,0H,0H,0H,0H,0H	;.......

;TXTROWS -- start of the editor screen-state block (2680..26A8).
;Holds the number of text rows in the edit window (screen height minus
;the 2 status/command rows); set at startup and used as the row limit
;by the cursor-movement and redraw code.
TXTROWS:
	DB	0C2H,78H	;.x

;scratch row counter during the partial-scroll repaint
ROWTMP:
	DB	26H	;&

;CURROW -- the cursor's current row within the edit window.  Zeroed
;temporarily to force a redraw from the top, and copied to OLDROW so
;the redraw can detect that the cursor moved.
CURROW:
	DB	3EH	;>

;current screen column
CURCOL:
	DB	0AH	;.

;cursor line's row within the edit window (signed)
WINROW:
	DB	0CDH,0C9H	;..

;screen rows from the cursor line down to the window bottom
BOTROWS:
	DB	2AH,0C9H	;*.

;buffer address of the last visible char (window bottom)
WINBOT:
	DB	11H,5CH	;.\

;buffer address of the first after-cursor char shown
WINAFT:
	DB	0H,6H	;..

;the cursor line's top screen row (scroll/feed target)
LINTOP:
	DB	9H,1AH	;..

;SAVROW -- a saved snapshot of CURROW.  CURROW is copied here before
;moves/redraws and read back by the cursor and scroll arithmetic.
;(2693/2695 hold further CURROW snapshots for the position routine.)
SAVROW:
	DB	0FEH	;.

;GOALCOL -- target column.  Line display and cursor advance stop once
;CURCOL reaches GOALCOL; F0H means 'end of line'.  ^Q rounds it up to
;the next tab stop.
GOALCOL:
	DB	3FH	;?

;measured cursor screen position (col,row) for GOROW
CURSPOS:
	DB	0CAH,3DH	;.=

;previous MCROW (REFRESH compares it to detect row changes)
MCROWP:
	DB	29H,0FEH	;).

;measured cursor-line row (end of the cursor's line)
MCROW:
	DB	24H,0CAH	;$.

;previous CURROW (redraw compares against it)
OLDROW:
	DB	3DH,29H	;=)

;REDRAW -- nonzero means the whole screen needs repainting.  ^O sets
;it (FFH) since toggling INSMOD changes the status line; the refresh
;path tests it and falls through to the full redraw when set.
REDRAW:
	DB	77H,23H	;w#

;window body up-to-date flag (0 => full repaint needed)
SCRNOK:
	DB	13H	;.

;cursor-line/position up-to-date flag (0 => reposition)
CURLOK:
	DB	5H	;.

;L269D / L26A4 / L26A6 -- vestigial display flags: each is only ever
;read (and self-cleared) but never set, so all three are always 0.
;L269D being 0 makes DRWFLAG's AND always 0; the L26A4 (char-at-cursor)
;and L26A6 (bottom-row) tests at 1175/1209 therefore never fire.
L269D:
	DB	0C2H	;.

;DSPADJ -- deferred display-fixup flag.  Set to FFH when an edit leaves
;the screen out of sync; the refresh routine clears it and, if it was
;set, calls the scroll-reconcile at 16F0 before repositioning.
DSPADJ:
	DB	8EH	;.

;the keystroke being dispatched
CURKEY:
	DB	26H	;&

;previous command key (compared to detect a repeat)
PREVKEY:
	DB	0C9H	;.

;the last character sent to the console
LASTCH:
	DB	21H	;!

;auto-repeat accelerator phase (ramps 1->4->10H->40H)
REPACC:
	DB	5CH	;\

;INSMOD -- typing mode flag, toggled by the ^O command.  INSCHR tests
;it to choose the insert vs. overwrite path when a printable key is
;typed.
INSMOD:
	DB	0H	;.
L26A4:
	DB	36H	;6
L26A5:
	DB	0H	;.
L26A6:
	DB	11H	;.

;BRKFLG -- set to 03H when a ^C is seen at the console (23C0 polls the
;BIOS for it).  GETKEY reads-and-clears it and aborts the current
;operation (flushing the input buffer); the ^C edit command clears it.
BRKFLG:
	DB	8H	;.

;CMDLP one-shot: first-iteration init flag
LPONCE:
	DB	30H,1AH	;0.
L26AA:
	DB	0FEH	;.

;OUTFCB -- FCB for the output file (the new version).  Initialized as a
;copy of the source FCB at 005C; spilled text is written here and, on
;save, it is closed and renamed over the original (the original
;becoming WMBACKUP$$$ / .BAK).
OUTFCB:
	DB	9H,0DAH,0B1H,26H,3EH,8H,47H,4FH,13H	;...&>.GO.

;OUTFCB extension field (FCB+9): '$$$' work ext, renamed at save
OUTTYP:
	DB	23H,1AH,77H,0DH,0C2H,0B3H,26H,3EH,8H,90H,4FH,0CH,23H,0DH,0CAH,0CAH	;#.w...&>..O.#...
	DB	26H,36H,20H,0C3H,0C0H,26H,36H,4CH,23H	;&6 ..&6L#
L26CD:
	DB	36H,49H,23H	;6I#

;backup-file-has-data flag (read by RDIN / INRDY)
BAKRDY:
	DB	36H	;6

;backup-file FCB ('WMBACKUP$$$')
BAKFCB:
	DB	42H,23H,0AFH,77H,32H,7CH,0H,0CDH,72H,26H,11H,5CH,0H,0C3H,75H,27H	;B#.w2|..r&.\..u'
	DB	3EH,0FFH,32H,5DH,30H,21H,80H,0H,22H,0D0H,25H,21H,5BH,30H,7EH,32H	;>.2]0!..".%![0~2
	DB	0CFH,25H	;.%
L26F3:
	DB	0AFH,77H	;.w
L26F5:
	DB	0C9H	;.
L26F6:
	DB	0CDH,47H	;.G

;auxiliary FCB (WM.HLP help, ^R/^W read/write other file)
AUXFCB:
	DB	26H,21H,0D3H,2CH,0CDH,78H,26H,3EH,38H,32H,0B3H,25H,0AFH,32H,0B4H,25H	;&!.,.x&>82.%.2.%
	DB	21H,0H,0H,22H,62H,30H,2AH,6H,0H,22H,4DH,30H,21H,0H,31H,22H	;!.."b0*.."M0!.1"
	DB	0F6H,25H,11H,0H	;.%..

;set if the output file is on a different drive than the source
DSTDRV:
	DB	4H	;.

;set when the source file did not exist ('NEW FILE')
NEWFIL:
	DB	19H	;.
L271E:
	DB	22H,1BH	;".

;output-file record write position (high-water)
OUTREC:
	DB	26H,11H	;&.

;source-file record read position (low-water)
SRCREC:
	DB	0H,3H	;..

;backup-file record read position (low-water)
BAKREC:
	DB	19H,22H	;."

;buffer low-water reserve (1024 bytes)
BUFLO:
	DB	40H,26H	;@&

;buffer high-water fill target (1024 or 2048 bytes)
BUFHI:
	DB	11H,0H,3H	;...

;memory-scaled paging count ((BUFEND>>11)+2)&3C
PGSCALE:
	DB	19H	;.
L272C:
	DB	23H	;#

;records per read-ahead / write-behind batch (8 or 16)
IOBATCH:
	DB	22H	;"

;= PGSCALE*2 (used by SPILL's record arithmetic)
PGSCAL2:
	DB	4BH	;K
L272F:
	DB	30H	;0

;paging low-water margin in 256-byte pages (read x256 via 272F)
PGMARGN:
	DB	22H	;"

;Buffer-partition pointer array (each a 16-bit address into the text
;buffer).  At init all are set to PBEGMEM (= TXTBUF) with a 0 sentinel
;written at TXTBUF and TXTBAS = TXTBUF+1:
;  BUFBEG(2731) | QBEG(2733)..QEND(2735) scratch/^Q buffer | L2737 |
;  TXTBAS(2739) | TXTBEG..GAPBEG [gap] GAPEND..TXTEND | free | BUFEND
;PUTHOLE and the free-space accounting (1E95) walk this array.  The ^Q
;scratch buffer grows from QBEG; QEND=QBEG means it is empty ('QBUF
;FULL' / 'MEM SHORTAGE, TRY CLEARING QBUF' guard its size).
BUFBEG:
	DB	54H,30H	;T0

;scratch / ^Q ("quote") buffer begin
QBEG:
	DB	0C3H,0EAH	;..

;scratch / ^Q buffer end (QEND=QBEG means empty)
QEND:
	DB	27H,0FEH	;'.
L2737:
	DB	20H,0C8H	; .

;text-area base (TXTBUF+1, past the 0 sentinel); floor for TXTBEG
TXTBAS:
	DB	0C5H,0E5H	;..

;Gap-buffer pointers (each holds an address into TXTBUF):
;  TXTBUF  [0] | TXTBEG ..before.. GAPBEG [ gap ] GAPEND ..after.. TXTEND | free | BUFEND
;Text before the cursor lives in TXTBEG..GAPBEG; the gap (free space)
;is GAPBEG..GAPEND; text after the cursor is GAPEND..TXTEND.  Inserting
;consumes the gap at GAPBEG; cursor moves shuffle one char across the
;gap (char-left = [GAPBEG-1] via 0C07, char-right = [GAPEND] via 186E).
TXTBEG:
	DB	5FH,0EH	;_.

;GAPBEG -- gap-buffer gap start: the cursor / insertion point.  Text
;before the cursor sits below it; the gap (free space) begins here.
;The fundamental char-left probe (0C07) reads the byte at GAPBEG-1.
GAPBEG:
	DB	2H,0CDH	;..

;gap end = first char after the cursor (char-right reads it)
GAPEND:
	DB	5H,0H	;..

;end of text in the buffer (upper bound)
TXTEND:
	DB	0E1H	;.
L2742:
	DB	0C1H	;.

;text-buffer end (top of usable RAM, from BDOS 0006)
BUFEND:
	DB	0C9H	;.
L2744:
	DB	23H	;#

;PAGEOUT write limit (don't spill text above this point)
WRLIM:
	DB	7EH,0CDH	;~.

;PAGEBOT read limit (partner of WRLIM)
RDLIM:
	DB	36H,27H	;6'

;IMSAI VIO probe gate (= overlay NOVIO); set from CON: IOBYTE, nonzero => skip probe
SCRGATE:
	DB	0DH	;.

;cached IMSAI VIO config byte (last value read from F7FFH)
TERMID:
	DB	0C2H	;.

;nonzero = CP/M 2.x+; 0 selects the old-CP/M fallback paths
CPMNEW:
	DB	44H	;D

;entry/debug flag (0103 entry sets it; ^D then traps to RST 7)
DBGFLG:
	DB	27H	;'
L274D:
	DB	0C9H,0E5H	;..

;command-line parse pointer
CMDPTR:
	DB	0EBH,3AH,0C9H	;.:.
L2752:
	DB	25H,0C6H	;%.
L2754:
	DB	41H,0CDH	;A.
L2756:
	DB	36H,27H	;6'

;command repeat / range count argument
CMDCNT:
	DB	3EH,3AH	;>:
L275A:
	DB	0CDH,36H	;.6

;scroll / search direction (negative = backward / toward file start)
DIRFLG:
	DB	27H,0EH	;'.

;the '/' command option flag
OPTFLG:
	DB	8H	;.
L275F:
	DB	0CDH	;.

;saved stack pointer (restored by ABORT)
SAVSP:
	DB	44H,27H	;D'

;length of the parsed search string
SRCHLEN:
	DB	3EH	;>

;search / replacement string buffer
SRCHBUF:
	DB	2EH,0CDH,36H,27H,0EH,3H,0CDH,44H,27H,3EH,2DH,0CDH,36H,27H,0E1H,0C3H	;..6'...D'>-.6'..
	DB	78H,26H,0EH,0FH,0D5H,0CDH,5H,0H,0FEH,0FFH,0D1H,0C0H,21H,0E8H,2CH,0CDH	;x&..........!.,.
	DB	4EH,27H,0C3H,0H,0H,0EH,10H,0D5H,0CDH,5H,0H,0FEH,0FFH,0D1H,0C0H,21H	;N'.............!
	DB	6BH,2DH,0CDH,78H,26H,0C3H,0H,0H,0EH,13H,0C3H,5H,0H,0EH,16H,0D5H	;k-.x&...........
	DB	0CDH,5H,0H,0FEH,0FFH,0D1H,0C0H,21H,0FFH,2CH,0CDH,4EH,27H,0C3H,0H,0H	;.......!.,.N'...
	DB	3AH,0CBH,25H,0FEH,19H,0C8H,0FEH,17H,0C8H,0FEH,0FH,0C9H,0FEH,9H,0C2H,0D2H	;:.%.............
	DB	27H,3EH,20H,0CDH,0D2H,27H,3AH,0D2H,25H,0E6H,7H,0C2H,0C4H,27H,0C9H,0F5H	;'> ..':.%....'..
	DB	5FH,0EH,5H,0CDH,5H,0H,0F1H,21H,0D2H,25H,0FEH,0AH,0C2H,0E5H,27H,36H	;_......!.%....'6
	DB	0H,0C9H,0FEH,20H,0D8H,34H	;... .4

;128-byte disk sector staging buffer (DMA for partial I/O)
SECBUF:
	DB	0C9H,0AFH,32H,0D2H,25H,32H,5DH,30H,32H,65H,30H,32H,64H,30H,32H,67H	;..2.%2]02e02d02g
	DB	30H,32H,0B5H,25H,3AH,5CH,0H,0FEH,20H,0CAH,3DH,29H,0EH,19H,0CDH,5H	;02.%:\.. .=)....
	DB	0H,21H,0C9H,25H,77H,23H,77H,23H,77H,23H,77H,23H,77H,23H,77H,23H	;.!.%w#w#w#w#w#w#
	DB	3EH,1H,32H,5EH,30H,32H,5FH,30H,3AH,6DH,0H,0FEH,24H,0C2H,0C8H,28H	;>.2^02_0:m..$..(
	DB	21H,81H,0H,7EH,23H,0FEH,24H,0C2H,2CH,28H,7EH,0B7H,0CAH,0C8H,28H,23H	;!..~#.$.,(~...(#
	DB	0FEH,20H,0CAH,33H,28H,11H,0CAH,25H,0FEH,41H,0CAH,0A9H,28H,13H,0FEH,50H	;. .3(..%.A..(..P
	DB	0CAH,0A9H,28H,13H,0FEH,53H,0CAH,0A9H,28H,13H,0FEH,48H,0CAH,0A9H,28H,13H	;..(..S..(..H..(.
	DB	0FEH,4CH,0CAH,0A9H,28H,13H,6H,7H,0FEH,2AH,0CAH,74H,28H,6H,3H,0FEH	;.L..(....*.t(...
	DB	2BH,0CAH	;+.
L286B:
	DB	74H	;t
L286C:
	DB	28H,6H,0H,0FEH,2DH,0C2H,0B6H,28H,11H,5EH,30H,7EH,0FEH,53H,0CAH,0A3H	;(...-..(.^0~.S..
	DB	28H,13H,0FEH,4DH,0CAH,0A3H,28H,11H,65H,30H,0FEH,4CH,0CAH,0A3H,28H,11H	;(..M..(.e0.L..(.
	DB	64H,30H,0FEH,51H,0CAH,0A3H,28H,11H,67H,30H,0FEH,52H,0CAH,0A3H,28H,11H	;d0.Q..(.g0.R..(.
	DB	0B5H,25H,0FEH,31H,0C2H,0B6H,28H,78H,12H,23H,0C3H,33H,28H,7EH,0D6H,41H	;.%.1..(x.#.3(~.A
	DB	0FEH,1AH,0D2H,0B6H,28H,12H,23H,0C3H,33H,28H,23H,36H,0DH,21H,29H,2DH	;....(.#.3(#6.!)-
	DB	0CDH,78H,26H,21H,81H,0H,0CDH,78H,26H,0C3H,0H,0H,21H,0D3H,25H,0CDH	;.x&!...x&...!.%.
	DB	89H,26H,21H,0F8H,25H,0E5H,0CDH,89H,26H,0E1H,0CDH,0B3H,27H,0CAH,0E9H,28H	;.&!.%...&...'..(
	DB	0E5H,0E5H,0CDH,60H,26H,0D1H,0CDH,9BH,27H,0D1H,0CDH,0A0H,27H,3AH,0CDH,25H	;...`&...'...':.%
	DB	0FEH,19H,0CAH,4H,29H,21H,1DH,26H,0E5H,0E5H,0CDH,89H,26H,0CDH,6CH,26H	;....)!.&....&.l&
	DB	0D1H,0CDH,9BH,27H,0D1H,0CDH,0A0H,27H,0C9H,21H,0B0H,25H,36H,30H,23H,36H	;...'...'.!.%60#6
	DB	30H,23H,36H,30H,23H,3EH,0FFH,32H,66H,30H,21H,0H,0H,22H,19H,26H	;0#60#>.2f0!..".&
	DB	3AH,4FH,30H,0B7H,0C4H,0F9H,2AH,21H,0H,4H,22H,0F4H,25H,0AFH,32H,0DFH	;:O0...*!..".%.2.
	DB	25H,32H,0F3H,25H,32H,0B8H,25H,0CDH,5AH,26H,11H,0D3H,25H,0CDH,75H,27H	;%2.%2.%.Z&..%.u'
	DB	0C9H,21H,12H,2DH,0CDH,78H,26H,0C3H,0H,0H,7AH,0BCH,0C0H,7BH,0BDH,0C9H	;.!.-.x&...z..{..
	DB	0C5H,0D5H,0E5H,3AH,5DH,30H,0B7H,0CAH,0A2H,29H,2AH,0D0H,25H,11H,80H,0H	;...:]0...)*.%...
	DB	0CDH,46H,29H,0C2H,77H,29H,21H,0H,0H,22H,0D0H,25H,0CDH,72H,26H,0EH	;.F).w)!..".%.r&.
	DB	14H,11H,5CH,0H,0CDH,5H,0H,0B7H,0C2H,89H,29H,2AH,0D0H,25H,23H,22H	;..\.......)*.%#"
	DB	0D0H,25H,2BH,11H,80H,0H,19H,7EH,0FEH,1AH,0C2H,0FFH,29H,3AH,0A3H,2EH	;.%+....~....):..
	DB	0B7H,32H,5DH,30H,0CAH,0A2H,29H,0CDH,72H,26H,11H,5CH,0H,21H,7EH,2DH	;.2]0..).r&.\.!~-
	DB	0CDH,4EH,27H,0C3H,0H,0H,2AH,0F4H,25H,11H,0H,4H,0CDH,46H,29H,0C2H	;.N'...*.%....F).
	DB	0F0H,29H,0CDH,5AH,26H,21H,0H,0H,22H,0F4H	;.).Z&!..".
L29B6:
	DB	25H,6H	;%.

;DECOUT -- print the value in A as unsigned decimal.
DECOUT:
	PUSH	H
	MVI	L,0FFH
;decimal divide loop (count tens)
L29BB:
	INR	L
	SUI	0AH
	JNC	L29BB
	ADI	0AH
	MOV	H,A
	MOV	A,L
	ORA	A
	JZ	L29CE
	ORI	30H
	CALL	OUTCHR
;emit the units digit
L29CE:
	MOV	A,H
	ORI	30H
	POP	H
	JMP	OUTCHR

;TXTBUF -- start of the in-memory text buffer (a gap buffer).  At
;init (02DA) PBEGMEM (01B7) supplies this address: a 0 is written
;here and all the gap pointers (GAPBEG etc.) are set to it; BUFEND
;(2743) marks the top.  The 29D5..2A00 bytes in the COM file are just
;the unused tail of the last 128-byte sector.
TXTBUF:
	DB	0C2H,0BCH,29H,0C3H,0EDH,29H,0FEH,3H,0D2H,5H,2AH,5H,0CAH,0EDH,29H,0EH	;..)..)....*...).
	DB	80H,36H,1AH,23H,0DH,0C2H,0E6H,29H,0CDH,47H,26H,2AH,0F6H,25H,0EBH,2AH	;.6.#...).G&*.%.*
	DB	0F4H,25H,0E5H,23H,22H,0F4H,25H,0E1H,19H,7EH,0E1H	;.%.#".%..~.

	END
