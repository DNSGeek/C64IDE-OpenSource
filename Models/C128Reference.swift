import Foundation

// MARK: - C128 Memory Map Reference

/// Memory map for the Commodore 128 in 128 mode.
///
/// Addresses checked against Cowper, "Mapping the Commodore 128" (1986);
/// descriptions are our own wording. SID, CIA and most VIC registers are the
/// same hardware as the C64 and are shared with `C64Reference`.
public enum C128Reference {

    private static func entry(_ start: UInt16, _ end: UInt16?, _ name: String,
                              _ chip: C64Chip, _ description: String,
                              bits: [BitFieldEntry]? = nil) -> MemoryMapEntry {
        MemoryMapEntry(address: start, endAddress: end, name: name, chip: chip,
                       description: description, bits: bits)
    }

    private static func bit(_ bits: String, _ name: String, _ description: String) -> BitFieldEntry {
        BitFieldEntry(bits: bits, name: name, description: description)
    }

    // MARK: Zero page

    private static let zeroPage: [MemoryMapEntry] = [
        entry(0x0000, nil, "CPU Data Direction Register", .cpu8502,
              "Direction of the 8502 I/O port lines: 1=output, 0=input. Default $2F."),
        entry(0x0001, nil, "CPU I/O Port", .cpu8502, "8502 on-chip port.",
              bits: [
                bit("0", "Color bank (CPU)", "Selects the color RAM bank the processor sees"),
                bit("1", "Color bank (VIC)", "Selects the color RAM bank the VIC displays"),
                bit("2", "CHAREN", "0=VIC sees character ROM. Shadowed at $D9"),
                bit("3", "CASS WRT", "Cassette write line"),
                bit("4", "CASS SENSE", "0=a cassette button is pressed"),
                bit("5", "CASS MTR", "0=cassette motor on"),
                bit("6", "CAPS LOCK", "0=CAPS LOCK is down"),
              ]),
        entry(0x0002, nil, "BANK", .ram, "Target bank (0-15) for JMPFAR and JSRFAR."),
        entry(0x0003, 0x0004, "PC", .ram, "Target address for JMPFAR and JSRFAR, high byte first."),
        entry(0x0005, nil, "S_REG", .ram, "Status register for JMPFAR and JSRFAR."),
        entry(0x0006, nil, "A_REG", .ram, "Accumulator for JMPFAR and JSRFAR."),
        entry(0x0007, nil, "X_REG", .ram, "X register for JMPFAR and JSRFAR."),
        entry(0x0008, nil, "Y_REG", .ram, "Y register for JMPFAR and JSRFAR."),
        entry(0x000F, nil, "VALTYP", .ram, "BASIC variable type flag: string or numeric."),
        entry(0x0010, nil, "INTFLG", .ram, "BASIC numeric type flag: integer or floating point."),
        entry(0x0016, 0x0017, "LINNUM", .ram, "Integer value of a line number or address."),
        entry(0x002D, 0x002E, "TXTTAB", .ram, "Start of BASIC program (bank 0). $1C01, or $4001 with a graphics area."),
        entry(0x002F, 0x0030, "VARTAB", .ram, "Start of BASIC variables (bank 1)."),
        entry(0x0031, 0x0032, "ARYTAB", .ram, "Start of BASIC arrays (bank 1)."),
        entry(0x0033, 0x0034, "STREND", .ram, "Start of free memory, after arrays (bank 1)."),
        entry(0x0035, 0x0036, "FRETOP", .ram, "Bottom of string space (bank 1)."),
        entry(0x0037, 0x0038, "FRESPC", .ram, "Temporary string pool pointer."),
        entry(0x0039, 0x003A, "MAX_MEM_1", .ram, "Top of BASIC variable memory (bank 1)."),
        entry(0x003B, 0x003C, "CURLIN", .ram, "Current BASIC line number."),
        entry(0x003D, 0x003E, "TXTPTR", .ram, "Pointer used to read BASIC program text."),
        entry(0x0090, nil, "STATUS", .ram, "Tape and serial bus status (ST)."),
        entry(0x0098, nil, "Open File Count", .ram, "Number of files currently open."),
        entry(0x0099, nil, "Input Device", .ram, "Current input device number."),
        entry(0x009A, nil, "Output Device", .ram, "Current output device number."),
        entry(0x009D, nil, "MSGFLG", .ram, "KERNAL message control flag."),
        entry(0x00A0, 0x00A2, "Jiffy Clock", .ram, "Software clock behind TI and TI$."),
        entry(0x00B7, nil, "FNLEN", .ram, "Length of the current filename."),
        entry(0x00B8, nil, "LA", .ram, "Current logical file number."),
        entry(0x00B9, nil, "SA", .ram, "Current secondary address."),
        entry(0x00BA, nil, "FA", .ram, "Current device number."),
        entry(0x00BB, 0x00BC, "FNADR", .ram, "Pointer to the current filename."),
        entry(0x00C6, nil, "BA", .ram, "Bank for LOAD, SAVE and VERIFY data."),
        entry(0x00C7, nil, "FNBANK", .ram, "Bank holding the filename."),
        entry(0x00D0, nil, "NDX", .ram, "Number of keys in the keyboard buffer."),
        entry(0x00D1, nil, "KYNDX", .ram, "Characters still pending from a programmable key."),
        entry(0x00D3, nil, "SHFLAG", .ram, "Shift, Commodore, CTRL, ALT and CAPS LOCK status."),
        entry(0x00D4, nil, "SFDX", .ram, "Matrix code of the key now pressed."),
        entry(0x00D5, nil, "LSTX", .ram, "Matrix code of the last key pressed."),
        entry(0x00D7, nil, "MODE", .ram, "Active screen: bit 7 clear=40 columns, set=80 columns."),
        entry(0x00D8, nil, "GRAPHM", .ram, "Text or graphics mode flag for the 40-column screen."),
        entry(0x00D9, nil, "CHAREN", .ram, "Shadow of the CHAREN bit in $01."),
        entry(0x00E0, 0x00E1, "PNT", .ram, "Pointer to the current screen line."),
        entry(0x00E2, 0x00E3, "USER", .ram, "Pointer to the current attribute or color line."),
        entry(0x00E4, nil, "SCBOT", .ram, "Bottom row of the current window."),
        entry(0x00E5, nil, "SCTOP", .ram, "Top row of the current window."),
        entry(0x00E6, nil, "SCLF", .ram, "Left column of the current window."),
        entry(0x00E7, nil, "SCRT", .ram, "Right column of the current window."),
        entry(0x00EB, nil, "TBLX", .ram, "Cursor row."),
        entry(0x00EC, nil, "PNTR", .ram, "Cursor column."),
        entry(0x00F1, nil, "COLOR", .ram, "Attribute for the next character printed."),
        entry(0x00F3, nil, "RVS", .ram, "Reverse mode flag."),
        entry(0x00F4, nil, "QTSW", .ram, "Quote mode flag."),
        entry(0x00FB, 0x00FE, "Unused Zero Page", .ram, "Not used by the system ROMs; free for your programs."),
    ]

