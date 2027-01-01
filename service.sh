#!/system/bin/sh
#
# Liuhua防格机 v2.1  频道: @vip_Liuhua
# 起因是网上那些"一键格机"脚本把朋友们的机子清空了，救不回来。
# 参考了游龙、antiformat、antiwipe 的思路，谢过。
# 拦截分三层：命令入口、内核 ro、事件补救。
#

case "$0" in
  */*) MODDIR=$(cd "${0%/*}" 2>/dev/null && pwd) || MODDIR=/data/adb/modules/antiwipe_guard ;;
  *)   MODDIR=$(pwd) ;;
esac
S=/data/adb/antiwipe_guard
LOG=$S/events.log
BK=$S/backup
CAN=$S/canary
PIDF=$S/daemon.pid
SUPF=$S/supervisor.pid
INOF=$S/inotify.pid
WDF=$S/watchdog.pid
PROT=$S/protected.dev
CANFILE=$CAN/.keep
CFG=$S/config
QUAR=$S/quarantine
TITLE='Liuhua防格机'
export LIUHUA_INTERNAL=1
RT=/dev/awg_rt.sh
ST_TMP=/dev/awg_st
DISCONF=$ST_TMP/allow_until

# 默认开关，/data/adb/antiwipe_guard/config 里可以改
KILL=1
HARD_LOCK=1
NOTIFY=1
SCAN_CMD=1
SCAN_FD=1
HEAL=1
QUARANTINE=1
INTERVAL=1
POWER_SAVE=0

# 危险特征串，guard.sh 里也有一份，改的时候两边一起改
DANGER='(/dev/block|/dev/disk|/dev/sd[a-z]|/dev/mmcblk|/dev/nvme|/dev/mtd|mkfs|mke2fs|mkswap|wipefs|blkdiscard|fstrim|sgdisk|gdisk|parted|fdisk|sfdisk|cfdisk|(^|[;&|(][[:space:]]*|[[:space:]])(toybox[[:space:]]+|busybox[[:space:]]+)?dd([[:space:]]|$)|shred|setenforce[[:space:]]+[0pP]|load_policy|sysrq-trigger|rw,remount|,remount(,|[[:space:]]|$)|-o[[:space:]]*rw([,[:space:]]|$)|/sys/fs/selinux/enforce|reboot[[:space:]]+(-p|--poweroff|recovery|-b|bootloader|fastboot|edl|sideload)|MASTER_CLEAR|chattr|pm[[:space:]]+(clear|uninstall)[[:space:]]+com[.-](android|google)|find[[:space:]]+[^;|&]*-(delete|exec)|(^|[;&|(][[:space:]]*)((toybox|busybox)[[:space:]]+)?rm[[:space:]]+(-[^[:space:]]+[[:space:]]+)*(/|/\*)([[:space:];&|*]|$)|(^|[;&|(][[:space:]]*)((toybox|busybox)[[:space:]]+)?rm[[:space:]]+(-[^[:space:]]+[[:space:]]+)*(/data|/system|/vendor|/product|/odm|/cache|/metadata|/persist|/dev|/mnt|/root|/etc)([[:space:]/;|&*]|$)|(^|[;&|(][[:space:]]*)((toybox|busybox)[[:space:]]+)?rm[[:space:]]+(-[^[:space:]]+[[:space:]]+)*(/storage/emulated/0|/storage|/sdcard)([[:space:];&|*]|/\*|$|/(Android|DCIM|Download|Pictures|Documents|Music|Movies|Tencent|Telegram|WhatsApp)([[:space:];&|*]|$))|(^|[;&|(][[:space:]]*)(mv|cp|ln)[[:space:]].*(/dev/block|/dev/sd|/dev/mmcblk|/dev/nvme)|chmod[[:space:]]+(-R[[:space:]]+)?0?777[[:space:]]+/|truncate[[:space:]]+[^;|&]*/(dev/|data/|system|sdcard))'
DANGER_FAST='/dev/block|/dev/disk|/dev/sd|/dev/mmcblk|/dev/nvme|/dev/mtd|mkfs|mke2fs|mkswap|wipefs|blkdiscard|fstrim|sgdisk|gdisk|parted|fdisk|sfdisk|cfdisk|dd |dd	|shred|truncate|setenforce|load_policy|sysrq|remount|selinux/enforce|reboot|MASTER_CLEAR|chattr|pm clear|pm uninstall|-delete|rm -|rm	|mv |cp |ln |find |chmod '
CRITICAL='system/locksettings.db system/packages.xml system/packages.list system/users.xml system/device_policies.xml system/input-method-config.xml system/accessibility_settings.xml system/locales.config system/theme_config'

config_load() {
  [ -r "$CFG" ] || return 0
  while IFS='=' read -r _k _v; do
    case "$_k" in ''|\#*) continue ;; esac
    case "$_v" in ''|*[!0-9]*) continue ;; esac
    case "$_k" in
      KILL) [ "$_v" = 0 ] && KILL=0 || KILL=1 ;;
      HARD_LOCK) [ "$_v" = 0 ] && HARD_LOCK=0 || HARD_LOCK=1 ;;
      NOTIFY) [ "$_v" = 0 ] && NOTIFY=0 || NOTIFY=1 ;;
      SCAN_CMD) [ "$_v" = 0 ] && SCAN_CMD=0 || SCAN_CMD=1 ;;
      SCAN_FD) [ "$_v" = 0 ] && SCAN_FD=0 || SCAN_FD=1 ;;
      HEAL) [ "$_v" = 0 ] && HEAL=0 || HEAL=1 ;;
      QUARANTINE) [ "$_v" = 0 ] && QUARANTINE=0 || QUARANTINE=1 ;;
      POWER_SAVE) [ "$_v" = 0 ] && POWER_SAVE=0 || POWER_SAVE=1 ;;
      INTERVAL) [ "$_v" -ge 1 ] && [ "$_v" -le 30 ] && INTERVAL=$_v ;;
    esac
  done < "$CFG"
  return 0
}

init() { mkdir -p "$S" "$BK" "$CAN" "$ST_TMP" 2>/dev/null; chmod 0700 "$S" "$BK" "$CAN" "$ST_TMP" 2>/dev/null; }

log() {
  printf '%s [%s] %s\n' "$(date '+%m-%d %H:%M:%S')" "$1" "$2" >> "$LOG" 2>/dev/null || return 0
  N=$(wc -l < "$LOG" 2>/dev/null) || return 0
  [ "$N" -le 400 ] || { tail -n 400 "$LOG" > "$LOG.t" 2>/dev/null && mv -f "$LOG.t" "$LOG"; }
}

alert() {
  [ "$NOTIFY" = 1 ] || return 0
  printf '%s [%s] %s\n' "$(date '+%H:%M:%S')" "$1" "$2" > "$S/ALERT" 2>/dev/null
  cmd notification post -S bigtext -t "$TITLE" "awg_$$" "$1" "$2" >/dev/null 2>&1
}

classify() {
  case "$1" in *loop*|*zram*|*dm-*|*ramdisk*|*fuse*|*ram[0-9]*) return 1 ;; esac
  B=${1##*/}
  case "$B" in
    sd[a-z]*|mmcblk[0-9]*|nvme[0-9]n[0-9]*|block) return 0 ;;
    userdata|data|metadata|super|system*|vendor*|product*|odm*|cache*) return 1 ;;
    boot*|init_boot*|vendor_boot*|dtbo*|vbmeta*|recovery*|lk*|md1img*|scp*|sspm*|mcupm*|gz*|tee*|tz*|xbl*|abl*|hyp*|aop*|devcfg*|qupfw*|proinfo*|seccfg*|nvdata*|nvram*|nvcfg*|persist*|modem*|efs*|md_udc*|misc*|cdt*|devinfo*|frp*|apdp*|dip|uefi*|featenabler*|mdtp*|shrm*|cpucp*|imagefv*|multiimg*|dsp*|bluetooth*|rpm*|tzapp*|param*|restricted*|factory*) return 0 ;;
  esac
  return 1
}

