# 项目结构与架构说明

本文帮助新加入的开发者快速理解代码组织、页面路由、状态管理与数据流。

## 1. 整体架构

```
UI 层 (ArkUI/ArkTS)
 ├─ pages/Index.ets        根页面：Navigation + 底部 Tabs(首页/工具/收藏/设置) + 路由表
 ├─ components/*           各页面与复用组件
 ├─ common/*               主题/尺寸/分类元数据/推荐权重/环境判断/触感
 └─ data/*                 数据访问层（SQLite）
```

- **路由**：使用 `Navigation + NavPathStack`。根页面 `Index` 内用 `Tabs` 承载 4 个一级页；二级页（命令详情、工具页）通过 `pathStack.pushPathByName(name, param)` 打开，在 `PageMap(@Builder)` 中按名字渲染对应 `NavDestination`。
- **页面根节点**：二级页必须是 `NavDestination` 根节点，并 `hideTitleBar(true)`，自绘顶部栏。

## 2. 底部 Tab 与路由

| Tab | 组件 | 说明 |
| --- | --- | --- |
| 首页 | `HomePage` | 推荐流、搜索、分类筛选、下拉刷新、回顶 |
| 工具 | `ToolsPage` | 工具入口列表（权限转换器 / 时间戳转换器） |
| 收藏 | `FavoritesPage` | 收藏命令列表 |
| 设置 | `SettingsPage` | 主题/光感/光效/震动/语言/关于 |

`PageMap` 中注册的二级路由：

| 路由名 | 组件 | 入参 |
| --- | --- | --- |
| `CommandDetail` | `CommandDetailPage` | `Command` 对象 |
| `CategoryDetail` / `Subcategory` | 分类相关页（当前入口已并入首页筛选） | 分类 key |
| `PermissionTool` | `PermissionToolPage` | 无 |
| `TimestampTool` | `TimestampToolPage` | 无 |

## 3. 状态管理

采用 **AppStorage（全局）+ @Provide/@Consume（局部树）** 两种方式：

AppStorage 键（`@StorageLink` 可写 / `@StorageProp` 只读）：

| key | 类型 | 含义 |
| --- | --- | --- |
| `isDark` | boolean | 深色模式 |
| `lang` | `Lang`('zh'/'en') | 界面语言 |
| `lightSense` | boolean | 沉浸光感开关 |
| `pressGlow` | boolean | 按压光效开关 |
| `vibrateOn` | boolean | 震动反馈开关 |
| `topInset` / `bottomInset` | number | 状态栏 / 底部安全区高度（沉浸式布局避让） |

@Provide（`Index` 提供，子组件 `@Consume`）：

- `pathStack: NavPathStack` —— 路由栈
- `selectedCmd / selectedL1 / selectedL2 / favVersion` —— 命令选择、分类选择、收藏变更版本号

> 注意：跨页面共享的可变设置用 AppStorage（`@StorageLink`/`@StorageProp`）；仅在同一组件树内共享的用 `@Provide/@Consume`。避免用多参数 `@Builder` 传动态文案（参数不刷新会导致语言切换不生效），动态文案在组件内读 `lang` 或直接内联。

## 4. 数据层

```
data/
 ├─ DbHelper.ets           # 打开 RDB、建表、版本/文件指纹判断、从 rawfile 导入种子数据
 ├─ CommandRepository.ets  # 命令查询：列表/详情/搜索/分类统计/收藏/历史
 └─ UserStore.ets          # 用户数据：收藏、搜索历史（独立 user.db）
model/Command.ets          # Command / RawCommand 等数据结构
```

- 命令库分 `en.db` 与 `zh.db`；中文模式会合并中文翻译（缺失则回退英文并标记 `hasChinese=false`）。
- 列表查询只取轻量列（id/name/tagline/category 等），详情页再按 id 回查全量，避免列表卡顿。
- 首启导入：`DbHelper.prepareStore` 比对 `meta.data_version` 与种子文件大小指纹，不一致才重建。

