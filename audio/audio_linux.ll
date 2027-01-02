; Native audio backend: linux.

%struct.LmlThread = type { ptr, i64, i32, i32 }
%struct.PollFd = type { i32, i16, i16 }
%struct.TimeSpec = type { i64, i64 }
%struct.LmlLinuxAudio = type {
  ptr,                ; 0: mix_cb
  ptr,                ; 1: user_ctx
  i32,                ; 2: rate
  i32,                ; 3: channels
  i32,                ; 4: stop_flag (atomic i32)
  i32,                ; 5: pad
  i64,                ; 6: child_pid (-1 if none)
  %struct.LmlThread   ; 7: worker thread
}

declare ptr @lml_alloc_zero(i64)
declare void @lml_free(ptr)
declare void @lml_exit(i32)
declare ptr @lml_os_envp()
declare i64 @lml_linux_syscall1_by_id(i32, i64)
declare i64 @lml_linux_syscall2_by_id(i32, i64, i64)
declare i64 @lml_linux_syscall3_by_id(i32, i64, i64, i64)
declare i64 @lml_linux_syscall4_by_id(i32, i64, i64, i64, i64)
declare i64 @lml_linux_syscall5_by_id(i32, i64, i64, i64, i64, i64)
declare void @llvm.memcpy.p0.p0.i64(ptr, ptr, i64, i1 immarg)
declare i32 @lml_thread_spawn(ptr, ptr, ptr, i64)
declare void @lml_thread_join(ptr)
declare i64 @lml_linux_sys_ppoll(i64, i64, i64, i64, i64)
declare i64 @lml_linux_sys_fcntl(i64, i64, i64)
declare hidden i64 @lml_pipe_sigmask(i64, ptr, ptr) nounwind
declare hidden i64 @lml_pipe_pending(ptr) nounwind
declare hidden i64 @lml_pipe_consume(ptr, ptr) nounwind

@s_devnull      = private unnamed_addr constant [10 x i8] c"/dev/null\00", align 1
@s_dash         = private unnamed_addr constant [2 x i8]  c"-\00", align 1
@s_pwcat_path   = private unnamed_addr constant [16 x i8] c"/usr/bin/pw-cat\00", align 1
@s_pw_playback  = private unnamed_addr constant [11 x i8] c"--playback\00", align 1
@s_pw_format    = private unnamed_addr constant [9 x i8]  c"--format\00", align 1
@s_pw_s16       = private unnamed_addr constant [4 x i8]  c"s16\00", align 1
@s_pw_rate      = private unnamed_addr constant [7 x i8]  c"--rate\00", align 1
@s_pw_channels  = private unnamed_addr constant [11 x i8] c"--channels\00", align 1
@s_paplay_path  = private unnamed_addr constant [16 x i8] c"/usr/bin/paplay\00", align 1
@s_pa_raw       = private unnamed_addr constant [6 x i8]  c"--raw\00", align 1
@s_pa_fmt       = private unnamed_addr constant [15 x i8] c"--format=s16le\00", align 1
@s_pa_rate_pfx  = private unnamed_addr constant [8 x i8]  c"--rate=\00", align 1
@s_pa_ch_pfx    = private unnamed_addr constant [12 x i8] c"--channels=\00", align 1
@s_aplay_path   = private unnamed_addr constant [15 x i8] c"/usr/bin/aplay\00", align 1
@s_ap_q         = private unnamed_addr constant [3 x i8]  c"-q\00", align 1
@s_ap_f         = private unnamed_addr constant [3 x i8]  c"-f\00", align 1
@s_ap_s16le     = private unnamed_addr constant [7 x i8]  c"S16_LE\00", align 1
@s_ap_r         = private unnamed_addr constant [3 x i8]  c"-r\00", align 1
@s_ap_c         = private unnamed_addr constant [3 x i8]  c"-c\00", align 1
@s_ap_t         = private unnamed_addr constant [3 x i8]  c"-t\00", align 1
@s_ap_raw       = private unnamed_addr constant [4 x i8]  c"raw\00", align 1