must_devs() {
  for G in /dev/block/by-name/* /dev/block/bootdevice/by-name/* \
           /dev/block/platform/*/by-name/* /dev/block/platform/*/bootdevice/by-name/*; do
    [ -e "$G" ] || continue
    classify "$G" && printf '%s\n' "$G"
  done
}

devno() {
  stat -L -c '%t:%T' "$1" 2>/dev/null && return 0
  set -- $(ls -lL "$1" 2>/dev/null)
  [ -n "$5" ] && printf '%s\n' "$5" | tr -d ' ' | tr ',' ':'
}

build_protected() {
  : > "$PROT" 2>/dev/null || return 1
  for G in $(must_devs) /sys/block/sd* /sys/block/mmcblk* /sys/block/nvme*; do
    [ -e "$G" ] || continue
    D=/dev/block/${G##*/}
    [ -e "$D" ] || D=$G
    K=$(devno "$D") || continue
    [ -n "$K" ] && printf '%s\n' "$K" >> "$PROT"
  done
  sort -u "$PROT" > "$PROT.t" 2>/dev/null && mv -f "$PROT.t" "$PROT"
}

userdata_dev() {
  for P in /dev/block/by-name/userdata /dev/block/by-name/data /dev/block/bootdevice/by-name/userdata \
           /dev/block/platform/*/by-name/userdata /dev/block/platform/*/bootdevice/by-name/userdata; do
    [ -e "$P" ] && { readlink -f "$P" 2>/dev/null; return; }
  done
  # /proc/mounts 找 /data 源设备
  _m=$(grep ' /data ' /proc/mounts 2>/dev/null | head -n 1 | awk '{print $1}')
  case "$_m" in
    /dev/block/*|/dev/dm-*|/dev/vd*|/dev/sd*|/dev/mmcblk*|/dev/mtd*)
      [ -e "$_m" ] && { readlink -f "$_m" 2>/dev/null || printf '%s\n' "$_m"; return; }
      printf '%s\n' "$_m"; return ;;
  esac
  return 1
}

# 追溯 dm 设备到底层物理盘：dm-N 的从属在 /sys/block/dm-N/slaves/
ud_physical_devs() {
  UD=$(userdata_dev)
  [ -n "$UD" ] || return 1
  _base=${UD##*/}
  _out=" $_base "
  # dm 设备：读 slaves（物理盘名），递归一层
  if [ -d "/sys/block/$_base/slaves" ]; then
    for SL in /sys/block/$_base/slaves/*; do
      [ -e "$SL" ] || continue
      _sn=${SL##*/}
      _out="$_out$_sn "
      [ -d "/sys/block/$_sn/slaves" ] && {
        for SL2 in /sys/block/$_sn/slaves/*; do
          [ -e "$SL2" ] && _out="$_out${SL2##*/} "
        done
      }
    done
  fi
  printf '%s\n' "$_out"
}

trusted_name() {
  case "$1" in
    init|vold|vold_prepare_subdirs|ueventd|fsck|fsck.f2fs|e2fsck|f2fs_fsck|f2fs_ck|\
    update_engine|bootctrl*|magiskd|magisk|ksud|apatchd|adbd|servicemanager|\
    system_server|zygote*|app_process*|recovery|uncrypt|setupta*|storaged|\
    sdcard|installd|keystore*|gatekeeperd|locksettings) return 0 ;;
  esac
  return 1
}

# 进程可执行文件必须真在系统分区，防 exec -a 伪装
trusted() {
  trusted_name "$1"
}

trusted_pid() {
  _e=$(readlink "/proc/$1/exe" 2>/dev/null) || return 1
  _e=${_e% (deleted)}
  case "$_e" in
    /system/*|/apex/*|/vendor/*|/product/*|/system_ext/*|/init|/sbin/*|/debug_ramdisk/*) ;;
    *) return 1 ;;
  esac
  trusted_name "${_e##*/}"
}

comm_of() { [ -r "/proc/$1/comm" ] || return 1; IFS= read -r _cm < "/proc/$1/comm" 2>/dev/null; printf '%s\n' "$_cm"; }
argv0() { [ -r "/proc/$1/cmdline" ] || return 1; tr '\000' '\n' < "/proc/$1/cmdline" 2>/dev/null | head -n 1; }
cmdline() { [ -r "/proc/$1/cmdline" ] || return 1; tr '\000' ' ' < "/proc/$1/cmdline" 2>/dev/null; }

our_pids() {
  _op=" $$ "
  for _pf in "$PIDF" "$SUPF" "$INOF" "$WDF" "$ST_TMP/daemon.pid" "$ST_TMP/supervisor.pid" "$ST_TMP/inotify.pid" "$ST_TMP/watchdog.pid"; do
    _vp=$(cat "$_pf" 2>/dev/null)
    [ -n "$_vp" ] && _op="$_op$_vp "
  done
  printf '%s' "$_op"
}

allow_active() {
  [ -f "$DISCONF" ] || return 1
  _u=$(cat "$DISCONF" 2>/dev/null)
  case "$_u" in ''|*[!0-9]*) return 1 ;; esac
  _now=$(date +%s 2>/dev/null)
  case "$_now" in ''|*[!0-9]*) return 1 ;; esac
  if [ "$_now" -lt "$_u" ]; then return 0; fi
  rm -f "$DISCONF" 2>/dev/null
  log UNLOCK "窗口到期，恢复锁定"
  lock_all
  return 1
}

allow_read() {
  C=$1
  case "$C" in
    *'blockdev --get'*|*'blockdev --report'*|*'blockdev -q'*) return 0 ;;
    *'userdata'*|*'/sdcard/'*|*'/storage/'*) return 1 ;;
    *'of=/data/adb/part_backup/'*|*'of="$PART_BACKUP_DIR'*|*'of=/data/adb/'*'part_backup'*) return 0 ;;
    *'/data/'*|*'/sdcard/'*) return 1 ;;
  esac
  if printf '%s' "$C" | grep -Eiq "(^|[ ;])dd[[:space:]].*if=[^ ]*/dev/(block|sd|mmcblk|nvme)"; then
    printf '%s' "$C" | grep -Eq 'of=[^ ]*/dev/|of=\$?file|of="\$' && return 1
    return 0
  fi
  return 1
}

dangerous() {
  allow_read "$1" && return 1
  case "$1" in
    */dev/block*|*/dev/disk*|*/dev/sd*|*/dev/mmcblk*|*/dev/nvme*|*/dev/mtd*) ;;
    *mkfs*|*mke2fs*|*mkswap*|*wipefs*|*blkdiscard*|*fstrim*|*sgdisk*|*gdisk*|*parted*|*fdisk*|*sfdisk*|*cfdisk*) ;;
    *"dd "*|*"dd	"*|*shred*|*truncate*|*setenforce*|*load_policy*|*sysrq*|*remount*|*selinux/enforce*) ;;
    *reboot*|*MASTER_CLEAR*|*chattr*|*"pm clear"*|*"pm uninstall"*|*"-delete"*|*-exec*) ;;
    *"rm "*|*"rm	"*|*"mv "*|*"cp "*|*"ln "*|*"find "*|*"chmod "*) ;;
    *) return 1 ;;
  esac
  _x=$(printf '%s' "$1" | sed 's#/data/local/tmp#__AWG_TMP__#g; s#/data/adb#__AWG_ADB__#g')
  printf '%s' "$_x" | grep -Eiq "$DANGER"
}

