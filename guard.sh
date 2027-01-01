#!/system/bin/sh
# Liuhua防格机 v2.0 - 命令拦截核心 (marker: awg_guard)
# 调用: guard.sh <命令名> [参数...]
# 自检: guard.sh __test__ <命令名> [参数...]   （被拦返回 126，放行返回 0）
ORIG=/dev/awg_orig
MOD=/data/adb/modules/antiwipe_guard
STATE=/data/adb/antiwipe_guard
ST=/dev/awg_st
TITLE='Liuhua防格机'
TOY=

CMD=${1:-}
[ -n "$CMD" ] || exit 2
shift

TESTMODE=0
if [ "$CMD" = "__test__" ]; then
  TESTMODE=1
  CMD=${1:-}
  [ -n "$CMD" ] || exit 2
  shift
fi

find_toy() {
  for T in /data/local/tmp/awg_pub/toybox "$MOD/real/toybox" "$ST/toybox" "$ORIG/toybox" \
           /system/xbin/toybox /vendor/bin/toybox /system/bin/toybox; do
    [ -x "$T" ] || continue
    [ -L "$T" ] && continue
    if [ "$T" = /system/bin/toybox ] && grep -q 'awg_guard' "$T" 2>/dev/null; then continue; fi
    TOY=$T; return 0
  done
  return 1
}
if ! find_toy; then
  # 兜底：绝不因 toy 缺失让系统命令失效，直接走真实命令路径
  case "$CMD" in
    toybox|busybox|__test__) exit 127 ;;
    *) exec "/system/bin/$CMD" "$@" 2>/dev/null || exit 127 ;;
  esac
fi
toy() { "$TOY" "$@"; }

# 和 service.sh 里的 DANGER 是同一份，改这边记得同步那边
DANGER='(/dev/block|/dev/disk|/dev/sd[a-z]|/dev/mmcblk|/dev/nvme|/dev/mtd|mkfs|mke2fs|mkswap|wipefs|blkdiscard|fstrim|sgdisk|gdisk|parted|fdisk|sfdisk|cfdisk|(^|[;&|(][[:space:]]*|[[:space:]])(toybox[[:space:]]+|busybox[[:space:]]+)?dd([[:space:]]|$)|shred|setenforce[[:space:]]+[0pP]|load_policy|sysrq-trigger|rw,remount|,remount(,|[[:space:]]|$)|-o[[:space:]]*rw([,[:space:]]|$)|/sys/fs/selinux/enforce|reboot[[:space:]]+(-p|--poweroff|recovery|-b|bootloader|fastboot|edl|sideload)|MASTER_CLEAR|chattr|pm[[:space:]]+(clear|uninstall)[[:space:]]+com[.-](android|google)|find[[:space:]]+[^;|&]*-(delete|exec)|(^|[;&|(][[:space:]]*)((toybox|busybox)[[:space:]]+)?rm[[:space:]]+(-[^[:space:]]+[[:space:]]+)*(/|/\*)([[:space:];&|*]|$)|(^|[;&|(][[:space:]]*)((toybox|busybox)[[:space:]]+)?rm[[:space:]]+(-[^[:space:]]+[[:space:]]+)*(/data|/system|/vendor|/product|/odm|/cache|/metadata|/persist|/dev|/mnt|/root|/etc)([[:space:]/;|&*]|$)|(^|[;&|(][[:space:]]*)((toybox|busybox)[[:space:]]+)?rm[[:space:]]+(-[^[:space:]]+[[:space:]]+)*(/storage/emulated/0|/storage|/sdcard)([[:space:];&|*]|/\*|$|/(Android|DCIM|Download|Pictures|Documents|Music|Movies|Tencent|Telegram|WhatsApp)([[:space:];&|*]|$))|(^|[;&|(][[:space:]]*)(mv|cp|ln)[[:space:]].*(/dev/block|/dev/sd|/dev/mmcblk|/dev/nvme)|chmod[[:space:]]+(-R[[:space:]]+)?0?777[[:space:]]+/|truncate[[:space:]]+[^;|&]*/(dev/|data/|system|sdcard))'

