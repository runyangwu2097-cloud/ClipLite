# 在 Windows 上开发 ClipLite

目标环境为 Windows 11 x64。现有工程是第一阶段的 WPF 剪贴板客户端，已实现托盘、历史列表、搜索、固定、删除和复制粘贴。macOS v1.5.0 可作交互参考，Windows 暂未实现截图、OCR、图片缩略图和设置页。详细快捷键和数据限制见 [Windows 使用说明](README.md)。

## 第一次启动

安装 Git 和 .NET 10 SDK，在普通权限的 PowerShell 中执行以下命令。已有仓库时，在仓库根目录执行 `git pull --ff-only`，再进入 `windows` 目录即可。

```powershell
git clone https://github.com/runyangwu2097-cloud/ClipLite.git
Set-Location ClipLite\windows
dotnet --list-sdks
dotnet restore .\ClipLite.slnx
dotnet build .\ClipLite.slnx -c Release --no-restore
dotnet run --project .\Tests\Tests.csproj -c Release --no-build
dotnet run --project .\ClipLite\ClipLite.csproj -c Release --no-build
```

逐条运行，遇到错误先停下。SDK 列表应包含 10.0.x。测试程序逐项输出 PASS，紧接着运行 `$LASTEXITCODE` 应得到 0。首次还原需要能访问 NuGet。

应用启动后查看系统托盘，包括隐藏图标。打开记事本，复制一段新文字，再按 Ctrl+Alt+V 选择记录并回车。启动前的剪贴板内容不会自动进入历史。调试时可以打开 [ClipLite.slnx](ClipLite.slnx)，选择 ClipLite 项目启动，在 Panel.Main 设置断点。

**关掉浮窗后进程仍在运行。** 重新构建前从托盘退出，避免单实例互斥导致新进程直接退出，或文件被占用。改完代码后从 build 步骤重新执行，修改依赖后先 restore。

## 从哪里改

| 要排查的行为 | 代码入口 |
| --- | --- |
| 启动、单实例、托盘、窗口消息 | [Panel.xaml.cs](ClipLite/Panel.xaml.cs) 中的 Main、构造函数、Message |
| 剪贴板采集、暂停、锁屏与休眠恢复 | Panel.Capture 和 [CaptureGate.cs](Core/CaptureGate.cs) |
| SQLite 存储、搜索、置顶与容量限制 | [History.cs](Core/History.cs) |
| 列表、焦点与键盘交互 | [Panel.xaml](ClipLite/Panel.xaml) 和 Panel 的 Toggle、Refresh、Keys |
| 复制后回到原窗口粘贴 | Panel.Choose 和 [Native.cs](ClipLite/Native.cs) 中的 Paste |
| 核心逻辑回归 | [Tests/Program.cs](Tests/Program.cs) |

采集时用剪贴板序列号判断内容是否变化。应用自己写入后通过 gate.Skip 跳过这次变化。排查重复记录时先检查这两处。排查粘贴错窗口时检查目标窗口、进程和剪贴板序列号。通过托盘打开时只复制，可在目标窗口手动按 Ctrl+V。

## Windows 主机验收

先在独立测试账户使用虚构数据。开发版和便携版共用 `%LocalAppData%\ClipLite\history.db`，退出或更换程序目录不会清除历史。数据库没有额外加密，避免在问题报告中附上真实剪贴板内容或数据库。

1. 先跑控制台测试，再按 [实机检查清单](README.md#windows-实机检查待执行) 验证记事本、画图、输入法、缩放、快捷键冲突、锁屏和恢复。控制台测试只引用 Core，无法验证 WPF 和系统交互。
2. 优先复现启动、采集、检索、粘贴、退出重启这一整条流程。遇到问题记录 Git 提交、系统版本、SDK 版本、显示缩放、目标应用、最小复现步骤和预期结果。
3. 修改存储或采集规则时，在 Tests/Program.cs 添加对应断言。Windows 改动集中在本目录，仓库根目录的 scripts/deploy 和 scripts/release 用于 macOS。

## 生成本机测试包

在 windows 目录退出正在运行的 ClipLite 后执行以下命令。

```powershell
dotnet publish .\ClipLite\ClipLite.csproj -c Release -r win-x64 --self-contained true -o .\ClipLite\bin\preview
Compress-Archive -Path .\ClipLite\bin\preview\* -DestinationPath .\ClipLite\bin\ClipLite-win-x64.zip -Force
```

将 ZIP 完整解压到新目录，再启动 ClipLite.exe，复测托盘、呼出和粘贴。该包用于本机验证，未签名。提交前用 `git status --short` 检查变更，避免带入构建产物、数据库或调试截图。