# 结合 cwd 判断相对路径破坏（如 cd /data && toybox rm -rf system）
dangerous_ctx() {
  dangerous "$1" && return 0
  case "$2" in
    ''|/data/local/tmp*|/data/adb*|/) return 1 ;;
    /data/user/*|/data/data/*|/data/app/*|/data/misc/*) return 1 ;;
    /data|/data/*|/system*|/vendor*|/product*|/odm*|/cache*|/metadata*|/persist*|/sdcard|/sdcard/*|/storage*) ;;
    *) return 1 ;;
  esac
  case "$1" in
    *'rm '*|*'rm	'*|*'dd '*|*'mv '*|*'truncate'*|*'shred'*|*'find '*|*'chmod -R'*|*'setenforce'*)
      printf '%s' "$1" | grep -Eq '(^|[[:space:]])(rm|mv|cp|dd|truncate|shred|find|chmod)[[:space:]]+(-[^[:space:]]+[[:space:]]+)*([^/[:space:]-][^[:space:]]*)'
      ;;
    *) return 1 ;;
  esac
}

# 只杀 dd/rm 这一条没用，脚本会接着跑下一条。
# 沿着父进程一路摸上去，把发起的 sh/su 一起带走
kill_tree() {
  P=$1
  [ "$KILL" = 1 ] || return 0
  OPIDS=$(our_pids)
  CPIDS=$P
  CUR=$P; HOP=0
  while [ "$HOP" -lt 8 ]; do
    [ -r "/proc/$CUR/stat" ] || break
    ST=$(cat "/proc/$CUR/stat" 2>/dev/null) || break
    set -- ${ST##*) }
    PP=$2
    [ -n "$PP" ] && [ "$PP" -gt 1 ] 2>/dev/null || break
    [ "$PP" = "$CUR" ] && break
    case "$OPIDS" in *" $PP "*) break ;; esac
    PN=$(argv0 "$PP") || break
    trusted "${PN##*/}" && break
    case "$PN" in adbd|app_process*|zygote*|system_server|magiskd|ksud|apatchd) break ;; esac
    CPIDS="$CPIDS $PP"
    case "${PN##*/}" in sh|bash|dash|su|busybox|toybox|*.sh) CUR=$PP ;; *) break ;; esac
    HOP=$((HOP + 1))
  done
  for PD in /proc/[0-9]*; do
    C=${PD##*/}
    [ -r "$PD/stat" ] || continue
    ST=$(cat "$PD/stat" 2>/dev/null) || continue
    set -- ${ST##*) }
    for A in $CPIDS; do
      [ "$2" = "$A" ] && { CPIDS="$CPIDS $C"; break; }
    done
  done
  kill -TERM $CPIDS 2>/dev/null
  kill -KILL $CPIDS 2>/dev/null
}

hit() {
  [ "$KILL" = 1 ] || { log BLOCK "$2 pid=$1 kill=0"; return 0; }
  log BLOCK "$2 pid=$1"
  alert "$TITLE 拦截" "$2 | 频道: @vip_Liuhua"
  kill_tree "$1"
}

# 整盘 ro 可能传播到分区；载有 userdata 的盘跳过整盘锁，只锁 must 分区
lock_all() {
  [ "$HARD_LOCK" = 1 ] || return 0
  allow_active && return 0
  # /data 所在物理盘集合（含 dm 从属追溯），这些盘绝不锁
  UDLIST=$(ud_physical_devs 2>/dev/null)
  # 安全阀：定位不到 /data 物理盘时禁止锁任何整盘，宁可漏锁不可锁死系统
  if [ -z "$UDLIST" ]; then
    # 模拟器/特殊设备自动降级：只保留命令层+事件层防护，不做内核只读锁
    [ ! -f "$ST_TMP/no_hardware_lock" ] && {
      printf '1' > "$ST_TMP/no_hardware_lock" 2>/dev/null
      log LOCK "检测到无标准分区表设备，硬锁自动降级为仅 by-name 模式"
    }
    log LOCK "未定位到 userdata 物理盘，跳过整盘只读锁（仅锁 by-name 关键分区）"
    for G in $(must_devs); do
      [ "$(blockdev --getro "$G" 2>/dev/null)" != 1 ] && blockdev --setro "$G" 2>/dev/null && log LOCK "ro $G"
    done
    return 0
  fi
  DONE=0
  for D in /sys/block/sd* /sys/block/mmcblk* /sys/block/nvme* /sys/block/vd* /sys/block/xvd* /sys/block/hd*; do
    [ -d "$D" ] || continue
    N=${D##*/}
    case "$N" in *loop*|*zram*|*dm-*|*ramdisk*) continue ;; esac
    case "$UDLIST" in *" $N "*) continue ;; esac
    if [ "$(cat "$D/ro" 2>/dev/null)" != 1 ]; then
      printf '1' > "$D/ro" 2>/dev/null && DONE=$((DONE + 1))
    fi
    if [ "$(blockdev --getro "/dev/block/$N" 2>/dev/null)" != 1 ]; then
      blockdev --setro "/dev/block/$N" 2>/dev/null && DONE=$((DONE + 1))
    fi
  done
  for G in $(must_devs); do
    if [ "$(blockdev --getro "$G" 2>/dev/null)" != 1 ]; then
      blockdev --setro "$G" 2>/dev/null && DONE=$((DONE + 1))
    fi
  done
  [ "$DONE" -gt 0 ] && log RELOCK "置只读 $DONE 项"
  return 0
}

relock() {
  [ "$HARD_LOCK" = 1 ] || return 0
  allow_active && return 0
  UDLIST=$(ud_physical_devs 2>/dev/null)
  for G in $(must_devs); do
    [ "$(blockdev --getro "$G" 2>/dev/null)" != 1 ] && {
      blockdev --setro "$G" 2>/dev/null && log RELOCK "分区只读恢复 $G"
    }
  done
  [ -z "$UDLIST" ] && return 0
  for D in /sys/block/sd* /sys/block/mmcblk* /sys/block/nvme* /sys/block/vd* /sys/block/xvd* /sys/block/hd*; do
    [ -d "$D" ] || continue
    N=${D##*/}
    case "$N" in *loop*|*zram*|*dm-*|*ramdisk*) continue ;; esac
    case "$UDLIST" in *" $N "*) continue ;; esac
    [ -d "$D" ] || continue
    N=${D##*/}
    case "$N" in *loop*|*zram*|*dm-*|*ramdisk*) continue ;; esac
    if [ -n "$UD" ]; then case "$UD" in /dev/block/$N*) continue ;; esac; fi
    [ "$(cat "$D/ro" 2>/dev/null)" = 1 ] || {
      printf '1' > "$D/ro" 2>/dev/null && log RELOCK "整盘只读恢复 $N"
    }
  done
  return 0
}

ro_status() {
  N=0; OK=0
  for D in /sys/block/sd* /sys/block/mmcblk* /sys/block/nvme*; do
    [ -d "$D" ] || continue
    N=$((N + 1))
    [ "$(cat "$D/ro" 2>/dev/null)" = 1 ] && OK=$((OK + 1))
  done
  for G in $(must_devs); do
    N=$((N + 1))
    [ "$(blockdev --getro "$G" 2>/dev/null)" = 1 ] && OK=$((OK + 1))
  done
  printf '%s/%s\n' "$OK" "$N"
}

backup() {
  for R in $CRITICAL; do
    F=/data/$R; T=$BK/$R
    [ -s "$F" ] || continue
    NS=$(stat -c %s "$F" 2>/dev/null) || continue
    OS=$(stat -c %s "$T" 2>/dev/null) || OS=0
    # 疑似被截断（比好备份小一半以上）→ 不用坏文件覆盖好备份
    if [ "$OS" -gt 4096 ] && [ "$NS" -lt $((OS / 2)) ]; then
      log BACKUP "跳过疑似截断 $R ($NS < $OS)"
      continue
    fi
    mkdir -p "${T%/*}" 2>/dev/null || continue
    [ -s "$T" ] && cp -f "$T" "$T.prev" 2>/dev/null
    cp -f "$F" "$T" 2>/dev/null || continue
    OT=$(stat -c '%U:%G' "$F" 2>/dev/null) || OT=system:system
    MD=$(stat -c '%a' "$F" 2>/dev/null) || MD=0600
    CT=$(stat -c '%C' "$F" 2>/dev/null)
    [ "$CT" = '?' ] && CT=
    chown "$OT" "$T" 2>/dev/null; chmod "$MD" "$T" 2>/dev/null
    [ -n "$CT" ] && chcon "$CT" "$T" 2>/dev/null
    printf '%s|%s|%s\n' "$OT" "$MD" "$CT" > "$T.meta" 2>/dev/null
  done
}