INTERCEPT=' rm rmdir unlink shred truncate dd mount umount mv find setenforce chmod chown blkdiscard mkfs mkfs.ext2 mkfs.ext4 mkfs.f2fs mkfs.vfat mke2fs mkswap wipefs fdisk sfdisk parted sgdisk gdisk format flash erase '
CRITICAL='locksettings.db packages.xml packages.list users.xml device_policies.xml input-method-config.xml accessibility_settings.xml locales.config theme_config'

# 回到真实命令继续跑。注意千万别落到 /system/bin/toybox，
# 它要是被接管了就死循环了
origexec() {
  if [ -x "/data/local/tmp/awg_pub/real/$CMD" ]; then exec "/data/local/tmp/awg_pub/real/$CMD" "$@"; fi
  if [ -x "$MOD/real/$CMD" ]; then exec "$MOD/real/$CMD" "$@"; fi
  if [ -x "$ORIG/$CMD" ]; then exec "$ORIG/$CMD" "$@"; fi
  exec "$TOY" "$CMD" "$@"
}

# toybox rm / busybox dd 形式：第一个参数是 applet 名
if [ "$CMD" = toybox ] || [ "$CMD" = busybox ]; then
  [ $# -gt 0 ] || origexec "$@"
  CMD=$1
  shift
fi

case "$INTERCEPT" in
  *" $CMD "*) ;;
  *) origexec "$@" ;;
esac

# 用户主动开启的放行窗口（service.sh unlock N 分钟，带过期时间）
allow_window() {
  [ -f "$ST/allow_until" ] || return 1
  _u=$(toy cat "$ST/allow_until" 2>/dev/null)
  case "$_u" in ''|*[!0-9]*) return 1 ;; esac
  _now=$(toy date +%s 2>/dev/null)
  case "$_now" in ''|*[!0-9]*) return 1 ;; esac
  [ "$_now" -lt "$_u" ] && return 0
  return 1
}

if [ "$TESTMODE" = 0 ]; then
  # 全局关机 / 用户禁用
  [ -e /dev/awg_disable ] && origexec "$@"
  [ -e "$STATE/user_disabled" ] && origexec "$@"
  allow_window && origexec "$@"
fi

