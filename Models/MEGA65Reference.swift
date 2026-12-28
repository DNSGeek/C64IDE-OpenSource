import Foundation

// MARK: - MEGA65 Memory Map

/// MEGA65 mode as seen through the CPU's 16-bit window with the MEGA65 I/O
/// personality active. Registers follow the MEGA65 Chipset Reference; the
/// descriptions are our own wording. 28-bit addresses (color RAM at $FF80000,
/// Attic RAM) don't fit `MemoryMapEntry` and are only mentioned in text.
public enum MEGA65Reference {

    private static func entry(_ start: UInt16, _ end: UInt16?, _ name: String,
                              _ chip: C64Chip, _ description: String) -> MemoryMapEntry {
        MemoryMapEntry(address: start, endAddress: end, name: name, chip: chip,
                       description: description, bits: nil)
    }

    private static let mega65Only: [MemoryMapEntry] = [
        entry(0x0000, nil, "CPU Port Data Direction", .cpu45,
              "Direction of the CPU I/O port lines."),
        entry(0x0001, nil, "CPU I/O Port", .cpu45,
              "C64-style ROM and I/O banking."),
        entry(0x0800, 0x0FCF, "Screen Memory (MEGA65 mode)", .ram,
              "Default 80x25 text screen."),
        entry(0x2001, 0x9FFF, "BASIC 65 Program Area", .ram,
              "BASIC 65 program text starts at $2001."),
        entry(0xD02F, nil, "KEY Register", .vic4,
              "I/O personality knock. $47,$53 = MEGA65; $A5,$96 = VIC-III; $00 = C64."),
        entry(0xD030, nil, "VIC-III ROM Banking", .vic4,
              "Bit 0 CRAM2K, 1 EXTSYNC, 2 PAL, 3 ROM8, 4 ROMA, 5 ROMC, 6 CROM9, 7 ROME."),
        entry(0xD031, nil, "VIC-III Video Mode", .vic4,
              "Bit 0 INT, 1 MONO, 2 H1280, 3 V400, 4 BPM, 5 ATTR, 6 FAST, 7 H640 (80 columns)."),
        entry(0xD054, nil, "VIC-IV Control", .vic4,
              "Bit 0 CHR16, 1 FCLRLO, 2 FCLRHI, 4 sprite H640, 6 VFAST, 7 ALPHEN."),
        entry(0xD060, 0xD062, "Screen RAM Pointer", .vic4,
              "Address of screen memory (SCRNPTR)."),
        entry(0xD064, 0xD065, "Color RAM Pointer", .vic4,
              "Offset of the screen's data within color RAM (COLPTR)."),
        entry(0xD068, 0xD06A, "Character Set Pointer", .vic4,
              "Address of character data (CHARPTR)."),
        entry(0xD080, 0xD08F, "F011 Floppy Controller", .io,
              "Internal disk drive registers."),
        entry(0xD090, 0xD09F, "SD Card Controller", .io,
              "Available in the MEGA65 I/O personalities."),
        entry(0xD100, 0xD1FF, "Red Palette", .vic4,
              "Palette red values."),
        entry(0xD200, 0xD2FF, "Green Palette", .vic4,
              "Palette green values."),
        entry(0xD300, 0xD3FF, "Blue Palette", .vic4,
              "Palette blue values."),
        entry(0xD420, 0xD4FF, "Additional SIDs", .sid,
              "Further SID chips and their register images."),
        entry(0xD600, nil, "UART Data", .io,
              "Serial port data register."),
        entry(0xD610, nil, "ASCIIKEY", .io,
              "Next key in the typing queue as ASCII; write to consume it."),
        entry(0xD640, 0xD67F, "Hypervisor Traps", .io,
              "Write then NOP to call the hypervisor. MEGA65 I/O only."),
        entry(0xD700, nil, "DMA List Address Low / Trigger", .dma,
              "Writing starts the DMA job. Set $D701 and $D702 first."),
        entry(0xD701, nil, "DMA List Address High", .dma,
              "Bits 8-15 of the DMA list address."),
        entry(0xD702, nil, "DMA List Bank", .dma,
              "Bank of the DMA list."),
        entry(0xD703, nil, "DMA Options", .dma,
              "Bit 0 selects F018B list format."),
        entry(0xD704, nil, "DMA List Megabyte", .dma,
              "Megabyte of the DMA list address."),
        entry(0xD705, nil, "Enhanced DMA Trigger", .dma,
              "Sets the low address byte and starts an enhanced DMA job."),
        entry(0xD70E, nil, "DMA List Address Low (no trigger)", .dma,
              "Sets the low address byte without starting a job."),
        entry(0xD800, 0xDBFF, "Color RAM Window", .ram,
              "First 1K of color RAM. CRAM2K in $D030 extends it to $DFFF."),
        entry(0xE000, 0xFFF9, "KERNAL ROM / RAM", .kernal,
              "KERNAL when banked in; otherwise RAM."),
        entry(0xFFFA, 0xFFFB, "NMI Vector (hardware)", .kernal,
              "Hardware NMI vector."),
        entry(0xFFFC, 0xFFFD, "RESET Vector (hardware)", .kernal,
              "Hardware reset vector."),
        entry(0xFFFE, 0xFFFF, "IRQ Vector (hardware)", .kernal,
              "Hardware IRQ/BRK vector."),
    ]

    /// MEGA65 entries plus the VIC-II, SID and CIA registers it keeps compatible.
    public static let memoryMapEntries: [MemoryMapEntry] = {
        let all = mega65Only + C64Reference.vicRegisters + C64Reference.sidRegisters +
            C64Reference.cia1Registers + C64Reference.cia2Registers
        return all.sorted { $0.address < $1.address }
    }()
}