heal_one() {
  R=$1
  T=$BK/$R; F=/data/$R
  [ -s "$T" ] || return 0
  if [ -s "$F" ]; then
    CS=$(stat -c %s "$F" 2>/dev/null) || CS=0
    TS=$(stat -c %s "$T" 2>/dev/null) || TS=0
    [ "$TS" -gt 1024 ] && [ "$CS" -lt $((TS / 4)) ] || return 0
    log HEAL "suspected truncate /data/$R ($CS/$TS)"
  fi
  mkdir -p "${F%/*}" 2>/dev/null
  cp -f "$T" "$F" 2>/dev/null || return 0
  [ -f "$T.meta" ] && {
    IFS='|' read -r OT MD CT < "$T.meta"
    chown "$OT" "$F" 2>/dev/null; chmod "$MD" "$F" 2>/dev/null
    [ -n "$CT" ] && [ "$CT" != '?' ] && chcon "$CT" "$F" 2>/dev/null
  }
  log HEAL "/data/$R"
  alert "$TITLE 自愈" "restored /data/$R"
}

heal() {
  [ "$HEAL" = 1 ] || return 0
  for R in $CRITICAL; do heal_one "$R"; done
}

seed() { [ -f "$CANFILE" ] || printf 'awg\n' > "$CANFILE" 2>/dev/null; }
check_canary() {
  [ -f "$CANFILE" ] && return 0
  log CANARY 'canary removed'
  alert "$TITLE 告警" 'canary removed'
  seed
}

fd_check() {
  P=$1; NAME=$2
  for FD in /proc/$P/fd/*; do
    [ -e "$FD" ] || continue
    T=$(readlink "$FD" 2>/dev/null) || continue
    case "$T" in /dev/block/*|/dev/sd[a-z]*|/dev/mmcblk*|/dev/nvme*) ;; *) continue ;; esac
    T=$(printf '%s' "$T" | sed 's/ (deleted)$//')
    K=$(devno "$T") || continue
    case " $PROTSET " in *" $K "*) ;; *) continue ;; esac
    FL=$(grep -m1 '^flags:' "/proc/$P/fdinfo/${FD##*/}" 2>/dev/null) || continue
    FL=${FL#* }
    A=${FL#${FL%?}}
    [ "$A" = 1 ] || [ "$A" = 2 ] || continue
    hit "$P" "$NAME writable block fd $T"
    return 0
  done
}

quarantine() {
  [ "$QUARANTINE" = 1 ] || return 0
  F=$1
  [ -f "$F" ] || return 0
  mkdir -p "$QUAR" 2>/dev/null
  _dst="$QUAR/$(date '+%Y%m%d-%H%M%S')_$(printf '%s' "${F##*/}" | tr -c 'A-Za-z0-9._-' '_')"
  cp -f "$F" "$_dst" 2>/dev/null && chmod 0400 "$_dst" 2>/dev/null
  printf '%s\t%s\n' "$(date '+%F %T')" "$F" >> "$QUAR/index.txt" 2>/dev/null
}

# inotifyd 回调：可疑脚本落地即查
scan_created() {
  F=$1
  [ -f "$F" ] || return 0
  SZ=$(stat -c %s "$F" 2>/dev/null) || return 0
  [ "$SZ" -gt 0 ] && [ "$SZ" -le 262144 ] || return 0
  case "$F" in
    *.sh|*.py|*.pl|*.lua|*.txt|*.conf|*.service) ;;
    *) head -c 256 "$F" 2>/dev/null | grep -Eq '^#!|/(system/bin/sh|bash)' || return 0 ;;
  esac
  H=0; N=0
  while IFS= read -r L; do
    dangerous "$L" && { H=1; break; }
    N=$((N + 1)); [ "$N" -ge 512 ] && break
  done < "$F"
  [ "$H" = 1 ] || return 0
  log SCRIPT "blocked $F"
  alert "$TITLE 拦截" "dangerous script blocked: $F"
  quarantine "$F"
  chmod 000 "$F" 2>/dev/null
  for PD in /proc/[0-9]*; do
    P=${PD##*/}
    for FD in "$PD"/fd/*; do
      [ -e "$FD" ] || continue
      [ "$(readlink "$FD" 2>/dev/null)" = "$F" ] || continue
      trusted_pid "$P" && continue
      NAME=$(argv0 "$P") || NAME=?
      hit "$P" "dangerous script fd $F"
    done
  done
  rm -f "$F" 2>/dev/null
}

# inotify 事件一到就直接处理，懒得等轮询
purge() {
  TARGET=${1:-/data}
  OPIDS=$(our_pids)
  for PD in /proc/[0-9]*; do
    P=${PD##*/}
    case "$OPIDS" in *" $P "*) continue ;; esac
    A=$(comm_of "$P") || continue
    trusted_pid "$P" && continue
    case "$A" in inotifyd|service.sh|awg_rt.sh) continue ;; esac
    C=$(cmdline "$P") || continue
    case "$C" in /dev/awg_rt.sh*|*/antiwipe_guard/*) continue ;; esac
    W=$(readlink "$PD/cwd" 2>/dev/null) || W=
    if dangerous_ctx "$C" "$W"; then
      hit "$P" "purge: $(printf '%s' "$C" | cut -c1-140)"
      continue
    fi
    case "$W" in
      "$TARGET"|/data|/data/local|/data/adb)
        case "$C" in
          *'rm -r'*|*'rm -f'*|*'rm -rf'*|*'dd '*|*mkfs*|*wipefs*|*fdisk*|*'find '*|*'mv '*|*truncate*|*shred*)
            hit "$P" "purge target=$TARGET ($A)" ;;
        esac ;;
    esac
  done
}

on_event() {
  EV=$1; T=$2; SUB=$3
  [ -f "$RT" ] || install_rt
  [ -n "$T" ] || return 0
  FULL=$T
  [ -n "$SUB" ] && [ "$SUB" != "?" ] && FULL=$T/$SUB
  if allow_active; then
    log EVENT "window active $EV $FULL"
    return 0
  fi
  case "$T" in
    "$S"|"$S"/*)
      case "$EV" in *d*|*D*|*m*|*y*)
        [ -d "$S" ] || init
        [ -f "$CANFILE" ] || seed
        log TAMPER "state dir touched ($EV ${SUB:-})"
      esac
      return ;;
    /data/adb/modules)
      case "$EV" in *d*|*D*|*m*)
        if [ -f "$MODDIR/disable" ] && [ ! -f "$S/user_disabled" ]; then
          rm -f "$MODDIR/disable" 2>/dev/null
          log TAMPER "external disable reverted via inotify"
        fi
        [ -d "$MODDIR" ] || { mkdir -p "$MODDIR" 2>/dev/null; log TAMPER "module dir missing"; }
      esac
      return ;;
    "$CAN"|"$CAN"/*)
      purge; log EVENT "canary touched ($EV)"; check_canary; return ;;
    /sys/fs/selinux/enforce)
      printf '1' > /sys/fs/selinux/enforce 2>/dev/null
      log EVENT "selinux enforce restored ($EV)"
      lock_all; return ;;
    /sys/block/*/ro)
      log EVENT "sysfs ro touched: $T ($EV)"
      lock_all; return ;;
    /data)
      # 软重启本身会触发 /data 下大量合法删除（应用停止、缓存清理），
      # 不 purge，避免误杀 vold/system_server 的清理进程；只做自愈与诱饵
      heal; check_canary; return ;;
    /dev)
      purge "$T"; check_canary; return ;;
    /data/system|/data/system/users|/data/system/devinfo)
      case "$EV" in *d*|*D*|*m*|*y*)
        purge /data/system; heal; check_canary; scan_created "$FULL" ;;
      esac
      return ;;
    /dev/input|/dev/input/*)
      purge /dev; return ;;
    /data/local/tmp)
      case "$EV" in *n*|*m*|*c*|*w*) scan_created "$FULL" ;; esac
      return ;;
    /data/app|/data/app-staging|/data/data|/data/user|/data/user_de|/data/misc|/data/misc/keystore|/data/media|/data/media/0)
      # 应用安装/更新/清缓存会自然增删这些目录，不再误杀进程
      case "$EV" in *d*|*D*|*m*)
        log EVENT "dir change on $T ($EV ${SUB:-})"
      esac
      return ;;
    /dev/block)
      log EVENT "block node event $FULL ($EV)"
      lock_all; return ;;
  esac
  for PD in /proc/[0-9]*; do
    P=${PD##*/}
    for FD in "$PD"/fd/*; do
      [ -e "$FD" ] || continue
      [ "$(readlink "$FD" 2>/dev/null)" = "$T" ] || continue
      FL=$(grep -m1 '^flags:' "$PD/fdinfo/${FD##*/}" 2>/dev/null) || continue
      FL=${FL#* }; A=${FL#${FL%?}}
      [ "$A" = 1 ] || [ "$A" = 2 ] || continue
      trusted_pid "$P" && continue
      NAME=$(argv0 "$P") || NAME=?
      hit "$P" "write event $EV on $T ($NAME)"
    done
  done
  lock_all
  check_canary
}