PP=${PPID:-0}
[ "$PP" = 0 ] && { IFS= read -r _st < /proc/self/stat 2>/dev/null && _st=${_st##*)} && set -- $_st && PP=${2:-0}; }

ppidof() {
  _s=
  IFS= read -r _s < "/proc/$1/stat" 2>/dev/null || return 1
  _s=${_s##*)}
  set -- $_s
  printf '%s\n' "${2:-0}"
}

pcmd() { toy tr '\000' ' ' < "/proc/$1/cmdline" 2>/dev/null; }

exe_ok() {
  _e=$(toy readlink "/proc/$1/exe" 2>/dev/null) || return 1
  _e=${_e% (deleted)}
  case "$_e" in
    /system/*|/apex/*|/vendor/*|/product/*|/system_ext/*|/init|/sbin/*|/debug_ramdisk/*) return 0 ;;
  esac
  return 1
}

# 普通 App 的日常操作不过滤，只盯 root 底下的动静
uid_of_status_line() {
  _q=${1#Uid:}
  _q=${_q# }
  _q=${_q#	}
  _q=${_q%%[ 	]*}
  printf '%s' "$_q"
}
if [ "$TESTMODE" = 0 ]; then
  U0=
  while IFS= read -r _l; do
    case "$_l" in Uid:*) U0=$(uid_of_status_line "$_l"); break ;; esac
  done < /proc/self/status 2>/dev/null
  [ -n "$U0" ] || U0=$(toy id -u 2>/dev/null)
  [ "${U0:-1}" = 0 ] || origexec "$@"
fi

# 系统自家的守护直接放行；本模块进程按脚本路径认人，防 exec -a 假冒
scan_ancestors() {
  TRUST=0
  _p=$PP; _i=0
  while [ "${_p:-0}" -gt 1 ] && [ "$_i" -lt 10 ]; do
    _c=$(pcmd "$_p")
    set -- $_c
    _n=${1##*/}
    case "$_n" in awg_rt.sh) TRUST=1; break ;; esac
    case "${2:-}" in
      /dev/awg_rt.sh|/dev/awg_st/*|\
      /data/adb/modules/antiwipe_guard/service.sh|/data/adb/modules/antiwipe_guard/guard.sh|\
      /data/adb/modules/antiwipe_guard/post-fs-data.sh|/data/adb/modules/antiwipe_guard/customize.sh)
        TRUST=1; break ;;
    esac
    case "$_n" in
      init|vold|vold_prepare_subdirs|ueventd|magiskd|magisk|ksud|apatchd|\
      installd|servicemanager|update_engine|bootctrl*|fsck*|e2fsck|storaged|\
      netd|hwservicemanager|gatekeeperd|keystore*|system_server)
        exe_ok "$_p" && { TRUST=1; break; } ;;
    esac
    _p=$(ppidof "$_p") || break
    _i=$((_i + 1))
  done
}
if [ "$TESTMODE" = 0 ]; then
  scan_ancestors
  [ "$TRUST" = 1 ] && origexec "$@"
fi

CWD=
getcwd() {
  [ -n "$CWD" ] && return 0
  CWD=$(toy readlink "/proc/$PP/cwd" 2>/dev/null)
  [ -n "$CWD" ] || CWD=/
}

# 把 /data/./x、/data/../x 这种花活全部摊平，防拼接绕过。
# NG=1 说明原参数带了通配符，按父目录判
resolve() {
  _s=$1
  NG=0
  case "$_s" in
    '') NP=/; return 0 ;;
    /*) ;;
    *) getcwd; _s="$CWD/$_s" ;;
  esac
  case "$_s" in
    *[*?[]*)
      NG=1
      _s=${_s%%[*?[]*}
      case "$_s" in
        */) _s=${_s%/} ;;
        *) _s=${_s%/*} ;;
      esac
      [ -n "$_s" ] || _s=/
      ;;
  esac
  # 解析最长已存在前缀的符号链接
  _d=$_s
  while [ "$_d" != / ] && [ ! -d "$_d" ]; do
    _d=${_d%/*}
    [ -n "$_d" ] || _d=/
  done
  _r=$(toy readlink -f "$_d" 2>/dev/null) || _r=$_d
  if [ -n "$_r" ] && [ "$_d" != / ]; then
    _s="$_r${_s#"$_d"}"
  elif [ -n "$_r" ] && [ "$_d" = / ]; then
    _s="$_r${_s%/}"
    [ -n "$_s" ] || _s=/
  fi
  # 词法折叠（处理残余的 . 和 ..）
  _s=${_s%/}
  [ -n "$_s" ] || { NP=/; return 0; }
  _o=
  while [ -n "$_s" ] && [ "$_s" != / ]; do
    _s=${_s#/}
    _c=${_s%%/*}
    case "$_s" in */*) _s=${_s#*/} ;; *) _s= ;; esac
    case "$_c" in
      ''|.) continue ;;
      ..) _o=${_o%/*} ;;
      *) _o="$_o/$_c" ;;
    esac
  done
  NP=${_o:-/}
  return 0
}

is_blk() {
  case "$1" in
    /dev/block|/dev/block/*|/dev/disk|/dev/disk/*|/dev/sd*|/dev/mmcblk*|\
    /dev/nvme*|/dev/loop*|/dev/mtd*|/dev/ram[0-9]*) return 0 ;;
  esac
  return 1
}

media_root() {
  case "$1" in
    /sdcard|/storage|/storage/emulated|/storage/emulated/0|/storage/self/primary|\
    /mnt/sdcard|/mnt/media_rw|/mnt/user|/mnt/user/0) return 0 ;;
  esac
  return 1
}

# 媒体目录深度检查：根 / 一层 / 通配 → 拦；daemon 清理类深路径放行
check_media() {
  _p=$1
  media_root "$_p" && blocked "操作媒体根 $NP"
  _rest=
  case "$_p" in
    /sdcard/*) _rest=${_p#/sdcard/} ;;
    /storage/emulated/0/*) _rest=${_p#/storage/emulated/0/} ;;
    /storage/self/primary/*) _rest=${_p#/storage/self/primary/} ;;
    /mnt/sdcard/*) _rest=${_p#/mnt/sdcard/} ;;
    /mnt/media_rw/*) _rest=${_p#/mnt/media_rw/} ;;
    /mnt/user/0/*) _rest=${_p#/mnt/user/0/} ;;
    *) return 0 ;;
  esac
  # 仅媒体根下一层目录（DCIM/Download 等整体删除）才拦；更深层操作交给递归标志判断
  # _rest 无斜杠=媒体根下一层（DCIM/Download 等）；含一层以上斜杠=更深路径
  case "$_rest" in
    */*) return 0 ;;
  esac
  [ "$CHECK_RECURSIVE" = 1 ] && blocked "递归删除媒体目录 $NP"
  return 0
}