define internal i32 @u32_to_cstr(i32 %val, ptr captures(none) %out) nounwind {
entry:
  %tmp = alloca [16 x i8], align 1
  %is0 = icmp eq i32 %val, 0
  br i1 %is0, label %ret_zero, label %div_loop
ret_zero:
  store i8 48, ptr %out, align 1
  %p1 = getelementptr i8, ptr %out, i64 1
  store i8 0, ptr %p1, align 1
  ret i32 1
div_loop:
  %v = phi i32 [ %val, %entry ], [ %vq, %div_loop ]
  %cnt = phi i32 [ 0, %entry ], [ %cnt1, %div_loop ]
  %vr = urem i32 %v, 10
  %vq = udiv i32 %v, 10
  %vr8 = trunc i32 %vr to i8
  %ch = add i8 %vr8, 48
  %c64 = zext i32 %cnt to i64
  %tp = getelementptr [16 x i8], ptr %tmp, i64 0, i64 %c64
  store i8 %ch, ptr %tp, align 1
  %cnt1 = add i32 %cnt, 1
  %more = icmp ne i32 %vq, 0
  br i1 %more, label %div_loop, label %rev_loop
rev_loop:
  %ri = phi i32 [ 0, %div_loop ], [ %ri1, %rev_loop ]
  %src_idx = sub i32 %cnt1, 1
  %src_i = sub i32 %src_idx, %ri
  %si64 = zext i32 %src_i to i64
  %ri64 = zext i32 %ri to i64
  %sp = getelementptr [16 x i8], ptr %tmp, i64 0, i64 %si64
  %dp = getelementptr i8, ptr %out, i64 %ri64
  %c = load i8, ptr %sp, align 1
  store i8 %c, ptr %dp, align 1
  %ri1 = add i32 %ri, 1
  %rmore = icmp slt i32 %ri1, %cnt1
  br i1 %rmore, label %rev_loop, label %finish
finish:
  %end64 = zext i32 %cnt1 to i64
  %ep = getelementptr i8, ptr %out, i64 %end64
  store i8 0, ptr %ep, align 1
  ret i32 %cnt1
}

define internal void @linux_audio_worker(ptr %arg) nounwind {
entry:
  %in_pipe = alloca [2 x i32], align 4
  %err_pipe = alloca [2 x i32], align 4
  %rate_str = alloca [16 x i8], align 1
  %ch_str = alloca [16 x i8], align 1
  %pa_rate = alloca [32 x i8], align 1
  %pa_ch = alloca [32 x i8], align 1
  %argv = alloca [14 x ptr], align 8
  %empty_env = alloca [1 x ptr], align 8
  %err_byte = alloca i8, align 1
  %wstatus = alloca i32, align 4
  %pfd = alloca %struct.PollFd, align 4
  %ts = alloca %struct.TimeSpec, align 8
  %sig_set = alloca i64, align 8
  %sig_old = alloca i64, align 8
  %sig_pend = alloca i64, align 8
  %sig_zero = alloca [2 x i64], align 8

  %cb_p = getelementptr %struct.LmlLinuxAudio, ptr %arg, i64 0, i32 0
  %ctx_p = getelementptr %struct.LmlLinuxAudio, ptr %arg, i64 0, i32 1
  %rate_p = getelementptr %struct.LmlLinuxAudio, ptr %arg, i64 0, i32 2
  %ch_p = getelementptr %struct.LmlLinuxAudio, ptr %arg, i64 0, i32 3
  %stop_p = getelementptr %struct.LmlLinuxAudio, ptr %arg, i64 0, i32 4
  %pid_p = getelementptr %struct.LmlLinuxAudio, ptr %arg, i64 0, i32 6

  %mix_cb = load ptr, ptr %cb_p, align 8
  %user_ctx = load ptr, ptr %ctx_p, align 8
  %rate = load i32, ptr %rate_p, align 4
  %channels = load i32, ptr %ch_p, align 4

  ; Format rate and channels strings
  %rl = call i32 @u32_to_cstr(i32 %rate, ptr %rate_str)
  %cl = call i32 @u32_to_cstr(i32 %channels, ptr %ch_str)
  ; "--rate=<rate>"
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %pa_rate, ptr align 1 @s_pa_rate_pfx, i64 7, i1 false)
  %pr_dst = getelementptr [32 x i8], ptr %pa_rate, i64 0, i64 7
  %rl1 = add i32 %rl, 1
  %rl1_64 = zext i32 %rl1 to i64
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %pr_dst, ptr align 1 %rate_str, i64 %rl1_64, i1 false)
  ; "--channels=<ch>"
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %pa_ch, ptr align 1 @s_pa_ch_pfx, i64 11, i1 false)
  %pc_dst = getelementptr [32 x i8], ptr %pa_ch, i64 0, i64 11
  %cl1 = add i32 %cl, 1
  %cl1_64 = zext i32 %cl1 to i64
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %pc_dst, ptr align 1 %ch_str, i64 %cl1_64, i1 false)

  ; Open in_pipe and err_pipe with O_CLOEXEC (524288)
  %ip_i = ptrtoint ptr %in_pipe to i64
  %ep_i = ptrtoint ptr %err_pipe to i64
  %r1 = call i64 @lml_linux_syscall2_by_id(i32 17, i64 %ip_i, i64 524288)
  %ok1 = icmp eq i64 %r1, 0
  br i1 %ok1, label %mk_ep, label %done