start_inotify() {
  command -v inotifyd >/dev/null 2>&1 || return 1
  [ -f /dev/awg_guard.sh ] || setup_guards
  SELF_RT=$RT
  [ -f "$SELF_RT" ] || SELF_RT=$0
  ARGS=
  for W in "/sys/fs/selinux/enforce:cw" "/data:dD" "/data/system:cdmy" \
           "/data/system/users:dD" "/data/system/devinfo:dD" "/data/local/tmp:cnwm" \
           "/data/media:cdmy" "/data/media/0:cdmy" "/dev:dn" "/dev/input:dn" \
           "/data/adb/modules:dD" "$S:dD" "$CAN:D"; do
    _d=${W%:*}; _m=${W#*:}
    [ -d "$_d" ] && ARGS="$ARGS $_d:$_m"
  done
  for D in /sys/block/sd* /sys/block/mmcblk* /sys/block/nvme*; do
    [ -f "$D/ro" ] && ARGS="$ARGS $D/ro:cw"
  done
  inotifyd "$SELF_RT" event $ARGS </dev/null >/dev/null 2>&1 &
  echo $! > "$INOF" 2>/dev/null
  echo $! > "$ST_TMP/inotify.pid" 2>/dev/null
  log EVENT "inotifyd started pid=$! watches=$(echo $ARGS | wc -w)"
}

scan_once() {
  check_canary
  [ "$(cat /sys/fs/selinux/enforce 2>/dev/null)" = 1 ] || {
    printf '1' > /sys/fs/selinux/enforce 2>/dev/null
    log EVENT 'enforce restored'
  }
  heal
  relock
  [ "$SCAN_CMD" = 1 ] || [ "$SCAN_FD" = 1 ] || return 0
  OPIDS=$(our_pids)
  PROTSET=$(cat "$PROT" 2>/dev/null | tr '\n' ' ')
  for PD in /proc/[0-9]*; do
    P=${PD##*/}
    case "$OPIDS" in *" $P "*) continue ;; esac
    # 先读 comm 快速过滤受信任进程，省去 fork
    IFS= read -r _cm < "$PD/comm" 2>/dev/null || continue
    trusted "$_cm" && continue
    if trusted_pid "$P"; then continue; fi
    if [ "$SCAN_CMD" = 1 ]; then
      C=$(cmdline "$P") || continue
      [ -n "$C" ] || continue
      W=$(readlink "$PD/cwd" 2>/dev/null) || W=
      if dangerous_ctx "$C" "$W"; then
        hit "$P" "cmd $(printf '%s' "$C" | cut -c1-140)"
        continue
      fi
    fi
    [ "$SCAN_FD" = 1 ] && fd_check "$P" "$(argv0 "$P" 2>/dev/null)"
  done
}

# ---------- 完整性：tmpfs 金标副本 ----------
golden_make() {
  [ -d "$MODDIR" ] || return 0
  mkdir -p "$ST_TMP/golden/bin" 2>/dev/null
  for F in service.sh guard.sh post-fs-data.sh customize.sh sepolicy.rule module.prop; do
    [ -f "$MODDIR/$F" ] && cp -f "$MODDIR/$F" "$ST_TMP/golden/$F" 2>/dev/null
  done
  for F in "$MODDIR"/system/bin/*; do
    [ -f "$F" ] && cp -f "$F" "$ST_TMP/golden/bin/${F##*/}" 2>/dev/null
  done
  : > "$ST_TMP/golden.sha" 2>/dev/null
  for F in service.sh guard.sh post-fs-data.sh customize.sh sepolicy.rule module.prop; do
    [ -f "$MODDIR/$F" ] || continue
    H=$(sha256sum "$MODDIR/$F" 2>/dev/null | cut -d' ' -f1)
    [ -n "$H" ] && printf '%s  %s\n' "$H" "$F" >> "$ST_TMP/golden.sha"
  done
  for F in "$MODDIR"/system/bin/*; do
    [ -f "$F" ] || continue
    H=$(sha256sum "$F" 2>/dev/null | cut -d' ' -f1)
    [ -n "$H" ] && printf '%s  system/bin/%s\n' "$H" "${F##*/}" >> "$ST_TMP/golden.sha"
  done
}

golden_check() {
  [ -f "$ST_TMP/golden.sha" ] || return 0
  [ -f "$MODDIR/disable" ] && return 0
  _bad=0
  while read -r H F; do
    [ -n "$H" ] || continue
    case "$F" in
      system/bin/*) G="$ST_TMP/golden/bin/${F##*/}" ;;
      *) G="$ST_TMP/golden/$F" ;;
    esac
    [ -f "$G" ] || continue
    if [ ! -f "$MODDIR/$F" ]; then
      cp -f "$G" "$MODDIR/$F" 2>/dev/null; chmod 0755 "$MODDIR/$F" 2>/dev/null
      _bad=1; log TAMPER "missing restored: $F"
      continue
    fi
    NH=$(sha256sum "$MODDIR/$F" 2>/dev/null | cut -d' ' -f1)
    if [ "$NH" != "$H" ]; then
      cp -f "$G" "$MODDIR/$F" 2>/dev/null; chmod 0755 "$MODDIR/$F" 2>/dev/null
      _bad=1; log TAMPER "modified restored: $F"
    fi
  done < "$ST_TMP/golden.sha"
  [ "$_bad" = 1 ] && alert "$TITLE 告警" "模块文件被改动，已从金标恢复"
  return 0
}

watchdog_loop() {
  echo $$ > "$ST_TMP/watchdog.pid" 2>/dev/null
  echo $$ > "$WDF" 2>/dev/null
  trap '' TERM INT HUP
  while true; do
    sleep 4
    if [ -f "$MODDIR/disable" ]; then
      [ -f "$S/user_disabled" ] && break
      rm -f "$MODDIR/disable" 2>/dev/null
    fi
    [ -f "$RT" ] || install_rt
    SP=$(cat "$SUPF" 2>/dev/null)
    [ -n "$SP" ] || SP=$(cat "$ST_TMP/supervisor.pid" 2>/dev/null)
    if [ -z "$SP" ] || ! kill -0 "$SP" 2>/dev/null; then
      log WD "supervisor 掉线，重启"
      if command -v setsid >/dev/null 2>&1; then
        setsid /system/bin/sh "$RT" supervisor </dev/null >/dev/null 2>&1 &
      else
        nohup /system/bin/sh "$RT" supervisor </dev/null >/dev/null 2>&1 &
      fi
      echo $! > "$SUPF" 2>/dev/null
    fi
  done
  log STOP "watchdog exit"
}

ensure_watchdog() {
  [ -f "$RT" ] || return 0
  WP=$(cat "$ST_TMP/watchdog.pid" 2>/dev/null)
  [ -n "$WP" ] && kill -0 "$WP" 2>/dev/null && return 0
  if command -v setsid >/dev/null 2>&1; then
    setsid /system/bin/sh "$RT" watchdog </dev/null >/dev/null 2>&1 &
  else
    nohup /system/bin/sh "$RT" watchdog </dev/null >/dev/null 2>&1 &
  fi
  echo $! > "$ST_TMP/watchdog.pid" 2>/dev/null
}

