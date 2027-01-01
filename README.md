# Liuhua防格机模块

**Magisk / KernelSU / APatch 通用 · 刷入重启即生效 · 无联网**

手机 Root 后最怕什么？一条 `rm -rf /data` 或一个"一键清理"脚本，几秒钟机子就废了。

Liuhua防格机做的事很简单：**格机脚本跑不动，跑得动也跑不完，跑完了也能救回来。**

## 三重防护

- **命令拦截**：`rm` / `dd` / `mount` 等命令在入口检查，删 `/data`、写分区、格式化直接拒绝，发起脚本的父 shell 一起终止，后面的命令跑不到
- **内核只读锁**：关键分区在内核层锁只读，脚本再快也写不进盘，自动避开 `/data` 所在磁盘
- **事件补救**：锁屏库、包管理库被删秒级补回，SELinux 被关自动拉回

## 使用

Magisk / KernelSU / APatch 直接刷入 zip，重启生效，无需配置。

```sh
sh /data/adb/modules/antiwipe_guard/service.sh status    # 查看状态
sh /data/adb/modules/antiwipe_guard/service.sh log       # 查看拦截记录
sh /data/adb/modules/antiwipe_guard/service.sh unlock 5  # 刷机前临时放行 5 分钟
```

拦截只针对 root 环境，不影响普通 App 使用；刷机或 OTA 前先执行 `unlock`，重启后自动恢复防护。纯本地运行，无联网、无上传。

---

# Liuhua Anti-Brick Guard

**Universal for Magisk / KernelSU / APatch · Flash & reboot to protect · No network**

What's the scariest thing after rooting? One `rm -rf /data`, or a "one-click cleaner" script — your phone is dead in seconds.

Liuhua Anti-Brick Guard keeps it simple: **wipe scripts can't start, can't finish, and even if they do, the system recovers.**

## Three Layers

- **Command interception**: `rm`, `dd`, `mount` and friends are checked at the entry point. Deleting `/data`, writing partitions, or formatting is rejected immediately, and the parent shell of the calling script is killed too — so the next line never runs.
- **Kernel read-only lock**: critical partitions are locked read-only at the kernel layer. No matter how fast the script is, writes never reach the disk; the disk holding `/data` is automatically excluded.
- **Event recovery**: lockscreen and package databases are restored within seconds if deleted, and SELinux is forced back on if disabled.

## Usage

Flash the zip in Magisk / KernelSU / APatch and reboot. No configuration needed.

```sh
sh /data/adb/modules/antiwipe_guard/service.sh status    # show status
sh /data/adb/modules/antiwipe_guard/service.sh log       # show block log
sh /data/adb/modules/antiwipe_guard/service.sh unlock 5  # temporary 5-min bypass (for flashing)
```

Interception applies to root processes only; normal apps are unaffected. Run `unlock` before flashing or OTA — protection resumes automatically after reboot. Runs entirely offline: no network, no telemetry.
