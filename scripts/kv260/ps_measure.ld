ENTRY(_boot)
MEMORY { DDR (rwx) : ORIGIN = 0x00100000, LENGTH = 0x1FF00000 }
SECTIONS {
 .text : { *(.boot) *(.text*) *(.init) *(.fini) } > DDR
 .rodata : { *(.rodata*) } > DDR
 .data : { *(.data*) } > DDR
 .eh_frame : { *(.eh_frame*) } > DDR
 .mmu_tbl0 ALIGN(4096) : { *(.mmu_tbl0) } > DDR
 .mmu_tbl1 ALIGN(4096) : { *(.mmu_tbl1) } > DDR
 .mmu_tbl2 ALIGN(4096) : { *(.mmu_tbl2) } > DDR
 .bss (NOLOAD) : {
   __bss_start = .;
   __bss_start__ = .;
   __sbss_start = .;
   *(.sbss*)
   __sbss_end = .;
   *(.bss*) *(COMMON)
   __bss_end = .;
   __bss_end__ = .;
 } > DDR
 .heap (NOLOAD) : { . = ALIGN(16); _heap = .; . += 0x10000; _heap_end = .; } > DDR
 .stack (NOLOAD) : {
   . = ALIGN(16);
   _stack_end = .;
   . += 0x20000;
   _stack = .;
   __el3_stack = .;
 } > DDR
}
