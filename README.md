# ClipLite

ClipLite 是 Apple Silicon Mac 上的本地剪贴板管理器。它常驻菜单栏，记录启动后复制的纯文本和静态图片。用快捷键打开历史，输入文字筛选，回车即可选取。

需要 macOS 13 或更高版本。当前交付为 arm64 本地构建，使用 Swift、AppKit、SQLite 和系统框架。最低版本由 SMAppService 等接口决定，实机测试环境见[性能报告](docs/performance-report.md)。

## 安装与首次使用

1. 解压 `dist/ClipLite-arm64.zip`，将 ClipLite.app 放入「应用程序」，双击运行。菜单栏会显示剪贴板图标，Dock 不显示图标。当前版本仅做本机 ad hoc 签名，未做 Developer ID 公证。对于来自网络的副本，建议核对源码并在本机构建，无需关闭系统安全保护。
2. 如果 Maccy 已占用 ⌘⇧C，请从菜单栏打开 ClipLite 的「设置」，改选 ⌘⇧B 等空闲组合，点击「应用更改」。失败时原有效键位保留。登录启动默认关闭。
3. 复制一段文本，稍等约半秒，按 ⌘⇧C 搜索。复制前已存在于剪贴板的内容不会被导入。
4. 自动粘贴需要在「系统设置 → 隐私与安全性 → 辅助功能」中添加并启用当前路径的 ClipLite.app。可从 ClipLite 设置跳转。更新或移动本机签名的应用后可能需要重新授权。系统若另行询问剪贴板读取权限，按使用意愿选择。未授予辅助功能权限时，选择记录会复制到系统剪贴板，请在目标应用按 ⌘V。

| 操作 | 键位 |
| --- | --- |
| 打开或收起 | ⌘⇧C，设置可选其他组合 |
| 选择 | ↑ / ↓，到页边界翻页，也可用右下角箭头 |
| 粘贴 | Return、点击记录或 ⌘1 至 ⌘9 选择本页对应行 |
| 固定或取消固定 | ⌘P |
| 删除当前记录 | ⌘⌫，立即生效 |
| 关闭且不改写剪贴板 | Esc 或切换到其他窗口 |

搜索支持中文、英文大小写不敏感、代码片段和顺序模糊匹配。例如输入 `gst` 可以找到 `git status`。连续命中排在模糊命中之前，同级内固定项优先。链接和代码保留原始纯文本。若原应用已退出、焦点恢复失败或权限不足，改为手动粘贴。

## 隐私和保留策略

- 临时处理敏感信息前可在菜单栏暂停采集，恢复时跳过暂停期间的内容。已知机密和临时标记会被跳过。**没有敏感标记的密码、令牌和个人信息仍可能入库。**
- 每约 500 ms 检查变化。多次快速覆盖或提供方延迟返回时，只能保证读取最后仍可用的内容。支持 PNG、TIFF 和 JPEG，不还原文件、富文本、动态效果，不提供同步或 OCR。
- 数据位于 `~/Library/Application Support/ClipLite/`，无网络服务，无遥测。SQLite 和图片文件未单独加密。请保护本机账户和备份。选中时可将历史写回系统剪贴板，其他剪贴板工具也可能读取。
- 默认未固定文本保留 1,000 条、30 天，图片 100 条、3 天。单项上限为文本 1 MiB，图片编码 20 MiB 且不超过 3,300 万像素。默认内容预算 200 MiB，含固定项和缩略图。降低限制可能立即淘汰记录。
- 菜单栏可清除未固定项或全部记录，确认前会显示条数。**清除历史不清除系统剪贴板**。设置可查看实际文件大小与进程内存、释放缩略图缓存。退出或卸载前如需清除历史，先选择清除全部，再退出并移走应用。

## 从源码构建

安装 Apple Command Line Tools，在仓库根目录运行以下命令。无需下载 Swift 包。

```sh
scripts/build
scripts/package-check
open dist/ClipLite.app
```

构建使用 `swiftc -O -whole-module-optimization` 和系统 iconutil、codesign、ditto。生成 `dist/ClipLite.app` 和 `dist/ClipLite-arm64.zip`。云盘同步目录可能给 .app 附加 Finder 元数据，因此打包和签名校验在临时目录完成。若严格校验提示资源分叉，请使用已校验的 ZIP 解压到本地应用目录。

## 验证

需要 Python 3.10+、已登录的图形桌面和可用的 vmmap。测试创建独立数据库、专用剪贴板和合成图片，不向其他应用发送粘贴事件。功能测试会短暂注册 ⌘⇧F19 检查冲突。浮窗测试会切换前台，请使用空闲测试账户，按顺序执行。

```sh
scripts/check
scripts/check --diagnostic P02 P03 P04 P05 P06 P08
scripts/check P01 P02 P03 P04 P05 P06 P08 | tee .build/short.log
scripts/check P07 | tee .build/72h.log
scripts/package-check
```

快速诊断保留数据量，仅取一次即时样本。常规短测每项三轮，包含预热、采样和 P01 的十分钟 CPU 测量。P07 需独占测试桌面连续运行 72 小时。测试输出在终端，界面快照在 .build 下。请查看[功能报告](docs/test-report.md)、[性能报告](docs/performance-report.md)、[架构设计](docs/architecture.md)和[验收规范](docs/requirements.md)。

[MIT 许可证](LICENSE)

运行 `scripts/results` 可汇总 docs/results 下已完成的轮次。也可指定日志文件，例如 `scripts/results .build/short.log`。表中峰值为主进程与解码进程的历史峰值之和，表示上界。对比稳定值时也要查看日志里每组 30 次采样的实际跨度。

也可用 `scripts/soak start` 在当前桌面会话后台启动 P07，`scripts/soak status` 查看状态，`scripts/soak stop` 停止。使用独立测试账户以免影响日常输入。它会每小时短暂激活测试浮窗 10 次，日志保存在 `.build/soak/run.log`，不修改睡眠、锁屏或登录设置，不会自动重启。应用退出、电脑休眠、锁屏或切换前台可能中断测试，必须检查逐小时日志和起止时间后再判断结果。
