; tests/test_linux.ll -- Static zero-libc Linux entry for lml-ext tests.

declare void @lml_linux_save_startup(i64, ptr, ptr)
declare void @lml_exit(i32)
declare i32 @ext_test_run()

%struct.LmlPlyMesh = type { i32, i32, ptr, ptr, ptr, ptr }
declare i32 @lml_ply_write_file(ptr, ptr)
declare void @lml_test_record(ptr, i32)
@full = private constant [10 x i8] c"/dev/full\00"
@label = private constant [16 x i8] c"ply/write_error\00"
@vertices = private constant [9 x float] [float 0.0, float 0.0, float 0.0, float 1.0, float 0.0, float 0.0, float 0.0, float 1.0, float 0.0]
@face = private constant [3 x i32] [i32 0, i32 1, i32 2]
@mesh = private constant %struct.LmlPlyMesh {i32 3, i32 1, ptr @vertices, ptr null, ptr null, ptr @face}

define dso_local void @test_ext_platform_extra() nounwind {
entry:
  ; A negative transfer status must propagate as a failed mesh write.
  %wr = call i32 @lml_ply_write_file(ptr @full, ptr @mesh)
  %failed = icmp eq i32 %wr, 0
  %pass = zext i1 %failed to i32
  call void @lml_test_record(ptr @label, i32 %pass)
  ret void
}

define dso_local void @ext_linux_start(i64 %argc, ptr %argv, ptr %envp) nounwind {
entry:
  call void @lml_linux_save_startup(i64 %argc, ptr %argv, ptr %envp)
  %rc = call i32 @ext_test_run()
  call void @lml_exit(i32 %rc)
  unreachable
}
