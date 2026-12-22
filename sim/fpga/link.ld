/* The 8 KiB RAM of proofchip_soc, split in two halves. CODE holds the program
 * and the load image of .data; crt0.S copies that image to DATA at every start,
 * because a button reset does not reload the RAM. */
OUTPUT_ARCH(riscv)
ENTRY(_start)

MEMORY
{
    CODE (rwx) : ORIGIN = 0x0000, LENGTH = 4K
    DATA (rw)  : ORIGIN = 0x1000, LENGTH = 4K
}

SECTIONS
{
    .text   : { KEEP(*(.text.start)) *(.text .text.*) . = ALIGN(4); } > CODE
    .rodata : { *(.rodata .rodata.* .srodata .srodata.*) . = ALIGN(4); } > CODE
    .data   : ALIGN(4)
    {
        __data_start = .;
        *(.data .data.* .sdata .sdata.*)
        . = ALIGN(4);
        __data_end = .;
    } > DATA AT> CODE
    __data_load = LOADADDR(.data);
    .bss (NOLOAD) : ALIGN(4)
    {
        __bss_start = .;
        *(.bss .bss.* .sbss .sbss.* COMMON)
        . = ALIGN(4);
        __bss_end = .;
    } > DATA
    __stack_top = ORIGIN(DATA) + LENGTH(DATA);
    ASSERT(__stack_top == 0x2000, "stack top must be the end of the RAM")
    ASSERT((__data_load & 3) == 0, ".data load image is not word aligned")
    ASSERT(__bss_end + 1024 <= __stack_top, "less than 1 KiB left for the stack")
    /DISCARD/ : { *(.comment) *(.note .note.*) *(.eh_frame) *(.riscv.attributes) }
}