mk_ep:
  %r2 = call i64 @lml_linux_syscall2_by_id(i32 17, i64 %ep_i, i64 524288)
  %ok2 = icmp eq i64 %r2, 0
  br i1 %ok2, label %do_clone, label %fail_ip

do_clone:
  %in_rd32 = load i32, ptr %in_pipe, align 4
  %in_wr_p = getelementptr [2 x i32], ptr %in_pipe, i64 0, i64 1
  %in_wr32 = load i32, ptr %in_wr_p, align 4
  %err_rd32 = load i32, ptr %err_pipe, align 4
  %err_wr_p = getelementptr [2 x i32], ptr %err_pipe, i64 0, i64 1
  %err_wr32 = load i32, ptr %err_wr_p, align 4
  %in_rd = sext i32 %in_rd32 to i64
  %in_wr = sext i32 %in_wr32 to i64
  %err_rd = sext i32 %err_rd32 to i64
  %err_wr = sext i32 %err_wr32 to i64

  ; Fork via clone(SIGCHLD=17, 0, 0, 0, 0)
  %pid = call i64 @lml_linux_syscall5_by_id(i32 6, i64 17, i64 0, i64 0, i64 0, i64 0)
  %cl_err = icmp slt i64 %pid, 0
  br i1 %cl_err, label %fail_both_pipes, label %chk_child

chk_child:
  %is_child = icmp eq i64 %pid, 0
  br i1 %is_child, label %child, label %parent

child:
  %c1 = call i64 @lml_linux_syscall1_by_id(i32 2, i64 %in_wr)
  %c2 = call i64 @lml_linux_syscall1_by_id(i32 2, i64 %err_rd)
  %in_is0 = icmp eq i64 %in_rd, 0
  br i1 %in_is0, label %in_clr_ce, label %in_dup3
in_clr_ce:
  %f0 = call i64 @lml_linux_sys_fcntl(i64 0, i64 2, i64 0) ; F_SETFD=2, 0
  br label %redir_null
in_dup3:
  %d0 = call i64 @lml_linux_syscall3_by_id(i32 16, i64 %in_rd, i64 0, i64 0)
  %d0_bad = icmp slt i64 %d0, 0
  br i1 %d0_bad, label %child_fail, label %redir_null

redir_null:
  %dn_i = ptrtoint ptr @s_devnull to i64
  %nfd = call i64 @lml_linux_syscall4_by_id(i32 13, i64 -100, i64 %dn_i, i64 524289, i64 0)
  %nfd_ok = icmp sge i64 %nfd, 0
  br i1 %nfd_ok, label %do_null_dups, label %try_execs
do_null_dups:
  %n_is1 = icmp eq i64 %nfd, 1
  br i1 %n_is1, label %n1_clr, label %n1_dup
n1_clr:
  %fn1 = call i64 @lml_linux_sys_fcntl(i64 1, i64 2, i64 0)
  br label %n2_chk
n1_dup:
  %dn1 = call i64 @lml_linux_syscall3_by_id(i32 16, i64 %nfd, i64 1, i64 0)
  br label %n2_chk
n2_chk:
  %n_is2 = icmp eq i64 %nfd, 2
  br i1 %n_is2, label %n2_clr, label %n2_dup
n2_clr:
  %fn2 = call i64 @lml_linux_sys_fcntl(i64 2, i64 2, i64 0)
  br label %try_execs
