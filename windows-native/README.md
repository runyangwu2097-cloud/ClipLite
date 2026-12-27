# ClipLite 1.5.0 for Windows

适用于 Windows 11 x64。解压后运行 ClipLite.exe。此包未签名，无需安装 .NET。先从托盘退出 C# 版，避免热键冲突。首次使用请在引导页选择是否启用记录。托盘右键可打开设置、暂停记录或退出。

- Ctrl+Alt+V 打开历史，输入关键词筛选，方向键选择，回车粘贴。
- Ctrl+Alt+A 在鼠标所在显示器截图，可调整选区、标注、复制、保存、贴图或调用系统 OCR。识别语言取决于系统语言组件。
- Ctrl+Alt+X 滚动截图。动态页面、固定栏和不响应滚轮消息的应用可能影响拼接。

原生版将历史和配置单独保存在 %LOCALAPPDATA%\ClipLiteNative，不导入 C# 数据。历史库没有额外加密，复制敏感内容前请暂停。切回旧版时先退出原生版。

历史、托盘菜单、设置、关于和预览支持亚克力背景，受系统透明效果与高对比度选项影响。界面以 Segoe UI 为主，中文由系统回退。使用 ClipLite.exe --guide 可直接打开关于与使用指南。图片预览可拖动、缩放、适应窗口，按空格返回。

## 从源码构建

本机使用 LLVM-MinGW 20261215 UCRT x64 及 Microsoft.Windows.CppWinRT 3.1.261203.4。可通过脚本参数指定工具链、CppWinRT 包及生成目录。在 windows-native 中执行 PowerShell 命令。

~~~powershell
& C:\code\cppwinrt\bin\cppwinrt.exe -input local -output C:\code\projection -include Windows.Media.Ocr Windows.Graphics.Imaging Windows.Foundation Windows.Storage.Streams Windows.Globalization Windows.System Windows.UI Windows.ApplicationModel Windows.Devices Windows.Security Windows.Networking
.\build.ps1 -Test
.\out\NativeTests.exe
.\package.ps1
~~~

网页测试需先在独立 Chrome 窗口打开 W3C XML 1.0 第五版规范并保证桌面空闲，再执行 .\out\NativeTests.exe --web。程序会最大化该窗口并滚动抓图，结果写到当前目录的 web.png。第四版页面有固定提示条，使用 --web --banner 单独校验遮挡范围之外的内容。

测试会短暂操作鼠标、打开测试窗口并截图，请在空闲桌面运行。另有交互测试 .\out\NativeTests.exe --clipboard，需要退出其他剪贴板工具并先保存重要内容。它会临时改写剪贴板、发送真实快捷键并尝试恢复原内容。测试程序不随包分发。打包脚本生成 out/ClipLite-Native-win-x64.zip 并校验解压文件。
