# ClipLite 上架 Mac App Store 准备清单

当前本机开发包用于自测。App Store 版需要单独配置签名、沙盒和发布流程。

## 先做可行性验证

- [ ] 在完整 Xcode 中建立 macOS App 归档方案，设置团队、App ID、版本号、图标和商店签名。用测试账户启用 App Sandbox 并验证首次启动、登录启动、全局快捷键和历史库位置。保留原有本机版和测试数据隔离。[Apple 沙盒要求](https://developer.apple.com/documentation/security/app-sandbox)
- [ ] 重点验证自动粘贴和自动滚动。当前 Clipboard.swift 与 ScrollCapture.swift 都检查辅助功能权限，向其他进程投递事件。Apple 将辅助应用使用辅助功能 API 列为沙盒不兼容场景。需要实测这两条路径，不能假设普通版本的权限在沙盒内照常有效。若受限，商店版明确提供复制后手动 ⌘V 和手动滚动拼接，并同步修改所有提示与商店描述。[沙盒兼容性说明](https://developer.apple.com/documentation/security/protecting-user-data-with-app-sandbox)
- [ ] 验证图片解码子进程、SQLite 和图片文件读写、通过保存面板导出 PNG、截屏与长图、Vision 识别。单独设计历史数据迁移，避免覆盖或删除原库。
- [ ] 首次启用历史前说明采集范围、暂停和保留策略，明确征得同意。截屏和滚动期间提供清晰提示。验证拒绝和撤销权限后仍能使用其余功能。隐私政策说明本地存储、敏感信息风险、清除和联系方式，在应用内与商店均提供链接。[审核指南 2.4.5、2.5.14、5.1.1](https://developer.apple.com/app-store/review/guidelines/)

## 准备提交

- [ ] 加入 Apple Developer Program，确认账号、协议与团队角色。年费通常为 99 美元，按当地价格结算。[注册说明](https://developer.apple.com/help/account/membership/program-enrollment)
- [ ] 在 App Store Connect 创建 macOS 应用，准备名称、副标题、分类、描述、关键词、支持网址、隐私网址、年龄分级、价格与地区、审核联系人和出口合规回答。审核备注说明菜单栏入口、权限触发和拒绝后的操作。[提交步骤](https://developer.apple.com/help/app-store-connect/manage-submissions-to-app-review/submit-an-app)
- [ ] 使用合成数据制作真实商店版截图，展示搜索、截图标注和长图，避开真实剪贴板和个人信息。[截图规格](https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications)
- [ ] 审核实际数据流，填写 App Privacy，检查所用 API 是否要求隐私清单。测试干净安装及升级，使用 Xcode Archive 验证并上传，选择构建后提交审核。[隐私信息](https://developer.apple.com/help/app-store-connect/manage-app-information/manage-app-privacy) · [归档与分发](https://developer.apple.com/documentation/xcode/distributing-your-app-for-beta-testing-and-releases/)
