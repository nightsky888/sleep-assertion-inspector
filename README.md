# Sleep Assertion Inspector

一个轻量的 macOS 原生小工具，用来检查是谁正在阻止屏幕熄灭、系统睡眠或维持其他电源断言。

它读取 `pmset -g assertions`，把相关进程整理成表格，并允许你选择第三方进程后结束它们。适合排查「Mac 为什么一直不熄屏 / 不睡眠」这类问题。

## 功能

- 检查阻止熄屏、阻止睡眠、用户活动、网络活动、外部媒体等电源断言
- 显示影响类型、进程名、PID、用户、断言类型、断言名称和命令路径
- 支持多选后结束进程
- 支持强制结束进程
- 支持一键选择可结束项
- 对第三方系统服务按需弹出 macOS 管理员授权
- 保护 `powerd`、`WindowServer`、`coreaudiod` 等核心系统进程，避免误杀
- 点击窗口左上角关闭按钮会直接退出 App
- 支持点击“刷新检查”或按 `Command-R` 重新检查

## 直接下载

可以从 GitHub Releases 下载已经打包好的 App：

[下载最新版](https://github.com/nightsky888/sleep-assertion-inspector/releases/latest)

下载 `SleepAssertionInspector-v1.0.0.zip` 后解压，双击 `熄屏与睡眠阻止检查器.app` 运行。

## 系统要求

- macOS 13 或更新版本
- Swift 编译器和 Xcode Command Line Tools

## 构建

```sh
./build.sh
```

构建完成后会生成：

```text
熄屏与睡眠阻止检查器.app
```

你可以双击运行，也可以复制到 `~/Applications`：

```sh
cp -R "熄屏与睡眠阻止检查器.app" ~/Applications/
```

## 工作原理

App 会执行：

```sh
pmset -g assertions
```

然后解析 `Listed by owning process` 部分，将每条电源断言映射到对应 PID，并通过 `ps` 补充进程路径、用户和启动参数。

当你结束进程时，App 会优先向目标进程发送 `SIGTERM`；如果选择“强制结束所选”，则发送 `SIGKILL`。如果目标进程不属于当前用户，App 会通过系统授权弹窗请求管理员权限。

## 注意

结束进程可能会中断投屏、远程控制、音频驱动、下载任务或其他正在运行的服务。请先确认列表里的进程确实是你想停止的程序。

系统核心进程会被保护，不会被这个工具结束。

## License

MIT
