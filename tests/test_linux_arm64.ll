; tests/test_linux_arm64.ll -- Linux aarch64 _start for lml-ext static test runner.

declare void @ext_linux_start(i64, ptr, ptr)

module asm ".text"
module asm ".globl _start"
module asm "_start:"
module asm "  ldr x0, [sp]"
module asm "  add x1, sp, #8"
module asm "  add x2, x1, x0, lsl #3"
module asm "  add x2, x2, #8"
module asm "  mov x29, #0"
module asm "  mov x30, #0"
module asm "  bl ext_linux_start"
module asm "  brk #0"