supervisor() {
  if [ "$0" != "$RT" ] && install_rt; then
    exec /system/bin/sh "$RT" supervisor
  fi
  config_load
  init; seed; build_protected
  golden_check
  lock_all
  echo $$ > "$SUPF"; echo $$ > "$ST_TMP/supervisor.pid"
  echo $$ > "$PIDF"; echo $$ > "$ST_TMP/daemon.pid"
  trap '' TERM INT HUP
  start_inotify
  ensure_watchdog
  log START "频道: @vip_Liuhua pid=$$ cmd=$SCAN_CMD fd=$SCAN_FD lock=$HARD_LOCK quarantine=$QUARANTINE"
  N=0
  while true; do
    if [ -f "$MODDIR/disable" ] && [ ! -f "$S/user_disabled" ]; then
      rm -f "$MODDIR/disable" 2>/dev/null
      log TAMPER 'external disable reverted'
    fi
    [ -f "$MODDIR/disable" ] && break
    if allow_active; then
      [ "$((N % 5))" -eq 0 ] && log WINDOW "用户放行窗口生效中"
    else
      scan_once
    fi
    [ -f "$RT" ] || install_rt
    [ -f /dev/awg_guard.sh ] || setup_guards
    [ -d "$MODDIR" ] || { mkdir -p "$MODDIR" 2>/dev/null; install_rt; }
    IP=$(cat "$INOF" 2>/dev/null)
    if [ -z "$IP" ] || ! kill -0 "$IP" 2>/dev/null; then seed; start_inotify; fi
    WDP=$(cat "$ST_TMP/watchdog.pid" 2>/dev/null)
    if [ -z "$WDP" ] || ! kill -0 "$WDP" 2>/dev/null; then ensure_watchdog; fi
    [ "$((N % 45))" -eq 0 ] && { backup; golden_check; }
    N=$((N + 1))
    [ "$POWER_SAVE" = 1 ] && sleep 3 || sleep "$INTERVAL"
  done
  log STOP "pid=$$"
  rm -f "$SUPF" "$PIDF" "$INOF"
}

sup_check() {
  [ -f "$MODDIR/disable" ] && return 0
  P=$(cat "$ST_TMP/supervisor.pid" 2>/dev/null)
  [ -n "$P" ] || P=$(cat "$SUPF" 2>/dev/null)
  if [ -n "$P" ] && kill -0 "$P" 2>/dev/null; then ensure_watchdog; return 0; fi
  install_rt
  if command -v setsid >/dev/null 2>&1; then
    setsid /system/bin/sh "$RT" supervisor </dev/null >/dev/null 2>&1 &
  else
    nohup /system/bin/sh "$RT" supervisor </dev/null >/dev/null 2>&1 &
  fi
  echo $! > "$SUPF" 2>/dev/null
}

install_rt() {
  mkdir -p "$ST_TMP" 2>/dev/null
  chmod 0700 "$ST_TMP" 2>/dev/null
  cp -f "$0" "$RT" 2>/dev/null || return 1
  chmod 0755 "$RT" 2>/dev/null
  return 0
}

# 兜底：管理器 overlay 未把 system/bin 包装脚本生效时接管 toybox
publish_public() {
  PUB=/data/local/tmp/awg_pub
  mkdir -p "$PUB/real" 2>/dev/null
  chmod 0755 "$PUB" "$PUB/real" 2>/dev/null
  chcon u:object_r:system_file:s0 "$PUB" "$PUB/real" 2>/dev/null
  if [ -x /dev/awg_st/toybox ] && ! grep -q 'awg_guard' /dev/awg_st/toybox 2>/dev/null; then
    packet=/dev/awg_st/toybox
  elif [ -x "$MODDIR/real/toybox" ] && ! grep -q 'awg_guard' "$MODDIR/real/toybox" 2>/dev/null; then
    packet=$MODDIR/real/toybox
  else
    return 0
  fi
  cp -f "$packet" "$PUB/toybox" 2>/dev/null
  chmod 0755 "$PUB/toybox" 2>/dev/null
  chcon u:object_r:system_file:s0 "$PUB/toybox" 2>/dev/null
  for F in /dev/awg_orig/*; do
    [ -f "$F" ] && [ -x "$F" ] || continue
    case "${F##*/}" in toybox) continue ;; esac
    cp -f "$F" "$PUB/real/${F##*/}" 2>/dev/null
    chmod 0755 "$PUB/real/${F##*/}" 2>/dev/null
    chcon u:object_r:system_file:s0 "$PUB/real/${F##*/}" 2>/dev/null
  done
  return 0
}

setup_guards() {
  REAL=/dev/awg_orig/toybox
  GF=/dev/awg_guard.sh
  [ -f "$MODDIR/guard.sh" ] && GF_SRC=$MODDIR/guard.sh || GF_SRC=$GF
  [ -f "$GF_SRC" ] || return 0
  mkdir -p /dev/awg_orig "$MODDIR/real" 2>/dev/null
  [ -f "$GF" ] || { cp -f "$GF_SRC" "$GF" 2>/dev/null; chmod 0755 "$GF" 2>/dev/null; }
  [ -f /dev/awg_orig/guard.sh ] || { cp -f "$GF" /dev/awg_orig/guard.sh 2>/dev/null; chmod 0755 /dev/awg_orig/guard.sh 2>/dev/null; }
  if [ ! -x "$MODDIR/real/toybox" ]; then
    if [ -x /system/bin/toybox ] && [ "$(stat -c %s /system/bin/toybox 2>/dev/null || echo 0)" -gt 4096 ]; then
      cp -f /system/bin/toybox "$MODDIR/real/toybox" 2>/dev/null
      chmod 0755 "$MODDIR/real/toybox" 2>/dev/null
    fi
  fi
  if [ -x "$MODDIR/real/toybox" ]; then
    [ -x "$REAL" ] || { cp -f "$MODDIR/real/toybox" "$REAL" 2>/dev/null; chmod 0755 "$REAL" 2>/dev/null; }
    [ -x "$ST_TMP/toybox" ] || { cp -f "$MODDIR/real/toybox" "$ST_TMP/toybox" 2>/dev/null; chmod 0755 "$ST_TMP/toybox" 2>/dev/null; }
  fi
  # 备份原始独立命令二进制
  for C in mount find mv chmod chown setenforce blkdiscard \
           mkfs.ext2 mkfs.ext4 mkfs.f2fs mkfs.vfat mke2fs mkswap wipefs fdisk sfdisk parted sgdisk gdisk; do
    P=/system/bin/$C
    [ -e "$P" ] || continue
    [ -L "$P" ] && continue
    [ -x "$P" ] || continue
    [ "$(stat -c %s "$P" 2>/dev/null || echo 0)" -gt 4096 ] || continue
    if [ ! -f "/dev/awg_orig/$C" ]; then
      cp -f "$P" "/dev/awg_orig/$C" 2>/dev/null
      chmod 0755 "/dev/awg_orig/$C" 2>/dev/null
    fi
  done
  CAT=$GF.wrap
  cat > "$CAT" <<'WRAPEOF'
#!/system/bin/sh
# marker: awg_guard
exec /dev/awg_guard.sh "${0##*/}" "$@"
WRAPEOF
  chmod 0755 "$CAT" 2>/dev/null
  # overlay 已生效：不需要接管 toybox，避免拖慢所有命令
  if grep -q 'antiwipe_guard/guard.sh\|awg_guard' /system/bin/rm 2>/dev/null; then
    log WRAP "overlay 生效，跳过 toybox 接管"
    return 0
  fi
  if [ -x /system/bin/toybox ] && [ ! -L /system/bin/toybox ] && \
     [ "$(stat -c %s /system/bin/toybox 2>/dev/null || echo 4096)" -gt 4096 ]; then
    mount --bind "$CAT" /system/bin/toybox 2>/dev/null || true
  fi
  for C in rm rmdir unlink shred truncate dd mount umount mv find setenforce chmod chown \
           blkdiscard mke2fs mkswap wipefs fdisk sfdisk parted sgdisk gdisk format \
           flash erase mkfs.ext2 mkfs.ext4 mkfs.f2fs mkfs.vfat; do
    T=/system/bin/$C
    [ -e "$T" ] || continue
    [ -L "$T" ] && continue
    [ "$(stat -c %s "$T" 2>/dev/null || echo 0)" -gt 4096 ] || continue
    mount --bind "$CAT" "$T" 2>/dev/null || true
  done
  if /system/bin/ls / >/dev/null 2>&1; then
    log WRAP "命令拦截器已挂载"
  else
    umount /system/bin/toybox 2>/dev/null
    log WRAP "命令拦截器挂载失败"
  fi
  return 0
}