    // MARK: RAM below $4000

    private static let lowMemory: [MemoryMapEntry] = [
        entry(0x0100, 0x01FF, "Processor Stack", .cpu8502, "8502 system stack. $0100-$013D is also used by disk boot and tape error logging."),
        entry(0x0200, 0x02A0, "Input Buffer", .ram, "BASIC and monitor input line (160 characters)."),
        entry(0x02A2, 0x02FB, "Cross-Bank Routines", .ram, "FETCH, STASH, CMPARE, JSRFAR and JMPFAR code in common RAM."),
        entry(0x0300, 0x0301, "IERROR", .ram, "Vector: BASIC error handler."),
        entry(0x0302, 0x0303, "IMAIN", .ram, "Vector: BASIC main loop."),
        entry(0x0304, 0x0305, "ICRNCH", .ram, "Vector: BASIC tokenizer."),
        entry(0x0306, 0x0307, "IQPLOP", .ram, "Vector: BASIC detokenizer (LIST)."),
        entry(0x0308, 0x0309, "IGONE", .ram, "Vector: BASIC statement execution."),
        entry(0x030A, 0x030B, "IEVAL", .ram, "Vector: BASIC expression evaluation."),
        entry(0x0314, 0x0315, "CINV", .ram, "Vector: IRQ handler."),
        entry(0x0316, 0x0317, "CBINV", .ram, "Vector: BRK handler."),
        entry(0x0318, 0x0319, "NMINV", .ram, "Vector: NMI handler."),
        entry(0x031A, 0x0333, "KERNAL I/O Vectors", .ram, "OPEN, CLOSE, CHKIN, CKOUT, CLRCH, BASIN, BSOUT, STOP, GETIN, CLALL, monitor command, LOAD and SAVE."),
        entry(0x033E, 0x0349, "Keyboard Table Pointers", .ram, "Six pointers to the keyboard decoding tables."),
        entry(0x034A, 0x0353, "Keyboard Buffer", .ram, "Pending keystrokes (10 bytes). Count at $D0."),
        entry(0x0380, 0x039E, "CHRGET", .ram, "BASIC character fetch routine in common RAM."),
        entry(0x039F, 0x03D4, "Indirect Fetch Routines", .ram, "Routines BASIC uses to read from other banks."),
        entry(0x03D5, nil, "BASIC Bank", .ram, "Bank set by the BANK statement; used by SYS, PEEK and POKE."),
        entry(0x0400, 0x07E7, "Screen Memory (40 column)", .ram, "Default VIC text screen."),
        entry(0x07F8, 0x07FF, "Sprite Pointers", .ram, "Data block numbers for sprites 0-7."),
        entry(0x0800, 0x09FF, "BASIC Runtime Stack", .ram, "Return data for FOR, GOSUB and DO loops."),
        entry(0x0A00, 0x0A01, "System Vector", .ram, "BASIC restart vector."),
        entry(0x0A03, nil, "PAL/NTSC Flag", .ram, "Video standard detected at reset."),
        entry(0x0A2E, nil, "VDC Screen Page", .ram, "High byte of the 80-column screen address in VDC RAM."),
        entry(0x0A2F, nil, "VDC Attribute Page", .ram, "High byte of the 80-column attribute address in VDC RAM."),
        entry(0x0AC0, 0x0AFF, "Function ROM Table", .ram, "Identifiers of installed function ROMs."),
        entry(0x0B00, 0x0BFF, "Cassette / Boot Buffer", .ram, "Tape buffer; also receives the disk boot sector."),
        entry(0x0C00, 0x0CFF, "RS-232 Input Buffer", .ram, "Received bytes."),
        entry(0x0D00, 0x0DFF, "RS-232 Output Buffer", .ram, "Bytes waiting to be sent."),
        entry(0x0E00, 0x0FFF, "Sprite Definitions", .ram, "Default data area for the eight sprites."),
        entry(0x1000, 0x10FF, "Function Key Definitions", .ram, "Lengths and text of the programmable keys."),
        entry(0x1100, 0x12FF, "BASIC Working Storage", .ram, "Variables for DOS, graphics, sprites and sound."),
        entry(0x1300, 0x1BFF, "Free RAM", .ram, "Not used by BASIC; a common home for machine code."),
        entry(0x1C00, 0x3FFF, "BASIC Text / Bitmap Area", .ram, "BASIC text starts at $1C01. When a graphics area is allocated, $1C00 holds video and color data, $2000-$3FFF the bitmap, and text moves to $4001."),
    ]