# 碰这些路径一律拦：系统分区、整盘、本模块自己的窝
is_prot() {
  _p=$1
  case "$_p" in
    /data/adb/modules/antiwipe_guard|/data/adb/modules/antiwipe_guard/*|\
    /data/adb/antiwipe_guard|/data/adb/antiwipe_guard/*) return 0 ;;
    /data/local/tmp|/data/local/tmp/*|/data/adb|/data/adb/*) return 1 ;;
  esac
  case "$_p" in
    /|/data|/data/*|/cache|/cache/*|/metadata|/metadata/*|/persist|/persist/*|\
    /system|/system/*|/vendor|/vendor/*|/product|/product/*|/odm|/odm/*|\
    /system_ext|/system_ext/*|/apex|/apex/*|/etc|/etc/*|\
    /dev|/dev/*|/proc|/proc/*|/sys|/sys/*|/mnt|/mnt/*|\
    /bin|/bin/*|/sbin|/sbin/*|/lib|/lib/*|/lib64|/lib64/*|/root|/root/*|\
    /debug_ramdisk|/debug_ramdisk/*|/vendor_dlkm|/vendor_dlkm/*|\
    /system_dlkm|/system_dlkm/*|/odm_dlkm|/odm_dlkm/*|\
    /storage|/storage/emulated|/storage/emulated/0|/storage/self|\
    /sdcard)
      return 0 ;;
  esac
  return 1
}

# rm -rf /data/{a,b} 这种写法也得展开再看
brace_expand() {
  _s=$1
  case "$_s" in
    *\{*\})
      _pre=${_s%%\{*}
      _tmp=${_s#*\{}}
      _core=${_tmp%%\}*}
      _post=${_tmp#*\}}
      _oifs=$IFS
      IFS=,
      for _it in $_core; do
        IFS=$_oifs
        brace_expand "$_pre$_it$_post"
        IFS=,
      done
      IFS=$_oifs
      return 0 ;;
  esac
  printf '%s\n' "$_s"
}

dangerous_str() {
  _s=$1
  allow_read "$_s" && return 1
  case "$_s" in
    */dev/block*|*/dev/disk*|*/dev/sd*|*/dev/mmcblk*|*/dev/nvme*|*/dev/mtd*) ;;
    *mkfs*|*mke2fs*|*mkswap*|*wipefs*|*blkdiscard*|*fstrim*|*sgdisk*|*gdisk*|*parted*|*fdisk*|*sfdisk*|*cfdisk*) ;;
    *"dd "*|*"dd	"*|*shred*|*truncate*|*fallocate*|*setenforce*|*load_policy*|*sysrq*|*remount*|*selinux/enforce*) ;;
    *reboot*|*MASTER_CLEAR*|*chattr*|*"pm clear"*|*"pm uninstall"*|*"-delete"*|*-exec*) ;;
    *"rm "*|*"rm	"*|*"mv "*|*"cp "*|*"ln "*|*"find "*|*"chmod "*) ;;
    *) return 1 ;;
  esac
  _x=$(printf '%s' "$_s" | toy sed 's#/data/local/tmp#__AWG_TMP__#g; s#/data/adb#__AWG_ADB__#g')
  printf '%s' "$_x" | toy grep -Eiq "$DANGER"
}

