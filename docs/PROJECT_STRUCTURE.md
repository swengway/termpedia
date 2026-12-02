# 项目结构与架构说明

本文帮助新加入的开发者快速理解代码组织、页面路由、状态管理与数据流。所有路径均相对于 `entry/src/main/ets/`。

## 1. 整体架构

```
UI 层（ArkUI / ArkTS）
 ├─ pages/Index.ets        根页面：Navigation + 底部 Tabs + 路由表 + 同步遮罩
 ├─ components/*           各页面与可复用组件
 ├─ common/*               主题 / 尺寸 / 分类元数据 / 推荐权重 / 环境 / 设置 / 感官反馈 / 同步中心 / 列表数据源
 └─ data/*                 数据访问层（RelationalStore）
        └─ model/*         数据模型
```

- **入口**：`entryability/EntryAbility.ets` 在 `onCreate` 中初始化外观设置、重置同步状态并启动数据库初始化；`onWindowStageCreate` 设置全屏布局并加载 `pages/Index`。
- **路由**：使用 `Navigation + NavPathStack`。根页面 `Index` 内用 `Tabs` 承载四个一级页；二级页通过 `pathStack.pushPathByName(name, param)` 打开，在 `PageMap(@Builder)` 中按名字渲染对应 `NavDestination`。
- **页面根节点**：所有二级页必须是 `NavDestination` 根节点，并 `hideTitleBar(true)` 自绘顶部栏。

## 2. 底部 Tab 与路由

| Tab | 组件 | 说明 |
| --- | --- | --- |
| 首页 | `HomePage` | 探索 / 最新、搜索与搜索历史、分类筛选、下拉刷新、回顶 |
| 工具 | `ToolsPage` | 工具入口列表 |
| 收藏 | `FavoritesPage` | 收藏命令列表 |
| 设置 | `SettingsPage` | 外观 / 效果 / 语言 / 关于 |

`PageMap` 中注册的二级路由：

| 路由名 | 组件 | 入参 |
| --- | --- | --- |
| `CommandDetail` | `CommandDetailPage` | `Command` 对象 |
| `PermissionTool` | `PermissionToolPage` | 空字符串 |
| `TimestampTool` | `TimestampToolPage` | 空字符串 |
| `HashTool` | `HashToolPage` | 空字符串 |

> 新增一级页面时，优先在 `components` 内新建组件，再在 `Index` 的 `barItems` 与 `Tabs` 中登记；新增二级页时，在 `PageMap` 增加分支，并将路由名加入入口处的 `pushPathByName`。

## 3. 状态管理

采用 **AppStorage（全局）+ @Provide/@Consume（局部组件树）**，全部为 V1 状态管理。

AppStorage 键（`@StorageLink` 可写 / `@StorageProp` 只读）：

| key | 类型 | 含义 |
| --- | --- | --- |
| `isDark` | boolean | 当前深色模式 |
| `systemDark` | boolean | 系统当前深色模式 |
| `followSystemTheme` | boolean | 是否跟随系统深浅色 |
| `lang` | `Lang`（`'zh'` / `'en'`） | 界面语言 |
| `lightSense` | boolean | 沉浸光感开关 |
| `pressGlow` | boolean | 按压光效开关 |
| `vibrateOn` | boolean | 震动反馈开关 |
| `topInset` / `bottomInset` | number | 状态栏 / 底部安全区高度（沉浸式布局避让） |
| `sync_running` / `sync_done` / `sync_phase` / `sync_percent` | boolean / number | 数据同步状态与进度 |
| `sync_added` / `sync_total` / `sync_file` / `sync_file_count` | number | 新增条数、总条数、当前文件序号 / 文件总数 |

`Index` 通过 `@Provide` 提供给子组件 `@Consume`：

- `pathStack: NavPathStack` —— 路由栈；
- `selectedCmd: Command` —— 详情页当前命令；
- `favVersion: number` —— 收藏变更版本号，用于列表刷新。

> 约定：跨页面共享的可变设置放 AppStorage（`@StorageLink` / `@StorageProp`）；仅在同一组件树内共享的用 `@Provide` / `@Consume`。依赖语言切换的动态文案在组件内读取 `lang`，避免使用不会随参数刷新的多参数 `@Builder` 传递文案。

## 4. 数据层

```
data/
 ├─ DbHelper.ets           # 打开命令库、建表/建索引、版本与文件指纹判断、从 rawfile 导入种子数据、增量同步
 ├─ CommandRepository.ets  # 命令查询：列表 / 详情 / 搜索 / 分类统计 / 收藏 / 历史
 └─ UserStore.ets          # 用户数据：收藏、搜索历史（独立 user.db）
model/Command.ets          # Command / RawCommand / TldrItem / CommandParam 等结构
common/CommandDataSource.ets # LazyForEach 数据源（长列表按需渲染）
common/SyncCenter.ets      # 同步状态广播（写入 AppStorage）
```

- 命令种子数据位于 `resources/rawfile/commands.en.json` 与 `commands.zh.json`；中文模式合并中文翻译，缺失时回退英文并标记 `hasChinese = false`。
- 列表查询只取轻量列（id / name / tagline / category 等），详情页再按 id 回查全量，避免列表卡顿。
- 收藏与搜索历史存放在独立的 `user.db`，与命令库解耦，应用升级重灌命令库不会丢失用户数据。
- **首启导入**：`DbHelper.prepareStore` 创建表与索引后导入全部种子数据。
- **增量同步**：应用升级后比对 `meta.data_version` 与种子文件大小指纹，必要时逐条写入新增命令（已存在的 `id` 跳过），并通过 `SyncCenter` 向 UI 广播阶段（读取 / 解析 / 写入 / 完成）与百分比。