## 5. 组件与关键实现

| 文件 | 作用 | 要点 |
| --- | --- | --- |
| `common/Theme.ets` | 亮/暗两套配色 | `ThemeColors`、`AppTheme.light/dark` |
| `common/Ui.ets` | 尺寸/圆角/字号基线、颜色工具 | `Ui.a(hex, alpha)` 生成半透明色（ArkUI 为 #AARRGGBB） |
| `common/Categories.ets` | 一/二级分类元数据 | `categoryName(key, lang)` 语言本地化 |
| `common/Recommend.ets` | 常用命令权重表 | 分级权重，用于首页推荐 |
| `common/Env.ets` | 运行时版本判断 | `Env.api26()` 用于沉浸光感能力降级 |
| `common/Haptic.ets` | 震动反馈 | 受 `vibrateOn` 控制，失败静默 |
| `common/CommandDataSource.ets` | LazyForEach 数据源 | 长列表按需渲染 |
| `components/CommandCard.ets` | 命令卡片 | 按压光效、点击进详情、收藏页复用 |
| `components/HomePage.ets` | 首页 | 全量加载 + 分级推荐 + LazyForEach 无限滚动 + 下拉刷新 + 回顶 |
| `components/CommandDetailPage.ets` | 命令详情 | 分区展示、代码块复制、回顶、收藏 |
| `components/ToolsPage.ets` | 工具入口 | 两张工具卡片 |
| `components/PermissionToolPage.ets` | 权限转换器 | 数字/符号互转、权限矩阵、预设、复制 chmod |
| `components/TimestampToolPage.ets` | 时间戳转换器 | 时间戳↔日期、秒/毫秒 |
| `components/SettingsPage.ets` | 设置 | 各开关 + 语言 + 关于（含 @Prop 开关行组件） |

### 5.1 推荐算法（HomePage）

1. 启动时用 `CommandRepository.list(lang, 0)` 加载全部命令（含常用与冷门）。
2. `buildExplore()`：每条得分 = `权重(常用命令表) 或 基线10` + `random*55`，按分数降序得到完整推荐顺序。
3. 结果整体交给 `List + LazyForEach`：滚动到接近底部时框架自动增量渲染下一批（无限流）。
4. 每次进入应用（`aboutToAppear`）或点击「探索」都会重新生成顺序。

### 5.2 沉浸光感与兼容

- `module.json5` 配置 `ohos.arkui.UIMaterial.state = default`。
- `Index` 的底部 Tabs 使用 `barFloatingStyle({ systemMaterial })`；`Settings` 的 `Toggle`、详情页 `Toast` 也按开关设置 `systemMaterial`。
- 统一通过 `Env.api26()` 判断：API≥26 用 `uiMaterial.ImmersiveMaterial`，否则降级（`uiMaterial.Material.empty` / 普通样式），保证 6.x 不崩溃。

### 5.3 安全区（沉浸式布局）

- `EntryAbility` 中 `setWindowLayoutFullScreen(true)` 实现上下全屏。
- `Index.computeInsets()` 读取 `window.getWindowAvoidArea(TYPE_SYSTEM)`，把状态栏/底部安全区高度写入 `AppStorage`，各页面用 `@StorageProp('topInset')` 给顶部补内边距，避免被状态栏遮挡。

## 6. 新增一个工具页（扩展指引）

1. 新建 `components/XxxToolPage.ets`，根节点用 `NavDestination`，`@Consume('pathStack')` 用于返回。
2. 在 `pages/Index.ets` 的 `PageMap` 增加分支：`else if (name === 'XxxTool') { XxxToolPage() }`。
3. 在 `ToolsPage` 的 `tools` 数组增加一项（含图标、中英文名、描述、`route`）。
4. 运行 `devecocli build` 验证。
