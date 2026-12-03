# 令典 Termpedia（HarmonyOS）

> **令典（Termpedia）** 是一个运行在 HarmonyOS（鸿蒙）上的 **全离线 Linux 命令速查应用**。内置近万条命令条目，支持推荐流、搜索、分类、收藏、命令详情、编程语言百科，以及权限转换、时间戳转换、哈希校验、路径速查等离线小工具。

- 包名：`com.swengway.termpedia`
- 版本：`1.1.1`
- 目标版本：`targetSdkVersion 26.0.0` / `compatibleSdkVersion 6.1.1(24)`
- 运行方式：**全离线**，命令数据随安装包以 `rawfile` JSON 内置，首次启动导入本地关系型数据库

---

## 功能特性

### 首页

- **探索 / 最新双模式**：探索流按「常用命令权重 + 会话随机抖动」排序，常用命令优先、冷门命令靠后，每次进入都会刷新；最新模式按数据顺序浏览。
- **无限滚动**：完整推荐链表交给 `List + LazyForEach` 按需渲染，长列表不卡顿。
- **搜索**：命令名 / 描述模糊搜索，保存并展示**搜索历史**，支持一键清除。
- **分类筛选**：按一级分类下拉筛选，左侧实时统计随分类联动（「全部」显示总数）。
- **下拉刷新 / 返回顶部**：下拉重新生成推荐顺序；列表离顶后右下角出现回顶按钮，点击平滑回顶。

### 命令详情

- 分区展示：快速示例（TLDR）、语法、参数、退出状态、相关文件、注意事项、安装、相关命令、历史。
- **代码块一键复制**，语法区也可直接复制 `synopsis`。
- 详情页一键收藏 / 取消收藏。

### 百科（v1.1 新增）

- 内置 **PLDB 编程语言百科**（5100+ 条目）：语言、框架、编辑器等条目一应俱全。
- 每条展示排名、评分、创造者、首次出现年份、最新版本、官方规范链接。
- 支持搜索与标签筛选，中英文界面。

### 收藏

- 收藏页集中管理已收藏命令，数据独立存于本地 `user.db`。

### 工具

- **权限转换器**：数字权限（如 `644`）与符号权限（如 `rw-r--r--`）互转，支持权限矩阵勾选、常用预设、生成并复制 `chmod` 命令。
- **时间戳转换器**：Unix 时间戳与日期时间互转，支持秒 / 毫秒。
- **路径速查**（v1.1 新增）：Linux FHS 目录结构速查——`/etc` 配置、日志与虚拟文件系统，区分 Debian / RHEL 发行版差异，标注危险等级与示例命令。
- **哈希校验工具**：
  - 文本 / 文件 / 批量文件 / 双文本对比四种模式；
  - 支持 MD5、SHA-1、SHA-256、SHA-384、SHA-512，可多算法并行计算并显示进度；
  - 支持粘贴预期哈希值做匹配校验，结果可一键复制。

### 设置与外观

- **跟随系统深浅色**，也可手动切换。
- **沉浸光感**（HarmonyOS 7 / API 26）：底部悬浮页签等接入系统材质；关闭或低版本自动降级，保证 6.x 兼容。
- **按压光效**、**震动反馈** 开关。
- **中 / EN 界面语言**切换，命令名保持英文原文。
- 沉浸式全面屏：状态栏 / 底部安全区自动避让，窗口底色跟随主题，切换后台不露白条。

### 数据更新

- 应用更新后首次启动会做一次 **全离线增量同步**：逐条比对内容哈希，自动**新增、更新、清理**（含翻译修正与失效条目），设备库与内置数据始终一致。
- 同步过程通过 `SyncCenter` + `AppStorage` 广播进度，根页面显示「正在更新命令数据」遮罩，完成后短暂提示。

---

## 技术栈

| 领域 | 选型 |
| --- | --- |
| 语言 / UI | ArkTS + ArkUI（声明式 UI，V1 状态管理） |
| 存储 | `@kit.ArkData` RelationalStore（命令库 `commands.db`，用户库 `user.db`） |
| 主题 / 材质 | `@kit.ArkUI`（window、uiMaterial） |
| 哈希 | `@kit.CryptoArchitectureKit` + `@kit.ArkTS` buffer |
| 文件选择 | `@kit.CoreFileKit`（picker、fileIo） |
| 剪贴板 | `@kit.BasicServicesKit` |
| 震动 | `@kit.SensorServiceKit` |

---

## 目录结构

```
MyApplication2/
├─ AppScope/                        # 应用级配置与图标（bundleName、app_name）
├─ docs/                            # 说明文档（结构说明、发布指南）
├─ entry/                           # 主模块
│  ├─ src/main/
│  │  ├─ ets/
│  │  │  ├─ common/                 # 主题、尺寸、分类元数据、推荐权重、环境判断、设置、震动、同步中心、数据源
│  │  │  ├─ components/             # 业务页面与复用组件
│  │  │  ├─ data/                   # 数据层：SQLite 导入、命令仓储、用户数据
│  │  │  ├─ model/                  # 数据模型（Command / RawCommand）
│  │  │  ├─ entryability/           # UIAbility 入口（全屏、数据库初始化）
│  │  │  ├─ entrybackupability/     # 备份扩展
│  │  │  └─ pages/Index.ets         # 根页面：Navigation + 底部 Tabs + 路由表
│  │  ├─ resources/
│  │  │  ├─ base/element/           # 颜色 / 字符串等
│  │  │  ├─ base/profile/           # 页面路由 main_pages.json、备份配置
│  │  │  └─ rawfile/                # commands.*.json 命令数据、pldb_*_*.json 百科数据
│  │  └─ module.json5               # 模块配置（权限、UI 材质 metadata）
│  ├─ src/test、src/ohosTest/       # 单元测试与设备测试
│  └─ build-profile.json5
├─ build-profile.json5              # 工程构建配置（SDK 版本）
├─ oh-package.json5                 # 依赖声明
└─ README.md
```