n2_dup:
  %dn2 = call i64 @lml_linux_syscall3_by_id(i32 16, i64 %nfd, i64 2, i64 0)
  br label %try_execs

try_execs:
  store ptr null, ptr %empty_env, align 8
  %env0 = call ptr @lml_os_envp()
  %env_null = icmp eq ptr %env0, null
  %env_use = select i1 %env_null, ptr %empty_env, ptr %env0
  %ev_i = ptrtoint ptr %env_use to i64
  %av_i = ptrtoint ptr %argv to i64

  ; 1) Try /usr/bin/pw-cat --playback --format s16 --rate <rate> --channels <ch> -
  %a0 = getelementptr [14 x ptr], ptr %argv, i64 0, i64 0
  %a1 = getelementptr [14 x ptr], ptr %argv, i64 0, i64 1
  %a2 = getelementptr [14 x ptr], ptr %argv, i64 0, i64 2
  %a3 = getelementptr [14 x ptr], ptr %argv, i64 0, i64 3
  %a4 = getelementptr [14 x ptr], ptr %argv, i64 0, i64 4
  %a5 = getelementptr [14 x ptr], ptr %argv, i64 0, i64 5
  %a6 = getelementptr [14 x ptr], ptr %argv, i64 0, i64 6
  %a7 = getelementptr [14 x ptr], ptr %argv, i64 0, i64 7
  %a8 = getelementptr [14 x ptr], ptr %argv, i64 0, i64 8
  %a9 = getelementptr [14 x ptr], ptr %argv, i64 0, i64 9
  %a10 = getelementptr [14 x ptr], ptr %argv, i64 0, i64 10
  %a11 = getelementptr [14 x ptr], ptr %argv, i64 0, i64 11
  store ptr @s_pwcat_path, ptr %a0, align 8
  store ptr @s_pw_playback, ptr %a1, align 8
  store ptr @s_pw_format, ptr %a2, align 8
  store ptr @s_pw_s16, ptr %a3, align 8
  store ptr @s_pw_rate, ptr %a4, align 8
  store ptr %rate_str, ptr %a5, align 8
  store ptr @s_pw_channels, ptr %a6, align 8
  store ptr %ch_str, ptr %a7, align 8
  store ptr @s_dash, ptr %a8, align 8
  store ptr null, ptr %a9, align 8
  %pw_i = ptrtoint ptr @s_pwcat_path to i64
  %ex1 = call i64 @lml_linux_syscall3_by_id(i32 7, i64 %pw_i, i64 %av_i, i64 %ev_i)

  ; 2) Fallback /usr/bin/paplay --raw --format=s16le --rate=<rate> --channels=<ch>
  store ptr @s_paplay_path, ptr %a0, align 8
  store ptr @s_pa_raw, ptr %a1, align 8
  store ptr @s_pa_fmt, ptr %a2, align 8
  store ptr %pa_rate, ptr %a3, align 8
  store ptr %pa_ch, ptr %a4, align 8
  store ptr null, ptr %a5, align 8
  %pa_i = ptrtoint ptr @s_paplay_path to i64
  %ex2 = call i64 @lml_linux_syscall3_by_id(i32 7, i64 %pa_i, i64 %av_i, i64 %ev_i)

  ; 3) Fallback /usr/bin/aplay -q -f S16_LE -r <rate> -c <ch> -t raw -
  store ptr @s_aplay_path, ptr %a0, align 8
  store ptr @s_ap_q, ptr %a1, align 8
  store ptr @s_ap_f, ptr %a2, align 8
  store ptr @s_ap_s16le, ptr %a3, align 8
  store ptr @s_ap_r, ptr %a4, align 8
  store ptr %rate_str, ptr %a5, align 8
  store ptr @s_ap_c, ptr %a6, align 8
  store ptr %ch_str, ptr %a7, align 8
  store ptr @s_ap_t, ptr %a8, align 8
  store ptr @s_ap_raw, ptr %a9, align 8
  store ptr @s_dash, ptr %a10, align 8
  store ptr null, ptr %a11, align 8
  %ap_i = ptrtoint ptr @s_aplay_path to i64
  %ex3 = call i64 @lml_linux_syscall3_by_id(i32 7, i64 %ap_i, i64 %av_i, i64 %ev_i)
  br label %child_fail

