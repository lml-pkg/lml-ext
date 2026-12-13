; tests/test_linux_x64.ll -- Linux x86_64 _start for lml-ext static test runner.

declare void @ext_linux_start(i64, ptr, ptr)

module asm ".text"
module asm ".globl _start"
module asm "_start:"
module asm "  movq (%rsp), %rdi"
module asm "  leaq 8(%rsp), %rsi"
module asm "  leaq 16(%rsp,%rdi,8), %rdx"
module asm "  andq $-16, %rsp"
module asm "  call ext_linux_start"
module asm "  ud2"