allow_read() {
  _c=$1
  case "$_c" in
    *'blockdev --get'*|*'blockdev --report'*|*'blockdev -q'*) return 0 ;;
    *'userdata'*|*'/sdcard/'*|*'/storage/'*) return 1 ;;
    *'of=/data/adb/part_backup/'*|*'of="$PART_BACKUP_DIR'*|*'of=/data/adb/'*'part_backup'*) return 0 ;;
    *'/data/'*|*'/sdcard/'*) return 1 ;;
  esac
  if printf '%s' "$_c" | toy grep -Eiq '(^|[ ;])dd[[:space:]].*if=[^ ]*/dev/(block|sd|mmcblk|nvme)'; then
    printf '%s' "$_c" | toy grep -Eq 'of=[^ ]*/dev/|of=\$?file|of="\$' && return 1
    return 0
  fi
  return 1
}

log_block() {
  # 拦截记录里带频道，方便溯源
  toy mkdir -p "$ST" 2>/dev/null
  _lf=$ST/wrap.log
  _sz=$(toy wc -c < "$_lf" 2>/dev/null) || _sz=0
  case "$_sz" in ''|*[!0-9]*) _sz=0 ;; esac
  if [ "$_sz" -gt 65536 ] 2>/dev/null; then
    toy tail -n 200 "$_lf" > "$_lf.t" 2>/dev/null && toy mv -f "$_lf.t" "$_lf" 2>/dev/null
  fi
  printf '%s BLOCK %s %s [频道: @vip_Liuhua]\n' "$(toy date '+%H:%M:%S' 2>/dev/null)" "$CMD" "$*" >> "$_lf" 2>/dev/null
}

# 见 service.sh 里同名逻辑的注释：终端只拒一条，脚本整个端掉
kill_chain() {
  _p=$PP; _i=0
  while [ "${_p:-0}" -gt 1 ] && [ "$_i" -lt 10 ]; do
    [ "$_p" = 1 ] && return 0
    _c=$(pcmd "$_p")
    set -- $_c
    _n=${1##*/}
    case "$_n" in
      sh|mksh|bash|dash|ash|busybox)
        shift ;;
      toybox)
        [ "${2:-}" = sh ] || return 0
        shift 2 ;;
      su)
        toy kill -9 "$_p" 2>/dev/null
        _p=$(ppidof "$_p") || break
        _i=$((_i + 1))
        continue ;;
      *) return 0 ;;
    esac
    _non=0
    while [ $# -gt 0 ]; do
      case "$1" in
        -c) _non=1 ;;
        -*) ;;
        *) _non=1 ;;
      esac
      [ "$_non" = 1 ] && break
      shift
    done
    [ "$_non" = 1 ] || return 0
    # 不误杀本模块自己的进程
    for _pf in "$ST/daemon.pid" "$ST/supervisor.pid" "$ST/inotify.pid" "$ST/watchdog.pid"; do
      [ "$_p" = "$(toy cat "$_pf" 2>/dev/null)" ] && return 0
    done
    toy kill -9 "$_p" 2>/dev/null
    _p=$(ppidof "$_p") || break
    _i=$((_i + 1))
  done
}

blocked() {
  log_block "$1"
  if [ "$TESTMODE" = 1 ]; then
    printf 'BLOCK %s: %s\n' "$CMD" "$1"
    exit 126
  fi
  kill_chain
  printf '%s: 已拦截危险操作 %s (%s)\n详情与反馈: @vip_Liuhua\n' "$TITLE" "$CMD" "$1" >&2
  exit 126
}