## 5. 组件与关键实现

| 文件 | 作用 | 要点 |
| --- | --- | --- |
| `common/Theme.ets` | 亮 / 暗两套配色 | `ThemeColors`、`AppTheme.light/dark`、`Lang` |
| `common/Ui.ets` | 尺寸 / 圆角 / 字号基线、颜色工具 | `Ui.a(hex, alpha)` 生成半透明色（ArkUI 为 `#AARRGGBB`） |
| `common/Categories.ets` | 一 / 二级分类元数据 | `categoryName(key, lang)` 语言本地化 |
| `common/Recommend.ets` | 常用命令权重表 | 100 / 70 / 40 / 20 分级，用于首页推荐 |
| `common/Env.ets` | 运行时版本判断 | `Env.api26()` 用于沉浸光感能力降级 |
| `common/Haptic.ets` | 震动反馈 | 受 `vibrateOn` 控制，失败静默 |
| `common/AppSettings.ets` | 外观 / 语言初始化与系统配置同步 | 维护 `followSystemTheme`、`isDark`、`lang` 等 |
| `common/CommandDataSource.ets` | LazyForEach 数据源 | 长列表按需渲染 |
| `components/CommandCard.ets` | 命令卡片 | 按压光效、点击进详情、收藏页复用 |
| `components/HomePage.ets` | 首页 | 全量加载 + 探索排序 + LazyForEach 无限滚动 + 搜索历史 + 下拉刷新 + 回顶 |
| `components/CommandDetailPage.ets` | 命令详情 | 分区展示、代码块复制、回顶、收藏、相关命令跳转 |
| `components/FavoritesPage.ets` | 收藏列表 | 读取 `user.db` 收藏名并回查详情 |
| `components/ToolsPage.ets` | 工具入口 | 工具卡片列表 |
| `components/PermissionToolPage.ets` | 权限转换器 | 数字 / 符号互转、权限矩阵、预设、复制 `chmod` |
| `components/TimestampToolPage.ets` | 时间戳转换器 | 时间戳↔日期、秒 / 毫秒 |
| `components/HashToolPage.ets` | 哈希校验工具 | 文本 / 文件 / 批量 / 对比，多算法并行、进度与匹配校验 |
| `components/SettingsPage.ets` | 设置 | 各开关 + 语言 + 关于（含 `@Prop` 开关行组件） |

### 5.1 首页推荐算法

1. 启动时用 `CommandRepository.list(lang, 0)` 加载全部命令（含常用与冷门）。
2. `buildExplore()`：每条得分 = `权重(常用命令表，未收录则基线分) + random * 55`，按分数降序得到完整推荐顺序。
3. 结果整体交给 `List + LazyForEach`：滚动到接近底部时框架自动增量渲染下一批，形成无限流。
4. 每次进入应用（`aboutToAppear`）、点击「探索」或下拉刷新都会重新生成顺序；「最新」模式按数据顺序展示。

### 5.2 哈希校验工具

- 四种模式：文本、文件、批量文件（最多 20 个）、双文本对比。
- 算法：MD5、SHA-1、SHA-256、SHA-384、SHA-512，可多选并并行计算。
- 计算过程通过 `cryptoFramework` 摘要流分块更新，进度写入 `HashProgItem` 驱动进度条；文件通过 `picker` + `fileIo` 读取。
- 可填入预期哈希值进行匹配校验，结果与对比结论支持一键复制。

### 5.3 沉浸光感与版本兼容

- `module.json5` 配置 `ohos.arkui.UIMaterial.state = default`。
- `Index` 的底部 Tabs 使用 `barFloatingStyle({ systemMaterial })`；`Settings` 的 `Toggle` 等也按开关设置 `systemMaterial`。
- 统一通过 `Env.api26()` 判断：API ≥ 26 且开关开启时使用 `uiMaterial.ImmersiveMaterial`，否则回退（`uiMaterial.Material.empty` / 普通样式），保证 6.x 不崩溃。

### 5.4 安全区（沉浸式布局）

- `EntryAbility` 中 `setWindowLayoutFullScreen(true)` 实现上下全屏。
- `Index.computeInsets()` 读取 `window.getWindowAvoidArea(TYPE_SYSTEM)`，把状态栏 / 底部安全区高度写入 `AppStorage`。
- 各页面用 `@StorageProp('topInset')` / `@StorageProp('bottomInset')` 给顶部与底部补内边距，避免被状态栏或手势条遮挡。

## 6. 新增一个工具页（扩展指引）

1. 新建 `components/XxxToolPage.ets`，根节点用 `NavDestination`，`@Consume('pathStack')` 用于返回。
2. 在 `pages/Index.ets` 的 `PageMap` 增加分支：`else if (name === 'XxxTool') { XxxToolPage() }`。
3. 在 `ToolsPage` 的 `tools` 数组增加一项（含图标、中英文名、描述、`route`）。
4. 运行 `devecocli build` 验证。

## 7. 工程约定

- 所有尺寸 / 字号优先取自 `common/Ui.ets`，组件内避免散落魔法数字。
- 新增文案必须同时提供中英文，动态文案读取 `lang` 而非 `@Builder` 参数。
- 数据查询异步化，列表只取轻量字段；耗时操作（导入、哈希、文件读取）必须有进度或加载态。
- 不提交构建与缓存产物：`build/`、`.hvigor/`、`.preview/`、`oh_modules/`、`ui-dump.txt` 等已在 `.gitignore` 排除。
- 签名证书与口令仅保存在本地，不进入仓库。