child_fail:
  store i8 1, ptr %err_byte, align 1
  %eb_i = ptrtoint ptr %err_byte to i64
  %ew = call i64 @lml_linux_syscall3_by_id(i32 1, i64 %err_wr, i64 %eb_i, i64 1)
  call void @lml_exit(i32 127)
  unreachable

parent:
  %p1 = call i64 @lml_linux_syscall1_by_id(i32 2, i64 %in_rd)
  %p2 = call i64 @lml_linux_syscall1_by_id(i32 2, i64 %err_wr)
  br label %rd_exec
rd_exec:
  %eb_pi = ptrtoint ptr %err_byte to i64
  %es = call i64 @lml_linux_syscall3_by_id(i32 0, i64 %err_rd, i64 %eb_pi, i64 1)
  %es_ei = icmp eq i64 %es, -4
  br i1 %es_ei, label %rd_exec, label %exec_checked

exec_checked:
  %p3 = call i64 @lml_linux_syscall1_by_id(i32 2, i64 %err_rd)
  %exec_ok = icmp eq i64 %es, 0
  br i1 %exec_ok, label %alloc_pcm, label %close_and_reap

alloc_pcm:
  store i64 %pid, ptr %pid_p, align 8
  %chunk_bytes = mul i32 2048, %channels ; 1024 frames * channels * 2 bytes
  %cb64 = zext i32 %chunk_bytes to i64
  %pcm = call ptr @lml_alloc_zero(i64 %cb64)
  %pcm_ok = icmp ne ptr %pcm, null
  br i1 %pcm_ok, label %mix_prep, label %close_and_reap

mix_prep:
  %pf0 = getelementptr %struct.PollFd, ptr %pfd, i64 0, i32 0
  %pf1 = getelementptr %struct.PollFd, ptr %pfd, i64 0, i32 1
  %pf2 = getelementptr %struct.PollFd, ptr %pfd, i64 0, i32 2
  %ts0 = getelementptr %struct.TimeSpec, ptr %ts, i64 0, i32 0
  %ts1 = getelementptr %struct.TimeSpec, ptr %ts, i64 0, i32 1
  %pfd_i = ptrtoint ptr %pfd to i64
  %ts_i = ptrtoint ptr %ts to i64
  br label %mix_loop

mix_loop:
  %st = load atomic i32, ptr %stop_p acquire, align 4
  %should_stop = icmp ne i32 %st, 0
  br i1 %should_stop, label %free_pcm, label %do_mix

do_mix:
  call void %mix_cb(ptr %user_ctx, ptr %pcm, i32 1024, i32 %rate, i32 %channels)
  br label %write_loop

write_loop:
  %woff = phi i32 [ 0, %do_mix ], [ %woff_n, %w_adv ], [ %woff, %w_retry ]
  %wdone = icmp sge i32 %woff, %chunk_bytes
  br i1 %wdone, label %mix_loop, label %w_chk_stop

w_chk_stop:
  %st2 = load atomic i32, ptr %stop_p acquire, align 4
  %stop2 = icmp ne i32 %st2, 0
  br i1 %stop2, label %free_pcm, label %w_poll

w_poll:
  store i32 %in_wr32, ptr %pf0, align 4
  store i16 4, ptr %pf1, align 2 ; POLLOUT
  store i16 0, ptr %pf2, align 2
  store i64 0, ptr %ts0, align 8
  store i64 50000000, ptr %ts1, align 8 ; 50 ms
  %wpr = call i64 @lml_linux_sys_ppoll(i64 %pfd_i, i64 1, i64 %ts_i, i64 0, i64 8)
  %wp_ei = icmp eq i64 %wpr, -4
  %wp_to = icmp eq i64 %wpr, 0
  %wp_rep = or i1 %wp_ei, %wp_to
  br i1 %wp_rep, label %w_retry, label %w_chk_pr
w_retry:
  br label %write_loop
w_chk_pr:
  %wp_pos = icmp sgt i64 %wpr, 0
  br i1 %wp_pos, label %w_chk_rev, label %free_pcm
