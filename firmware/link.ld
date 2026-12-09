OUTPUT_ARCH(riscv)
ENTRY(_start)

MEMORY
{
    /* Must match RAM_ADDR_WIDTH in const.sv: 2^14 words = 64 KiB */
    RAM (rwx) : ORIGIN = 0x00000000, LENGTH = 64K
}

STACK_SIZE = 1K;

SECTIONS
{
    /* _start must be the first instruction: the CPU boots at PC = 0 */
    .text.start : {
        KEEP(*(.text.start))
    } > RAM

    /* Data read by the PPU: it can only address the low 16 KiB */
    .ppu_data : ALIGN(4) {
        KEEP(*(.ppu_data .ppu_data.*))
        __ppu_data_end = .;
    } > RAM
    ASSERT(__ppu_data_end <= 0x4000, "PPU data does not fit in the PPU-addressable 16 KiB")

    .text : ALIGN(4) {
        *(.text .text.*)
    } > RAM

    .rodata : ALIGN(4) {
        *(.srodata .srodata.*)
        *(.rodata .rodata.*)
    } > RAM

    /* Everything runs from RAM preloaded by $readmemh, so .data needs no copy */
    .data : ALIGN(4) {
        __global_pointer$ = . + 0x800;
        *(.sdata .sdata.*)
        *(.data .data.*)
    } > RAM

    .bss (NOLOAD) : ALIGN(4) {
        __bss_start = .;
        *(.sbss .sbss.*)
        *(.bss .bss.*)
        *(COMMON)
        . = ALIGN(4);
        __bss_end = .;
    } > RAM

    __stack_top = ORIGIN(RAM) + LENGTH(RAM);
    ASSERT(__bss_end <= __stack_top - STACK_SIZE, "firmware + stack do not fit in RAM")

    /* No unwinder on this target; keep these out of the image */
    /DISCARD/ : {
        *(.eh_frame) *(.eh_frame_hdr)
        *(.comment)
    }
}