页面、路由、状态管理与数据流的详细说明见 [`docs/PROJECT_STRUCTURE.md`](docs/PROJECT_STRUCTURE.md)。

### 主要页面与组件

| 文件 | 作用 |
| --- | --- |
| `pages/Index.ets` | 根页面：Tabs（首页 / 工具 / 收藏 / 设置）+ `NavPathStack` 路由 + 同步进度遮罩 |
| `components/HomePage.ets` | 首页：探索 / 最新、搜索、分类筛选、下拉刷新、回顶 |
| `components/EncyclopediaPage.ets` | 百科：PLDB 编程语言条目浏览与搜索 |
| `components/PldbDetailPage.ets` | 百科条目详情 |
| `components/PathToolPage.ets` | 路径速查工具（FHS 目录结构） |
| `components/LogViewerPage.ets` | 应用内日志查看器 |
| `components/AppDrawer.ets` | 侧边抽屉菜单 |
| `components/CommandCard.ets` | 命令卡片（按压光效、收藏复用） |
| `components/CommandDetailPage.ets` | 命令详情 |
| `components/FavoritesPage.ets` | 收藏列表 |
| `components/ToolsPage.ets` | 工具入口 |
| `components/PermissionToolPage.ets` | 权限转换器 |
| `components/TimestampToolPage.ets` | 时间戳转换器 |
| `components/HashToolPage.ets` | 哈希校验工具 |
| `components/SettingsPage.ets` | 设置 |
| `components/CategoryDetailPage.ets` | 一级分类详情 |
| `components/SubcategoryPage.ets` | 二级分类列表 |

---

## 构建与运行

1. 安装 **DevEco Studio**（建议 26.x，需 HarmonyOS SDK API 26）。
2. 用 DevEco Studio 打开工程根目录 `MyApplication2`，首次打开会自动执行 `ohpm install`。
3. 连接真机或启动模拟器，点击 **Run** 运行；或使用命令行：

   ```bash
   devecocli build
   devecocli run --skip-build --device <设备名或序列号>
   ```

4. 首次启动会导入内置命令数据（约 9500+ 条），期间显示「正在更新命令数据」。

> **签名说明**：仓库中的 `build-profile.json5` **不包含任何签名证书或密码**，请在本地 DevEco Studio 中通过 *File → Project Structure → Signing Configs* 配置自己的调试 / 发布证书，切勿把证书、口令提交到仓库。

---

## 关键设计

- **推荐算法**：常用命令按权重（100 / 70 / 40 / 20）分级，其余使用较低基线权重；每条得分 = 权重 + 会话随机抖动，按分数降序即推荐顺序。常用靠前、冷门靠后，且每次进入重排。
- **数据导入与增量同步**：`DbHelper` 首次按建表 + 种子数据导入；应用升级后以 rawfile 字节大小指纹快速短路，未命中时逐条比对**内容哈希**，自动新增、更新（等价 upsert）并删除上游已移除的条目，保证设备库与内置数据完全一致（百科库 `PldbRepository` 同机制）。
- **沉浸光感降级**：`Env.api26()` 运行时判断，API ≥ 26 使用 `uiMaterial.ImmersiveMaterial`，否则回退普通样式，保证 6.x 不崩溃。
- **安全区**：`EntryAbility` 设置全屏布局，`Index` 读取 `window.getWindowAvoidArea(TYPE_SYSTEM)` 将状态栏 / 底部安全区高度写入 `AppStorage`，各页面据 `topInset` / `bottomInset` 避让。

---

## 更新日志

### v1.1.1（2026-12）

- **新增「百科」页签**：内置 PLDB 编程语言百科（5100+ 条目），排名 / 创造者 / 评分 / 规范链接一目了然。
- **新增路径速查工具**：FHS 目录结构、`/etc` 配置、日志与虚拟文件系统，标注发行版差异与危险等级。
- 新增侧边抽屉菜单与应用内日志查看器。
- **数据同步机制升级为内容哈希对账**：翻译修正等更新可正确到达老设备，自动清理失效条目。
- **搜索优化**：搜索后列表自动回顶，最优结果直接可见。
- 中文翻译修正 400+ 条；外观细节打磨。

### v1.1.0（2026-12）

- **新增数据库导出**：JSON / Markdown / SQL 三种格式，中文 / 英文 / 双语组合，全离线导出。
- **新增开源仓库入口**：设置页一键跳转 Gitee。
- **沉浸光感材质升级**：Effects 工具类统一管理，ULTRA_THIN 通透材质 + 光感交互反馈 + 交互形变。

### v1.0.0（2026-11）

- 首个应用市场版本：命令速查、收藏、小工具三件套、深浅色与沉浸光感。

---

## 数据来源与许可

- 命令数据来自开源项目：`linux-command`（MIT）与 `LinuxCommandLibrary`（Apache-2.0）。
- 应用代码采用 MIT 许可证，详见 [`LICENSE`](LICENSE)。

---

## 贡献

欢迎提交 Issue / Pull Request。提交前请确保：

- `devecocli build` 构建通过；
- 新增 / 修改的页面在真机或模拟器上运行正常；
- 不提交构建产物（`build/`、`.hvigor/`、`.preview/`、`oh_modules/`、`ui-dump.txt` 等已在 `.gitignore` 中排除）。

---

## 联系

如有问题，欢迎在 Gitee 仓库提 Issue：<https://gitee.com/xuangui-swengway/linux-command-for-harmony>