w_chk_rev:
  %wrev = load i16, ptr %pf2, align 2
  %wbad = and i16 %wrev, 56 ; POLLERR | POLLHUP | POLLNVAL
  %has_bad = icmp ne i16 %wbad, 0
  br i1 %has_bad, label %free_pcm, label %w_do
w_do:
  ; Mask SIGPIPE around the raw pipe write to avoid killing the process on backend exit.
  store i64 4096, ptr %sig_set, align 8
  %sm_rc = call i64 @lml_pipe_sigmask(i64 0, ptr %sig_set, ptr %sig_old)
  %sm_ok = icmp eq i64 %sm_rc, 0
  br i1 %sm_ok, label %w_pend, label %free_pcm
w_pend:
  store i64 0, ptr %sig_pend, align 8
  %sp_rc = call i64 @lml_pipe_pending(ptr %sig_pend)
  %sp_ok = icmp eq i64 %sp_rc, 0
  br i1 %sp_ok, label %w_sys, label %w_restore_abort
w_restore_abort:
  %sr_ab = call i64 @lml_pipe_sigmask(i64 2, ptr %sig_old, ptr null)
  br label %free_pcm
w_sys:
  %sp_bits = load i64, ptr %sig_pend, align 8
  %sp_bit = and i64 %sp_bits, 4096
  %sig_fresh = icmp eq i64 %sp_bit, 0
  %wo64 = zext i32 %woff to i64
  %wp = getelementptr i8, ptr %pcm, i64 %wo64
  %wpi = ptrtoint ptr %wp to i64
  %wrem = sub i32 %chunk_bytes, %woff
  %wr64 = zext i32 %wrem to i64
  %wn = call i64 @lml_linux_syscall3_by_id(i32 1, i64 %in_wr, i64 %wpi, i64 %wr64)
  %is_epipe = icmp eq i64 %wn, -32
  %drain_sig = and i1 %is_epipe, %sig_fresh
  br i1 %drain_sig, label %w_consume_sig, label %w_restore_sig
w_consume_sig:
  store [2 x i64] zeroinitializer, ptr %sig_zero, align 8
  %sc_rc = call i64 @lml_pipe_consume(ptr %sig_set, ptr %sig_zero)
  %sc_ei = icmp eq i64 %sc_rc, -4
  br i1 %sc_ei, label %w_consume_sig, label %w_restore_sig
w_restore_sig:
  %sr_ok = call i64 @lml_pipe_sigmask(i64 2, ptr %sig_old, ptr null)
  %sr_good = icmp eq i64 %sr_ok, 0
  br i1 %sr_good, label %w_chk_ei, label %free_pcm
w_chk_ei:
  %wn_ei = icmp eq i64 %wn, -4
  br i1 %wn_ei, label %w_retry, label %w_chk_n
w_chk_n:
  %wn_pos = icmp sgt i64 %wn, 0
  br i1 %wn_pos, label %w_adv, label %free_pcm
w_adv:
  %wn32 = trunc i64 %wn to i32
  %woff_n = add i32 %woff, %wn32
  br label %write_loop

free_pcm:
  call void @lml_free(ptr %pcm)
  br label %close_and_reap

close_and_reap:
  %cpw = call i64 @lml_linux_syscall1_by_id(i32 2, i64 %in_wr)
  store i32 0, ptr %wstatus, align 4
  %ws_i = ptrtoint ptr %wstatus to i64
  br label %reap_loop
reap_loop:
  ; sys 8 = wait4(pid, &wstatus, 0, NULL)
  %wr = call i64 @lml_linux_syscall4_by_id(i32 8, i64 %pid, i64 %ws_i, i64 0, i64 0)
  %wr_ei = icmp eq i64 %wr, -4
  br i1 %wr_ei, label %reap_loop, label %reap_done
reap_done:
  store i64 -1, ptr %pid_p, align 8
  br label %done

fail_both_pipes:
  %ce1 = call i64 @lml_linux_syscall1_by_id(i32 2, i64 %err_rd)
  %ce2 = call i64 @lml_linux_syscall1_by_id(i32 2, i64 %err_wr)
  br label %fail_ip

