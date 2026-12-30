# CopyUp TODO

## 产品体验

- [x] 支持从历史收藏图片，清空历史或移走原文件后仍可粘贴图片。
- [ ] 核对中文和英文用户可见文案。
- [ ] 核心功能稳定后，统一处理 App 图标、隐私政策和官网发布页。

## 免费版 / App Store 版

- [x] 官网免费版最多保存和展示 10 条剪贴板历史，不提供购买或解锁。
- [x] 官网版保留已有收藏，少于 5 条时允许新增，批量导入超限时整批取消。
- [x] App Store 付费完整版不限制历史和收藏数量。
- [ ] 高级搜索功能暂不实现。
- [ ] 后续高级功能只进入 App Store 版，不回填到官网免费版。

## 发行

- [x] 配置 Mac App Store 版的独立构建目标、Bundle ID 和 App Sandbox。
- [ ] 在签名后的沙盒版本中验证剪贴板记录、Finder 图片收藏和辅助功能粘贴。
- [ ] 完成 Apple Distribution 签名和 App Store Connect 上传。
- [x] Sparkle 只保留在官网版。
- [ ] 官网版继续使用 Developer ID、公证和 Sparkle 分发。
- [x] 移除 Firebase、崩溃上报脚本和相关设置。
