# Liuhua防格机模块 v1.0

**频道: @vip_Liuhua**

手机 Root 后最怕什么？一条 `rm -rf /data` 或一个"一键清理"脚本，几秒钟机子就废了。

Liuhua防格机做的事很简单：**格机脚本跑不动，跑得动也跑不完，跑完了也能救回来。**

## 三重防护

- **命令拦截**：rm / dd / mount 这些命令在入口就被检查，删 /data、写分区、格式化直接拒绝，发起脚本的父 shell 一起终止，后面的命令跑不到
- **内核只读锁**：关键分区在内核层锁只读，脚本再快也写不进盘，自动避开 /data 所在磁盘
- **事件补救**：锁屏库、包管理库被删秒级补回，SELinux 被关自动拉回

## 兼容

Magisk / KernelSU / APatch 通刷。刷入重启即生效，无需配置。

## 常用命令

```
sh /data/adb/modules/antiwipe_guard/service.sh status   # 看状态
sh /data/adb/modules/antiwipe_guard/service.sh log      # 看拦截记录
sh /data/adb/modules/antiwipe_guard/service.sh unlock 5 # 刷机前临时放行 5 分钟
```

## 说明

- 拦截只针对 root 环境，不影响普通 App 使用
- 需要刷机 / OTA 时先执行 unlock，完事重启自动恢复防护
- 纯本地运行，无联网、无上传

**反馈与更新: @vip_Liuhua**
