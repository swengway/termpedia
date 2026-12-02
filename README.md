# 令典 Termpedia（HarmonyOS）

> **令典（Termpedia）** 是一个运行在 HarmonyOS（鸿蒙）上的 **离线命令速查应用**：内置近万条 Linux 命令，支持推荐流、搜索、分类、收藏、命令详情、以及权限/时间戳两个实用工具。

---

## ✨ 功能特性

- **探索推荐流**：基于「常用命令权重 + 会话随机」的分级推荐，常用命令优先、冷门命令靠后，每次进入应用顺序都会刷新；列表支持**无限滚动**。
- **搜索**：命令名/描述模糊搜索，带**搜索历史**。
- **分类筛选**：按一级分类下拉筛选，左侧统计随分类联动（「全部」显示总数）。
- **收藏**：详情页一键收藏 / 取消，收藏页集中管理。
- **命令详情**：快速示例（TLDR）、语法、参数、退出状态、相关文件、注意事项、安装、相关命令、历史等分区展示；**代码块支持一键复制**。
- **实用工具**（工具 Tab）：
  - **权限转换器**：数字权限（如 `644`）与符号权限（如 `rw-r--r--`）互转，权限矩阵勾选、常用权限预设、生成并复制 `chmod` 命令。
  - **时间戳转换器**：Unix 时间戳与日期时间互转（支持秒 / 毫秒）。
- **下拉刷新 / 返回顶部**：首页下拉重新加载推荐；列表滚动离顶后右下角出现小号回顶按钮，点击**平滑回顶**。
- **设置中心**：深色模式、沉浸光感、按压光效、震动反馈、中/EN 语言切换、关于信息。
- **沉浸光感（HarmonyOS 7 / API 26）**：底部悬浮页签、开关、提示气泡等接入系统材质；关闭开关自动降级；在低版本自动回退，保证 6.x 兼容。

---

## 🧱 技术栈

- 语言 / 框架：**ArkTS + ArkUI（声明式 UI）**
- 存储：**RelationalStore（关系型数据库）**，首次启动从 `rawfile` 的 JSON 种子数据导入
- 能力：`@kit.ArkUI`（`window`、`uiMaterial`）、`@kit.SensorServiceKit`（vibrator 震动）、`@kit.BasicServicesKit`（pasteboard 剪贴板）
- 目标版本：`targetSdkVersion 26.0.0`，`compatibleSdkVersion 6.1.1(24)`

---

## 📁 目录结构

```
MyApplication2/
├─ AppScope/                     # 应用级配置与资源（app_name 等）
├─ entry/                        # 主模块
│  ├─ src/main/
│  │  ├─ ets/
│  │  │  ├─ common/              # 主题、尺寸基线、分类元数据、推荐权重、环境判断、震动
│  │  │  ├─ components/          # 业务页面/组件（见下）
│  │  │  ├─ data/                # 数据层：SQLite 导入、命令仓储、用户数据（收藏/历史）
│  │  │  ├─ model/               # 数据模型（Command 等）
│  │  │  ├─ entryability/        # UIAbility 入口
│  │  │  └─ pages/Index.ets      # 根页面：底部 Tabs + 路由
│  │  ├─ resources/
│  │  │  ├─ base/element/        # 颜色/字符串等
│  │  │  ├─ base/profile/        # 页面路由 main_pages.json
│  │  │  └─ rawfile/             # commands.en.json / commands.zh.json 种子数据
│  │  └─ module.json5            # 模块配置（权限、材质开关 metadata）
│  └─ build-profile.json5
├─ docs/                         # 项目文档（结构说明、推送指南）
├─ build-profile.json5           # 工程构建配置（SDK 版本）
├─ oh-package.json5              # 依赖声明
└─ README.md
```

更详细的页面、状态管理与数据流说明见 [`docs/PROJECT_STRUCTURE.md`](docs/PROJECT_STRUCTURE.md)。

---

## 🚀 构建与运行

1. 安装 **DevEco Studio**（建议 26.x，需 HarmonyOS SDK API 26）。
2. 用 DevEco Studio 打开本工程根目录 `MyApplication2`。
3. 首次打开会自动同步（`ohpm install`）依赖。
4. 连接真机或启动模拟器，点击 **Run** 运行；或命令行：
   ```bash
   devecocli build
   devecocli run --skip-build --device <设备名或序列号>
   ```
5. 首次启动会导入命令数据（内置约 9500+ 条），期间显示“正在加载数据库…”。

---

## 🔧 关键设计说明

- **推荐算法**：常用命令按权重（100/70/40/20）分级，冷门命令给较低基线权重；每条得分 = 权重 + 随机会话抖动，按分数降序即为推荐顺序。常用靠前、冷门靠后，且每次进入重排，避免千篇一律。
- **沉浸光感开关**：设置页开关通过 `AppStorage` 全局共享；API 26 设备启用 `uiMaterial.ImmersiveMaterial`，低版本或关闭时降级为普通样式（`Env.api26()` 运行时判断，保证 6.x 不崩溃）。
- **数据导入**：`DbHelper` 按数据版本号 + 种子文件大小指纹判断是否需要重灌，避免每次启动重复导入。

---

## 📜 数据来源与许可

- 命令数据来自开源项目：`linux-command`（MIT）与 `LinuxCommandLibrary`（Apache-2.0）。
- 应用代码采用 MIT 许可证，详见 [`LICENSE`](LICENSE)。

---

## 📸 截图

可在 `docs/screenshots/` 放置运行截图，并在本段引用，例如：

```markdown
![首页](docs/screenshots/home.png)
```

---

## 🤝 贡献

欢迎提交 Issue / Pull Request。提交前请确保：
- `devecocli build` 构建通过；
- 新增/修改的页面在真机或模拟器上运行正常。

---

## 📮 联系

如有问题，欢迎在 Gitee 仓库提 Issue。
