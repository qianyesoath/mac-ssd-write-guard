# Mac SSD Write Guard 0.1

A small, local monitor for **Apple Silicon Macs**. It measures how much the startup Mac writes to its internal *disk0* and warns after a large increase. It does not diagnose wear or block writes. No background loop, admin access, package manager, telemetry, or automatic app shutdown. It never edits development tools, source, caches, or their logs.

## Quick start

Run from Terminal in your signed-in graphical session. Review the files before installing.

| Command | What it does |
|---|---|
| ./guard.sh install --dry-run | Validates the shell and property-list files without installing. |
| ./guard.sh install | Installs only this utility and registers its user-level Login Agent. Existing files are never overwritten intentionally. |
| ./guard.sh status | Checks agent registration and shows the latest local events. |
| ./guard.sh test | Explicitly opens a native 25-second test dialog. This checks desktop delivery from Terminal; it does **not** certify the background agent's GUI delivery on every macOS version. |
| ./guard.sh uninstall | Unloads the agent, removes only its executable and property list, and keeps the small local reports. |
| ./guard.sh uninstall --purge-report-data | Additionally removes the utility's own sample and event files; no recursive removal. |

Log file: "$HOME/Library/Application Support/Mac SSD Write Guard/monitor.log". To read optional SMART fields when smartctl is already present on a standard installation path, run ./ssd_monitor.sh --smart from this source folder. Missing SMART access does not stop the host-write monitor. No utility here installs smartctl or asks for elevation.

## Scope and limits

- The agent samples every 15 minutes while you're signed in. It does not run while the Mac sleeps or while you are signed out. Calendar events missed during sleep are coalesced when the Mac wakes; the tool does not reconstruct missing samples or wake the Mac.
- It alerts when measured host writes are **over 100 GB in approximately one hour** or **over 500 GB in a rolling 24-hour window**. GB means 1 billion bytes. A matched window allows at most two minutes of endpoint tolerance. It waits for a comparable interval and never extrapolates a short sample. A reboot, observed counter reset, wall-clock jump, or driver change starts a new baseline. When verified data is not available, no alert is inferred. Large alert windows can legitimately include sleep. Alert cooldown is six hours for the short window and 24 hours for the long one.
- These are investigation thresholds, not SSD safety ratings, wear estimates, lifetime writes, or a diagnosis of hardware failure. Counter availability and alert loading are not guaranteed on all macOS releases. A popup can be missed if the GUI is unavailable; check the event log. If disk0 isn't your internal startup drive, **don't install this version**.
- The monitor keeps at most 120 small samples, a bounded local event log, and no per-process, account, device serial, or file-content data. A run handles only the named startup-disk counter; this is not a toolkit to relocate caches or alter synchronization.
- When you see an alert, open **Activity Monitor → Disk**. Record the same processes' **Bytes Written** at two times roughly a minute apart (same PID), and compare their increases, not lifetime rankings and not the size of a log file. First check whether a legitimate build, initial cloud/photo sync, or backup is running. If you find a recurring AI-log/write problem, cap command output **before** it reaches the tool, avoid endless retries, and stop only the affected job after checking what depends on it. Rotation limits retained disk space; it is not a write-rate limiter. Protect irreplaceable data with an independent backup before considering any cleanup or moves.

## 验证和使用（中文）

**适用于 Apple 芯片 Mac，当前图形账户已登录，且内置启动盘确实是 disk0。** 在终端执行 ./guard.sh install --dry-run 先做静态检查；执行 ./guard.sh install 才在当前账户安装。./guard.sh status 查看后台任务与最近记录；./guard.sh test 单独弹一次测试框，不改系统设置。启动盘记录只靠系统自带计数。已有 smartctl 才可用 ./ssd_monitor.sh --smart 查看健康信息，未安装或系统不允许读取时不会自动提权。

每 15 分钟采样，不会唤醒电脑。休眠期间漏的检查在唤醒时合并跑一次，时间不对就不补算。对齐同一次启动的计数后，约 1 小时超过 100 GB、滚动约 24 小时超过 500 GB 才提醒；不是说写到这个数字必坏，不会自动关软件。收到提醒，打开**活动监视器 → 磁盘**，间隔约一分钟对同一进程的「已写入字节」做差。这样才能区分正常同步、编译、模拟器和异常日志；别拿某个日志文件的大小冒充写入量。状态记录只在本机，极小，不写聊天或照片内容。

卸载：./guard.sh uninstall（保留自带小日志）；如也要移除本工具自己的日志和采样，明确执行 ./guard.sh uninstall --purge-report-data。不删任何原有项目、缓存或其他工具的数据。

## Tests / 测试

Run ./tests/test-monitor.sh on macOS. Tests use only short-lived synthetic files in a freshly created temporary fixture folder and never show a dialog. Static checks do not prove login-session delivery; verify an explicit dialog and the initial baseline on an authorized target after installation.

Background scheduling reference: [Apple launchd property-list manual](https://github.com/apple-oss-distributions/launchd/blob/main/man/launchd.plist.5).


## Preview release / 预览版

The monitor core has been used on Apple Silicon M3 and M5 Macs. This public installer was checked without replacing those existing monitors. Live background alert delivery has not been independently confirmed for every supported setup. Do not install two copies of a write monitor to test this one.

监控核心已在 M3、M5 实际读取写入量；公开版安装器已做静态预检，没有覆盖这两台机器上的现有监控。真实后台弹窗尚未逐版本验证。如已有同类监控，不建议叠装。

Related projects, not dependencies: [MacMonitor](https://github.com/ryyansafar/MacMonitor) shows live system and process activity; [SSD Scope](https://github.com/ChakkritGit/SSD-Scope-for-Mac) focuses on drive health and activity. No source from either project is bundled.

License: [MIT](LICENSE).
