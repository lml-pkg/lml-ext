; tests/test_macos.ll -- macOS -nostdlib entry for lml-ext tests.

declare void @lml_macos_save_startup(i32, ptr, ptr)
declare void @lml_exit(i32)
declare i32 @ext_test_run()

declare void @lml_test_record(ptr, i32)
declare ptr @lml_window_open(ptr, i32, i32, i32, i32)
declare void @lml_window_close(ptr)
declare ptr @lml_audio_start(ptr, ptr, i32, i32)
declare void @lml_audio_stop(ptr)
declare void @llvm.memset.p0.i64(ptr, i8, i64, i1 immarg)

@no_window = private constant [20 x i8] c"macos/window_absent\00"
@no_output = private constant [19 x i8] c"macos/audio_absent\00"

define internal void @silence(ptr %ctx, ptr captures(none) %pcm, i32 %frames, i32 %rate, i32 %channels) nounwind memory(argmem: write) {
entry:
  %samples = mul i32 %frames, %channels
  %count = zext i32 %samples to i64
  %bytes = shl i64 %count, 1
  call void @llvm.memset.p0.i64(ptr %pcm, i8 0, i64 %bytes, i1 false)
  ret void
}

; Valid inputs distinguish unsupported backends from argument rejection.
define dso_local void @test_ext_platform_extra() nounwind {
entry:
  %win = call ptr @lml_window_open(ptr @no_window, i32 128, i32 96, i32 1, i32 1)
  call void @lml_window_close(ptr %win)
  %absent = icmp eq ptr %win, null
  %w = zext i1 %absent to i32
  call void @lml_test_record(ptr @no_window, i32 %w)
  %audio = call ptr @lml_audio_start(ptr @silence, ptr null, i32 48000, i32 2)
  call void @lml_audio_stop(ptr %audio)
  %unsupported = icmp eq ptr %audio, null
  %a = zext i1 %unsupported to i32
  call void @lml_test_record(ptr @no_output, i32 %a)
  ret void
}

define dso_local i32 @main(i32 %argc, ptr %argv, ptr %envp) nounwind {
entry:
  call void @lml_macos_save_startup(i32 %argc, ptr %argv, ptr %envp)
  %rc = call i32 @ext_test_run()
  call void @lml_exit(i32 %rc)
  unreachable
}
