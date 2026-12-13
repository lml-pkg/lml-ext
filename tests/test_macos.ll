; tests/test_macos.ll -- macOS -nostdlib entry for lml-ext tests.

declare void @lml_macos_save_startup(i32, ptr, ptr)
declare void @lml_exit(i32)
declare i32 @ext_test_run()

define dso_local void @test_ext_platform_extra() minsize optsize nounwind {
entry:
  ret void
}

define dso_local i32 @main(i32 %argc, ptr %argv, ptr %envp) minsize optsize nounwind {
entry:
  call void @lml_macos_save_startup(i32 %argc, ptr %argv, ptr %envp)
  %rc = call i32 @ext_test_run()
  call void @lml_exit(i32 %rc)
  unreachable
}