fail_ip:
  %fi0 = load i32, ptr %in_pipe, align 4
  %fi1_p = getelementptr [2 x i32], ptr %in_pipe, i64 0, i64 1
  %fi1 = load i32, ptr %fi1_p, align 4
  %fi0_64 = sext i32 %fi0 to i64
  %fi1_64 = sext i32 %fi1 to i64
  %ci1 = call i64 @lml_linux_syscall1_by_id(i32 2, i64 %fi0_64)
  %ci2 = call i64 @lml_linux_syscall1_by_id(i32 2, i64 %fi1_64)
  br label %done

done:
  ret void
}

; API: Start a worker calling mix(ctx,pcm16,frames,rate,channels) with 1 to 8 channels. Returns an owned handle or null; unavailable on macOS.
define dso_local ptr @lml_audio_start(ptr %mix_cb, ptr %user_ctx, i32 %rate, i32 %channels) nounwind {
entry:
  %bad_cb = icmp eq ptr %mix_cb, null
  %bad_r = icmp sle i32 %rate, 0
  %bad_c0 = icmp sle i32 %channels, 0
  %bad_c1 = icmp sgt i32 %channels, 8
  %bad0 = or i1 %bad_cb, %bad_r
  %bad1 = or i1 %bad_c0, %bad_c1
  %bad = or i1 %bad0, %bad1
  br i1 %bad, label %ret_null, label %alloc_st

alloc_st:
  %st = call ptr @lml_alloc_zero(i64 64)
  %ok = icmp ne ptr %st, null
  br i1 %ok, label %init_st, label %ret_null

init_st:
  %f0 = getelementptr %struct.LmlLinuxAudio, ptr %st, i64 0, i32 0
  %f1 = getelementptr %struct.LmlLinuxAudio, ptr %st, i64 0, i32 1
  %f2 = getelementptr %struct.LmlLinuxAudio, ptr %st, i64 0, i32 2
  %f3 = getelementptr %struct.LmlLinuxAudio, ptr %st, i64 0, i32 3
  %f4 = getelementptr %struct.LmlLinuxAudio, ptr %st, i64 0, i32 4
  %f6 = getelementptr %struct.LmlLinuxAudio, ptr %st, i64 0, i32 6
  %f7 = getelementptr %struct.LmlLinuxAudio, ptr %st, i64 0, i32 7
  store ptr %mix_cb, ptr %f0, align 8
  store ptr %user_ctx, ptr %f1, align 8
  store i32 %rate, ptr %f2, align 4
  store i32 %channels, ptr %f3, align 4
  store atomic i32 0, ptr %f4 release, align 4
  store i64 -1, ptr %f6, align 8
  %sp = call i32 @lml_thread_spawn(ptr %f7, ptr @linux_audio_worker, ptr %st, i64 262144)
  %sp_ok = icmp ne i32 %sp, 0
  br i1 %sp_ok, label %ret_st, label %fail_free

ret_st:
  ret ptr %st

fail_free:
  call void @lml_free(ptr %st)
  br label %ret_null

ret_null:
  ret ptr null
}

; API: Stop and join the worker and release its handle, or ignore null. Never call inside the mixer.
define dso_local void @lml_audio_stop(ptr %handle) nounwind {
entry:
  %wstatus = alloca i32, align 4
  %is_null = icmp eq ptr %handle, null
  br i1 %is_null, label %done, label %do_stop

do_stop:
  %f4 = getelementptr %struct.LmlLinuxAudio, ptr %handle, i64 0, i32 4
  %f6 = getelementptr %struct.LmlLinuxAudio, ptr %handle, i64 0, i32 6
  %f7 = getelementptr %struct.LmlLinuxAudio, ptr %handle, i64 0, i32 7
  store atomic i32 1, ptr %f4 release, align 4
  call void @lml_thread_join(ptr %f7)
  %pid = load i64, ptr %f6, align 8
  %has_pid = icmp sgt i64 %pid, 0
  br i1 %has_pid, label %reap, label %free_st

reap:
  store i32 0, ptr %wstatus, align 4
  %ws_i = ptrtoint ptr %wstatus to i64
  br label %reap_loop
reap_loop:
  %wr = call i64 @lml_linux_syscall4_by_id(i32 8, i64 %pid, i64 %ws_i, i64 0, i64 0)
  %ei = icmp eq i64 %wr, -4
  br i1 %ei, label %reap_loop, label %free_st

free_st:
  call void @lml_free(ptr %handle)
  br label %done

done:
  ret void
}
