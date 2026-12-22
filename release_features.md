# FlClash 自定义增强功能摘要

> 本文件维护各版本通过 editor-fixes.patch 引入的功能特性，CI 构建时会自动附加到 GitHub Release 说明中。
> 每次发布新版本前更新本文件，只保留当版本新增与修改的内容。

---

## v0.9.16（配置页搜索定位与节点 WS Host/Path 编辑）

### 新增
- **配置页搜索与定位**：配置页顶部新增与代理页一致的搜索与定位功能，支持按配置名称（含拼音首字母）过滤，并可用定位按钮跳转到当前配置；搜索无结果时显示空状态。
- **节点 WS Host / Path 编辑**：托管模式节点编辑弹窗（vmess / vless / trojan）新增 `wshost` 与 `path` 选项，读写 `ws-opts.headers.Host` 与 `ws-opts.path`，填写后自动启用 `network: ws`，并保留其余 `ws-opts` 字段。

### 功能
- 保留 v0.9.15 全部功能：托管模式独立配置与托管节点注入、后台切换节点与填表编辑节点、节点备份导出与测速排序、通知栏显示核心真实节点、YAML 编辑器增强、DNS 校验、收藏节点、仪表盘卡片、Geo 镜像预设、浅色模式、拼音/设置搜索与多语言。

### 测试
- 补丁已通过 `node tool/patch.cjs verify`（95 个文件 / 20 项功能 / 122 个标记），CI 构建时重新应用补丁并校验。
- 本机未安装 Flutter / Dart SDK，未运行本地 `flutter analyze` / `flutter test`，编译与打包由 GitHub Actions 验证。
