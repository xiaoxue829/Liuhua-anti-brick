#!/system/bin/sh
# Liuhua防格机 v1.0-lite  频道: @vip_Liuhua
# 一句话原理：把 /system/bin/toybox 换成检查脚本，危险命令在入口处直接拒掉。
# 另配一个常驻进程负责只读锁和关键文件自愈，没了。

MODDIR=${0%/*}
[ -d "$MODDIR" ] || MODDIR=/data/adb/modules/antiwipe_guard
S=/data/adb/antiwipe_guard
ST=/dev/awg_st
LOG=$S/events.log
PIDF=$ST/daemon.pid

# ---- 开关（这里改，重启生效）----
KILL=1        # 拦到就把发起脚本一起杀
HARD_LOCK=1   # 内核只读锁
HEAL=1        # 关键文件被删自动补回
INTERVAL=2    # 自愈巡检间隔（秒）

# 关键文件：删了开不了机/解不了锁的那几个
CRITICAL="system/locksettings.db system/packages.xml system/packages.list system/users.xml"

case "$1" in
# ---------- 只读锁 ----------
lock)
  # /data 落在哪块盘，就别锁哪块（dm 卷会跟着底层盘一起变只读）
  UD=$(grep ' /data ' /proc/mounts 2>/dev/null | awk '{print $1; exit}')
  UD=$(readlink -f "$UD" 2>/dev/null) || UD=
  UD=${UD##*/}
  # dm 卷往上找一层物理盘
  [ -d "/sys/block/$UD/slaves" ] && UD="$UD $(ls /sys/block/$UD/slaves 2>/dev/null | tr '\n' ' ')"
  for D in /sys/block/sd* /sys/block/mmcblk* /sys/block/nvme* /sys/block/vd*; do
    N=${D##*/}
    case "$N" in *loop*|*zram*|*dm-*|*ram*) continue ;; esac
    case " $UD " in *" $N "*) continue ;; esac
    blockdev --setro "/dev/block/$N" 2>/dev/null
  done
  ;;

# ---------- 自愈 ----------
heal)
  for F in $CRITICAL; do
    T=$S/backup/$F; O=/data/$F
    [ -s "$T" ] || continue
    [ -s "$O" ] || { mkdir -p "${O%/*}"; cp -f "$T" "$O" && echo "restored $F"; }
    # 活着就顺手备份一份
    [ -s "$O" ] && mkdir -p "${T%/*}" && cp -f "$O" "$T" 2>/dev/null
  done
  ;;

# ---------- 常驻 ----------
run)
  echo $$ > "$PIDF"
  echo "[$(date '+%m-%d %H:%M')] 频道: @vip_Liuhua 守护启动" >> "$LOG"
  # 只读锁
  [ "$HARD_LOCK" = 1 ] && "$0" lock
  "$0" heal
  while true; do
    [ -f "$MODDIR/disable" ] && break
    # SELinux 被关了就拉回来
    [ "$(cat /sys/fs/selinux/enforce 2>/dev/null)" = 1 ] || printf 1 > /sys/fs/selinux/enforce 2>/dev/null
    # 只读锁被解了就补上
    [ "$HARD_LOCK" = 1 ] && "$0" lock
    [ "$HEAL" = 1 ] && "$0" heal
    sleep "$INTERVAL"
  done
  ;;

status)
  echo "守护: $(kill -0 "$(cat $PIDF 2>/dev/null)" 2>/dev/null && echo 运行中 || echo 停止)"
  echo "只读盘: $(grep -c ':ro$' /proc/mounts 2>/dev/null) / $(ls /sys/block/sd* /sys/block/vd* 2>/dev/null | wc -l)"
  echo "拦截记录: $(grep -c BLOCK $ST/wrap.log 2>/dev/null || echo 0) 条"
  ;;

*)  echo "用法: $0 {run|lock|heal|status}"; exit 1 ;;
esac