    // MARK: ROM

    private static let rom: [MemoryMapEntry] = [
        entry(0x4000, 0xAFFF, "BASIC ROM / RAM", .basic, "BASIC 7.0 ROM when mapped in by the configuration register; otherwise RAM."),
        entry(0xB000, 0xBFFF, "Monitor ROM / RAM", .basic, "Machine language monitor."),
        entry(0xC000, 0xCFFF, "Screen Editor ROM / RAM", .kernal, "Screen editor routines."),
        entry(0xE000, 0xFEFF, "KERNAL ROM / RAM", .kernal, "KERNAL ROM when mapped in; otherwise RAM."),
        entry(0xFF05, 0xFFF9, "KERNAL Common Code and Jump Table", .kernal, "Interrupt entry code and the KERNAL jump table."),
        entry(0xFFFA, 0xFFFB, "NMI Vector (hardware)", .kernal, "Hardware NMI vector."),
        entry(0xFFFC, 0xFFFD, "RESET Vector (hardware)", .kernal, "Hardware reset vector."),
        entry(0xFFFE, 0xFFFF, "IRQ Vector (hardware)", .kernal, "Hardware IRQ/BRK vector."),
    ]

    // MARK: I/O found only on the C128

    private static let io: [MemoryMapEntry] = [
        entry(0xD018, nil, "Memory Setup", .vic,
              "VIC screen and character base. The screen editor IRQ rewrites it from shadows ($0A2C for text), so change the shadow."),
        entry(0xD02F, nil, "Extended Keyboard Lines", .vic, "Bits 0-2 drive the extra keyboard columns (keypad and top row)."),
        entry(0xD030, nil, "Clock Rate", .vic, "Processor speed control.",
              bits: [
                bit("0", "2MHz", "1=2 MHz (blanks the 40-column display)"),
                bit("1", "TEST", "Leave at 0"),
              ]),
        entry(0xD500, nil, "MMU Configuration Register", .mmu, "Selects what the processor sees. Also visible at $FF00.",
              bits: [
                bit("0", "I/O", "0=I/O at $D000-$DFFF, 1=RAM or ROM"),
                bit("1", "$4000-$7FFF", "0=BASIC ROM, 1=RAM"),
                bit("2-3", "$8000-$BFFF", "00=BASIC/monitor ROM, 01=internal function ROM, 10=external, 11=RAM"),
                bit("4-5", "$C000-$FFFF", "00=KERNAL/editor ROM, 01=internal function ROM, 10=external, 11=RAM"),
                bit("6-7", "RAM bank", "RAM block. A stock 128 has blocks 0 and 1"),
              ]),
        entry(0xD501, 0xD504, "Preconfiguration Registers A-D", .mmu, "Stored configurations loaded through $FF01-$FF04."),
        entry(0xD505, nil, "Mode Configuration", .mmu, "CPU, serial and operating mode control.",
              bits: [
                bit("0", "CPU", "0=Z80, 1=8502"),
                bit("3", "FSDIR", "Fast serial direction"),
                bit("4", "GAME", "Cartridge GAME line"),
                bit("5", "EXROM", "Cartridge EXROM line"),
                bit("6", "MODE", "0=128 mode, 1=64 mode"),
                bit("7", "40/80", "Read: 0=40/80 key down (80 columns)"),
              ]),
        entry(0xD506, nil, "RAM Configuration", .mmu, "Common RAM and VIC RAM block.",
              bits: [
                bit("0-1", "Common size", "00=1K, 01=4K, 10=8K, 11=16K"),
                bit("2-3", "Common location", "00=none, 01=bottom, 10=top, 11=both"),
                bit("6", "VIC bank", "RAM block seen by the VIC"),
              ]),
        entry(0xD507, 0xD508, "Page 0 Pointer", .mmu, "Relocates zero page: low byte = page, high = RAM block."),
        entry(0xD509, 0xD50A, "Page 1 Pointer", .mmu, "Relocates the stack page: low byte = page, high = RAM block."),
        entry(0xD50B, nil, "MMU Version", .mmu, "MMU version and number of RAM blocks. Read-only."),
        entry(0xD600, nil, "VDC Address / Status", .vdc, "Write a VDC register number here; wait for bit 7 before using $D601.",
              bits: [
                bit("5", "VBLANK", "1=in vertical blank"),
                bit("6", "LP", "1=light pen position latched"),
                bit("7", "READY", "1=data register ready"),
              ]),
        entry(0xD601, nil, "VDC Data", .vdc, "Reads or writes the VDC register selected through $D600."),
        entry(0xD800, 0xDBE7, "Color RAM", .ram, "VIC screen colors (low nybbles). Two banks, selected by bits 0-1 of $01."),
        entry(0xFF00, nil, "Configuration Register", .mmu, "Copy of $D500 that is visible in every configuration."),
        entry(0xFF01, 0xFF04, "Load Configuration Registers A-D", .mmu, "Writing any value loads $FF00 from preconfiguration register A-D."),
    ]

    /// Every C128 entry, sorted by address.
    public static let memoryMapEntries: [MemoryMapEntry] = {
        // $D018 behaves differently under the C128 screen editor.
        let vic = C64Reference.vicRegisters.filter { $0.address != 0xD018 }
        let all = zeroPage + lowMemory + rom + io + vic + C64Reference.sidRegisters +
            C64Reference.cia1Registers + C64Reference.cia2Registers
        return all.sorted { $0.address < $1.address }
    }()
}