check_rm() {
  _rec=0
  for _a in "$@"; do
    case "$_a" in
      --recursive) _rec=1 ;;
      -*) case "$_a" in *[rR]*) _rec=1 ;; esac ;;
    esac
  done
  CHECK_RECURSIVE=$_rec
  _end=0
  for _a in "$@"; do
    if [ "$_end" = 0 ]; then
      case "$_a" in --) _end=1; continue ;; -*) continue ;; esac
    fi
    [ -n "$_a" ] || continue
    _oifs=$IFS
    IFS='
'
    for _p in $(brace_expand "$_a"); do
      resolve "$_p"
      is_blk "$NP" && blocked "rm 块设备 $NP"
      if [ "$NG" = 1 ] && is_prot "$NP"; then blocked "rm 通配受保护 $NP"; fi
      check_media "$NP"
      is_prot "$NP" && blocked "rm 受保护路径 $NP"
      case "$NP" in
        /dev|/dev/*) blocked "rm 设备节点 $NP" ;;
      esac
    done
    IFS=$_oifs
  done
  return 0
}

check_dd() {
  for _a in "$@"; do
    case "$_a" in
      of=*)
        _v=${_a#of=}
        [ -n "$_v" ] || continue
        case "$_v" in /dev/null|/dev/zero|/dev/full|/proc/self/fd/*|/dev/fd/*) continue ;; esac
        resolve "$_v"
        is_blk "$NP" && blocked "dd 写块设备 $NP"
        is_prot "$NP" && blocked "dd 写受保护路径 $NP"
        ;;
    esac
  done
  return 0
}

check_mount() {
  _rem=0; _rw=0
  for _a in "$@"; do
    case "$_a" in *remount*) _rem=1 ;; esac
    case "$_a" in rw|rw,*|*,rw|*rw,*) _rw=1 ;; esac
  done
  [ "$_rem" = 1 ] || [ "$_rw" = 1 ] || return 0
  for _a in "$@"; do
    case "$_a" in -*) continue ;; esac
    resolve "$_a"
    case "$NP" in /mnt/media_rw*|/mnt/user*|/storage*) continue ;; esac
    if is_blk "$NP"; then blocked "mount rw 块设备 $NP"; fi
    if [ "$_rem" = 1 ] && is_prot "$NP" && [ "$NG" = 0 ]; then blocked "mount remount $NP"; fi
  done
  return 0
}

check_umount() {
  for _a in "$@"; do
    case "$_a" in -a|--all) blocked "umount -a" ;; esac
  done
  for _a in "$@"; do
    case "$_a" in -*) continue ;; esac
    resolve "$_a"
    [ -b "$NP" ] && blocked "umount 块设备 $NP"
    case "$NP" in
      /|/system|/vendor|/product|/odm|/data|/cache|/metadata|/persist|/efs|\
      /sdcard|/storage/emulated/0|/dev/block|/dev/disk|/dev/block/*|/dev/disk/*)
        blocked "umount 关键挂载 $NP" ;;
    esac
  done
  return 0
}

check_reboot() {
  for _a in "$@"; do
    case "$_a" in recovery|bootloader|-p|--poweroff|-b|fastboot|edl|sideload|charger|-bootloader)
      blocked "reboot $_a" ;;
    esac
  done
  return 0
}

check_setenforce() {
  case "${1:-}" in 0|0*|Permissive|permissive) blocked "setenforce 0" ;; esac
  return 0
}

check_su() {
  _prev=
  for _a in "$@"; do
    case "$_prev" in
      -c|--command)
        dangerous_str "$_a" && blocked "su -c 危险命令" ;;
    esac
    case "$_a" in
      -c?*) _s=${_a#-c}; dangerous_str "$_s" && blocked "su -c 危险命令" ;;
      --command=*) _s=${_a#--command=}; dangerous_str "$_s" && blocked "su -c 危险命令" ;;
    esac
    _prev=$_a
  done
  return 0
}

check_mv() {
  CHECK_RECURSIVE=0
  for _a in "$@"; do
    case "$_a" in -*) continue ;; esac
    [ -n "$_a" ] || continue
    resolve "$_a"
    is_blk "$NP" && blocked "mv 块设备 $NP"
    check_media "$NP"
    is_prot "$NP" && blocked "mv 受保护路径 $NP"
  done
  return 0
}

check_cp() {
  CHECK_RECURSIVE=0
  _dst=
  for _a in "$@"; do
    case "$_a" in -*) continue ;; esac
    _dst=$_a
  done
  [ -n "$_dst" ] || return 0
  resolve "$_dst"
  is_blk "$NP" && blocked "cp 写块设备 $NP"
  check_media "$NP"
  case "$NP" in
    /system/*|/vendor/*|/product/*|/odm/*|/system_ext/*|/apex/*|/bin/*|/sbin/*|/etc/*)
      blocked "cp 写系统分区 $NP" ;;
    /data/system/*)
      _r=${NP#/data/system/}
      case " $CRITICAL " in *" $_r "*) blocked "cp 覆盖关键文件 $NP" ;; esac ;;
    /data/adb/modules/antiwipe_guard|/data/adb/modules/antiwipe_guard/*|\
    /data/adb/antiwipe_guard|/data/adb/antiwipe_guard/*)
      blocked "cp 写防护模块 $NP" ;;
  esac
  return 0
}

check_ln() {
  _dst=
  for _a in "$@"; do
    case "$_a" in -*) continue ;; esac
    _dst=$_a
  done
  [ -n "$_dst" ] || return 0
  resolve "$_dst"
  is_blk "$NP" && blocked "ln 块设备 $NP"
  case "$NP" in
    /system/*|/vendor/*|/product/*|/odm/*|/system_ext/*|/apex/*|/bin/*|/sbin/*|/etc/*)
      blocked "ln 写系统分区 $NP" ;;
    /data/adb/modules/antiwipe_guard|/data/adb/modules/antiwipe_guard/*|\
    /data/adb/antiwipe_guard|/data/adb/antiwipe_guard/*)
      blocked "ln 写防护模块 $NP" ;;
  esac
  return 0
}

check_tee() {
  CHECK_RECURSIVE=0
  for _a in "$@"; do
    case "$_a" in -*) continue ;; esac
    resolve "$_a"
    is_blk "$NP" && blocked "tee 写块设备 $NP"
    is_prot "$NP" && blocked "tee 写受保护路径 $NP"
  done
  return 0
}

check_find() {
  _del=0; _exec=0
  for _a in "$@"; do
    case "$_a" in -delete) _del=1 ;; -exec|-execdir|-ok) _exec=1 ;; esac
  done
  [ "$_del" = 1 ] || [ "$_exec" = 1 ] || return 0
  for _a in "$@"; do
    case "$_a" in -*) continue ;; esac
    resolve "$_a"
    if is_prot "$NP" || [ "$NG" = 1 ] || media_root "$NP"; then
      [ "$_del" = 1 ] && blocked "find -delete $NP"
      if [ "$_exec" = 1 ]; then
        for _b in "$@"; do
          case "${_b##*/}" in
            rm|rmdir|dd|shred|mv|unlink|truncate|fallocate|mkfs*|mke2fs|mkswap|wipefs|\
            fdisk|sfdisk|parted|sgdisk|gdisk|sh|bash|chmod|chown|cp|ln|tee)
              blocked "find -exec $_b $NP" ;;
          esac
        done
      fi
    fi
  done
  return 0
}