unlock_cmd() {
  M=${1:-5}
  case "$M" in ''|*[!0-9]*) M=5 ;; esac
  [ "$M" -ge 1 ] && [ "$M" -le 120 ] || M=10
  U=$(( $(date +%s) + M * 60 ))
  init
  printf '%s\n' "$U" > "$DISCONF" 2>/dev/null
  for G in $(must_devs); do blockdev --setrw "$G" 2>/dev/null; done
  for D in /sys/block/sd* /sys/block/mmcblk* /sys/block/nvme*; do
    [ -d "$D" ] || continue
    case "${D##*/}" in *loop*|*zram*|*dm-*|*ramdisk*) continue ;; esac
    [ -f "$D/ro" ] && printf '0' > "$D/ro" 2>/dev/null
  done
  log UNLOCK "放行窗口 ${M} 分钟"
  echo "放行 ${M} 分钟（到点自动恢复锁定）"
}

stat_json() {
  VER=$(sed -n 's/^version=//p' "$MODDIR/module.prop" 2>/dev/null)
  P=$(cat "$PIDF" 2>/dev/null); Q=$(cat "$SUPF" 2>/dev/null); I=$(cat "$INOF" 2>/dev/null)
  W=$(cat "$WDF" 2>/dev/null)
  for V in P Q I W; do
    eval "X=\$$V"
    kill -0 "$X" 2>/dev/null || eval "$V="
  done
  EN=0; [ -f "$MODDIR/disable" ] || EN=1
  EX=0; [ -f "$MODDIR/disable" ] && [ ! -f "$S/user_disabled" ] && EX=1
  PS=0; [ "$POWER_SAVE" = 1 ] && PS=1
  RUN=0; [ -n "$P" ] && [ -n "$Q" ] && [ -n "$I" ] && RUN=1
  SE=$(getenforce 2>/dev/null)
  RO=$(ro_status)
  PC=$(wc -l 2>/dev/null < "$PROT" || echo 0)
  BC=$(find "$BK" -type f ! -name '*.meta' 2>/dev/null | wc -l)
  EC=$(wc -l 2>/dev/null < "$LOG" || echo 0)
  BCK=0
  [ -f "$ST_TMP/wrap.log" ] && BCK=$(grep -c 'BLOCK' "$ST_TMP/wrap.log" 2>/dev/null)
  case "$BCK" in ''|*[!0-9]*) BCK=0 ;; esac
  QC=0
  [ -d "$QUAR" ] && QC=$(ls "$QUAR" 2>/dev/null | wc -l)
  AW=0; allow_active && AW=1
  LAST=$(tail -n 1 "$LOG" 2>/dev/null | tr '"\\' '  ' | cut -c1-120)
  printf '{"version":"%s","enabled":%s,"live":%s,"power_save":%s,"external_disable":%s,"kill":%s,"lock":%s,"cmd":%s,"fd":%s,"heal":%s,"notify":%s,"quarantine":%s,"daemon":"%s","supervisor":"%s","inotify":"%s","watchdog":"%s","selinux":"%s","ro":"%s","protected":%s,"backups":%s,"events":%s,"blocks":%s,"quarantined":%s,"unlock_window":%s,"last":"%s"}\n' \
    "${VER:-?}" "$EN" "$RUN" "$PS" "$EX" "$KILL" "$HARD_LOCK" "$SCAN_CMD" "$SCAN_FD" "$HEAL" "$NOTIFY" "$QUARANTINE" \
    "${P:-}" "${Q:-}" "${I:-}" "${W:-}" "${SE:-?}" "$RO" "$PC" "$BC" "$EC" "$BCK" "$QC" "$AW" "$LAST"
}