check_chmod() {
  _rec=0
  for _a in "$@"; do
    case "$_a" in --recursive) _rec=1 ;; -*) case "$_a" in *[rR]*) _rec=1 ;; esac ;; esac
  done
  # 777/666 这种把口子全开的，就算不递归也拦
  _mode=
  for _a in "$@"; do
    case "$_a" in -*) continue ;; *) _mode=$_a; break ;; esac
  done
  _ww=0
  case "$_mode" in *777*|*666*|*o+w*|*a+w*|*o=rwx*) _ww=1 ;; esac
  _first=1
  for _a in "$@"; do
    case "$_a" in -*) continue ;; esac
    [ -n "$_a" ] || continue
    # 第一个非选项参数是权限位 / 属主，不按路径解析
    if [ "$_first" = 1 ]; then _first=0; continue; fi
    resolve "$_a"
    is_blk "$NP" && blocked "$CMD 块设备 $NP"
    case "$NP" in
      /data/adb/modules/antiwipe_guard|/data/adb/modules/antiwipe_guard/*|\
      /data/adb/antiwipe_guard|/data/adb/antiwipe_guard/*)
        blocked "$CMD 防护模块 $NP" ;;
    esac
    if [ "$_rec" = 1 ] && is_prot "$NP"; then blocked "$CMD -R 受保护 $NP"; fi
    if [ "$_ww" = 1 ] && is_prot "$NP"; then blocked "$CMD 放宽权限到 $NP"; fi
  done
  return 0
}

# 格式化/分区工具：仅查看类参数放行
check_tool() {
  for _a in "$@"; do
    case "$_a" in -h|--help|-V|--version|--list|-l|--list-all|print) return 0 ;; esac
  done
  blocked "分区/格式化工具"
}

check_write_prot() {
  for _a in "$@"; do
    case "$_a" in -*) continue ;; esac
    [ -n "$_a" ] || continue
    resolve "$_a"
    is_blk "$NP" && blocked "$CMD 块设备 $NP"
    is_prot "$NP" && blocked "$CMD 受保护路径 $NP"
  done
  return 0
}

# 保护本模块进程：不允许被 kill/pkill 干掉
check_kill() {
  for _pf in "$ST/daemon.pid" "$ST/supervisor.pid" "$ST/inotify.pid" "$ST/watchdog.pid"; do
    _vp=$(toy cat "$_pf" 2>/dev/null)
    [ -n "$_vp" ] || continue
    for _a in "$@"; do
      case "$_a" in -*) continue ;; esac
      [ "$_a" = "$_vp" ] && blocked "kill 防护进程 $_vp"
    done
  done
  for _a in "$@"; do
    case "$_a" in
      -1|--signal) blocked "kill 全部进程" ;;
    esac
    case "$_a" in
      *awg_rt*|*antiwipe_guard*|*guard.sh*|*awg_st*) blocked "pkill 防护模块" ;;
    esac
  done
  return 0
}

check_loopdev() {
  for _a in "$@"; do
    case "$_a" in -a|-l|--list|--help|-h|-V|info) return 0 ;; esac
  done
  blocked "$CMD 操作回环/设备映射"
}

case "$CMD" in
  rm|rmdir|unlink) check_rm "$@" ;;
  dd) check_dd "$@" ;;
  mount) check_mount "$@" ;;
  umount) check_umount "$@" ;;
  mv) check_mv "$@" ;;
  cp|install) check_cp "$@" ;;
  ln) check_ln "$@" ;;
  tee) check_tee "$@" ;;
  find) check_find "$@" ;;
  setenforce) check_setenforce "$@" ;;
  su) check_su "$@" ;;
  chmod|chown) check_chmod "$@" ;;
  kill|pkill|killall) check_kill "$@" ;;
  shred|truncate|fallocate) check_write_prot "$@" ;;
  chattr|mknod) blocked "$CMD 危险工具" ;;
  losetup|dmsetup) check_loopdev "$@" ;;
  blkdiscard|fstrim)
    for _a in "$@"; do
      case "$_a" in -h|--help|-V|--version) return_ok=1 ;; esac
    done
    [ "${return_ok:-0}" = 1 ] || blocked "$CMD 丢弃/擦除"
    ;;
  mkfs|mkfs.*|mke2fs|mkswap|wipefs|fdisk|sfdisk|parted|sgdisk|gdisk|format|flash|erase)
    check_tool "$@" ;;
esac

if [ "$TESTMODE" = 1 ]; then
  printf 'ALLOW %s\n' "$CMD"
  exit 0
fi

origexec "$@"