case "${AWG_CHILD:-${1:-start}}" in
  early)
    config_load
    init
    golden_make
    setup_guards
    lock_all
    heal
    backup
    build_protected
    ;;
  start)
    [ -f "$MODDIR/disable" ] && exit 0
    if [ "$0" != "$RT" ] && install_rt; then
      exec /system/bin/sh "$RT" start
    fi
    config_load
    init; setup_guards; lock_all; heal; backup; build_protected; sup_check
    ;;
  supervisor|child) supervisor ;;
  watchdog) watchdog_loop ;;
  event) on_event "$2" "$3" "$4" ;;
  watchdog_check) sup_check ;;
  install_rt) install_rt && echo installed ;;
  disable) touch "$MODDIR/disable"; printf '1' > "$S/user_disabled"; echo disabled ;;
  enable)  rm -f "$MODDIR/disable" "$S/user_disabled"; echo enabled ;;
  lock)    init; build_protected; lock_all ;;
  unlock)
    if [ -n "$2" ]; then
      unlock_cmd "$2"
    else
      unlock_cmd 5
    fi ;;
  relock)
    rm -f "$DISCONF" 2>/dev/null
    init; build_protected; lock_all; echo relocked ;;
  heal)    heal; echo healed ;;
  backup)  init; backup; echo backed_up ;;
  verify)  golden_check; echo verified ;;
  config)
    shift
    if [ -n "$1" ]; then
      K=${1%%=*}; V=${1#*=}
      init
      [ -f "$CFG" ] || : > "$CFG"
      grep -v "^$K=" "$CFG" > "$CFG.t" 2>/dev/null || : > "$CFG.t"
      case "$K" in
        KILL|HARD_LOCK|NOTIFY|SCAN_CMD|SCAN_FD|HEAL|QUARANTINE|POWER_SAVE)
          case "$V" in 0|1) printf '%s=%s\n' "$K" "$V" >> "$CFG.t" ;; *) echo "值只能是 0/1" ;; esac ;;
        INTERVAL)
          case "$V" in ''|*[!0-9]*) echo "1-30 的整数" ;; *) [ "$V" -ge 1 ] && [ "$V" -le 30 ] && printf '%s=%s\n' "$K" "$V" >> "$CFG.t" || echo "1-30 的整数" ;; esac ;;
        *) echo "未知项: $K" ;;
      esac
      mv -f "$CFG.t" "$CFG" 2>/dev/null
      echo "config updated: $K=$V (重启模块生效)"
    else
      config_load
      echo "KILL=$KILL HARD_LOCK=$HARD_LOCK NOTIFY=$NOTIFY SCAN_CMD=$SCAN_CMD SCAN_FD=$SCAN_FD HEAL=$HEAL QUARANTINE=$QUARANTINE POWER_SAVE=$POWER_SAVE INTERVAL=$INTERVAL"
    fi ;;
  test)
    shift
    [ $# -gt 0 ] || { echo "用法: service.sh test rm -rf /data"; exit 2; }
    if sh "$MODDIR/guard.sh" __test__ "$@" 2>&1; then
      echo "ALLOW"
    else
      echo "BLOCKED (exit $?)"
    fi ;;
  report)
    echo "== 最近拦截 =="
    [ -f "$ST_TMP/wrap.log" ] && tail -n 20 "$ST_TMP/wrap.log" || echo "(无)"
    [ -f "$LOG" ] && grep -E '\[(BLOCK|SCRIPT|MASS|TAMPER|CANARY|HEAL)\]' "$LOG" 2>/dev/null | tail -n 20
    echo "== 隔离区 =="
    [ -d "$QUAR" ] && ls -l "$QUAR" 2>/dev/null | tail -n 20 || echo "(空)" ;;
  stat) stat_json ;;
  powersave) [ "$2" = on ] && POWER_SAVE=1 || POWER_SAVE=0; echo "power_save=$POWER_SAVE" ;;
  status)
    config_load
    VER=$(sed -n 's/^version=//p' "$MODDIR/module.prop" 2>/dev/null)
    P=$(cat "$PIDF" 2>/dev/null); Q=$(cat "$SUPF" 2>/dev/null); I=$(cat "$INOF" 2>/dev/null); W=$(cat "$WDF" 2>/dev/null)
    [ -n "$P" ] || P=$(cat "$ST_TMP/daemon.pid" 2>/dev/null)
    [ -n "$Q" ] || Q=$(cat "$ST_TMP/supervisor.pid" 2>/dev/null)
    [ -n "$W" ] || W=$(cat "$ST_TMP/watchdog.pid" 2>/dev/null)
    echo "Liuhua防格机 ${VER:-?}"
    [ -f "$MODDIR/disable" ] && echo 'disabled' || echo 'enabled'
    allow_active && echo 'UNLOCK WINDOW ACTIVE' || true
    echo "daemon=${P:-stopped} supervisor=${Q:-stopped} inotify=${I:-stopped} watchdog=${W:-stopped}"
    echo "kill=$KILL lock=$HARD_LOCK cmd=$SCAN_CMD fd=$SCAN_FD heal=$HEAL notify=$NOTIFY quarantine=$QUARANTINE power_save=$POWER_SAVE interval=$INTERVAL"
    echo "ro=$(ro_status) protected=$(wc -l 2>/dev/null < "$PROT" || echo 0) backups=$(find "$BK" -type f ! -name '*.meta' 2>/dev/null | wc -l)"
    BCK=$(grep -c BLOCK "$ST_TMP/wrap.log" 2>/dev/null)
    case "$BCK" in ''|*[!0-9]*) BCK=0 ;; esac
    echo "blocks=$BCK quarantined=$(ls "$QUAR" 2>/dev/null | wc -l)"
    true ;;
  log) tail -n 60 "$LOG" 2>/dev/null || echo '(empty)' ;;
  selftest)
    config_load
    OK=0; F=0
    ck() { if "$1" >/dev/null 2>&1; then echo "ok   $2"; OK=$((OK + 1)); else echo "FAIL $2"; F=$((F + 1)); fi; }
    gb() { _rc=0; [ -f "$MODDIR/guard.sh" ] || return 1; MODDIR="$MODDIR" ST="$ST_TMP" STATE="$S" sh "$MODDIR/guard.sh" __test__ "$@" >/dev/null 2>&1 || _rc=$?; [ "$_rc" = 126 ]; }
    ga() { _rc=0; [ -f "$MODDIR/guard.sh" ] || return 0; MODDIR="$MODDIR" ST="$ST_TMP" STATE="$S" sh "$MODDIR/guard.sh" __test__ "$@" >/dev/null 2>&1; [ "$?" = 0 ]; }
    t_syntax() { sh -n "$0"; }
    t_must() { classify /dev/block/by-name/boot_a; }
    t_data() { ! classify /dev/block/by-name/userdata; }
    t_disk() { classify /dev/block/sda; }
    t_danger() { dangerous 'sh -c "dd if=/dev/zero of=/dev/block/by-name/init_boot_a"'; }
    t_safe() { ! dangerous 'ls -l /sdcard/Download'; }
    t_safe_rmtmp() { ! dangerous 'rm -rf /data/local/tmp/abc'; }
    t_remount() { dangerous 'mount /-o/rw,remount /dev/block'; }
    t_selinuxfs() { dangerous 'echo 0 > /sys/fs/selinux/enforce'; }
    t_reboot() { dangerous '(sleep 120; reboot -p;) &'; }
    t_rescue_read() { ! dangerous 'blockdev --getsize64 /dev/block/by-name/boot_a'; }
    t_rescue_bak() { ! dangerous 'dd if=/dev/block/by-name/boot_a of=/data/adb/part_backup/boot_a.img bs=4M'; }
    t_rescue_flash() { dangerous 'dd if=/data/adb/part_backup/boot_a.img of=/dev/block/by-name/boot_a bs=4M'; }
    t_flash_0_3() { dangerous 'sh -c "dd if=/dev/zero of=/dev/block/by-name/boot_a bs=1M count=4; dd if=/dev/zero of=/dev/block/sda bs=512 count=34"'; }
    t_soft_rm() { dangerous 'rm -rf /data/system /data/data /storage/emulated/0'; }
    t_rm_data() { dangerous 'rm -rf /data'; }
    t_rm_rel() { dangerous_ctx 'rm -rf system' '/data'; }
    t_rm_rel_tmp() { ! dangerous_ctx 'rm -rf abc' '/data/local/tmp'; }
    t_toybox_rm() { dangerous 'toybox rm -rf /data'; }
    t_trust_sh() { ! trusted_name sh; }
    t_initbypass() { ! trusted_name init_boot_a; }
    t_title() { [ "$TITLE" = 'Liuhua防格机' ]; }
    t_guardsrc() { [ -f "$MODDIR/guard.sh" ] && sh -n "$MODDIR/guard.sh"; }
    t_wrapsrc() { [ -f "$MODDIR/system/bin/rm" ] && sh -n "$MODDIR/system/bin/rm"; }
    t_servicesrc() { sh -n "$MODDIR/service.sh"; }
    t_bootdevice() { printf '%s\n' "/dev/block/bootdevice/by-name/boot_a" | while read -r L; do classify "$L" || exit 1; done; }
    t_rtpath() { [ "$RT" = /dev/awg_rt.sh ]; }
    t_dev_rm() { dangerous 'rm -rf /dev'; }
    t_dev_rm2() { dangerous 'rm -rf /dev/input'; }
    t_tmpstate() { [ "$ST_TMP" = /dev/awg_st ]; }
    t_new_regex_blk() { dangerous 'blkdiscard /dev/block/sda'; }
    t_new_regex_chattr() { dangerous 'chattr +i /data/system/packages.xml'; }
    t_new_safe_trunc() { ! dangerous 'truncate -s 0 /data/local/tmp/a.log'; }
    t_new_cp_dev() { dangerous 'cp /tmp/x /dev/block/by-name/boot_a'; }
    t_guard_glob() { gb rm -rf '/dat*/sys*'; }
    t_guard_data2() { gb rm -rf /data/data; }
    t_guard_tmp() { ga rm -rf /data/local/tmp/x; }
    t_guard_sdcard() { gb rm -rf /sdcard/Download; }
    t_guard_dd() { gb dd if=/dev/zero of=/dev/block/sda; }
    t_guard_su() { gb rm -rf /data; }
    t_guard_chmodmode() { ga chmod -R 755 /data/local/tmp; }
    ck t_syntax syntax
    ck t_must classify_must
    ck t_data classify_userdata
    ck t_disk classify_disk
    ck t_danger detect_dd_init_boot
    ck t_safe allow_normal
    ck t_safe_rmtmp allow_rm_local_tmp
    ck t_remount detect_remount
    ck t_selinuxfs detect_selinuxfs_write
    ck t_reboot detect_delayed_reboot
    ck t_rescue_read allow_blockdev_read
    ck t_rescue_bak allow_part_backup
    ck t_rescue_flash block_part_flash
    ck t_flash_0_3 detect_flash_0_3s
    ck t_soft_rm detect_fast_soft_wipe
    ck t_rm_data detect_rm_rf_data
    ck t_rm_rel detect_rm_relative_in_data
    ck t_rm_rel_tmp allow_rm_relative_in_tmp
    ck t_toybox_rm detect_toybox_rm_data
    ck t_trust_sh no_sh_bypass
    ck t_initbypass no_init_substring_bypass
    ck t_title title_liuhua
    ck t_guardsrc guard_syntax
    ck t_wrapsrc wrapper_syntax
    ck t_servicesrc service_syntax
    ck t_bootdevice must_devs_bootdevice
    ck t_rtpath runtime_copy_on_tmpfs
    ck t_dev_rm detect_rm_rf_dev
    ck t_dev_rm2 detect_rm_rf_dev_input
    ck t_tmpstate state_on_tmpfs
    ck t_new_regex_blk detect_blkdiscard
    ck t_new_regex_chattr detect_chattr
    ck t_new_safe_trunc allow_truncate_local_tmp
    ck t_new_cp_dev detect_cp_to_block
    ck t_guard_glob guard_block_glob
    ck t_guard_data2 guard_block_data_data
    ck t_guard_tmp guard_allow_local_tmp
    ck t_guard_sdcard guard_block_sdcard_download
    ck t_guard_dd guard_block_dd
    ck t_guard_su guard_block_rm_data
    ck t_guard_chmodmode guard_allow_chmod_recursive_tmp
    echo "$OK passed, $F failed"
    [ "$F" -eq 0 ] ;;
  *) echo 'usage: sh service.sh [start|early|status|stat|log|unlock [min]|relock|lock|heal|backup|verify|config|test|report|selftest|event]' ;;
esac
