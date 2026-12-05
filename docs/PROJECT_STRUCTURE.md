# 项目结构与架构说明

本文帮助新加入的开发者快速理解代码组织、页面路由、状态管理与数据流。所有路径均相对于 `entry/src/main/ets/`。

## 1. 整体架构

```
UI 层（ArkUI / ArkTS）
 ├─ pages/Index.ets        根页面：Navigation + 三页签 + 路由表 + 形态页签栏
 ├─ components/*           各页面与可复用组件（30+）
 ├─ common/*               主题 / 尺寸 / 分类 / 推荐权重 / 分词 / 高亮 / 日志 / 数据源
 └─ data/*                 数据访问层（RelationalStore + FTS5）
        └─ model/*         数据模型
```

- **入口**：`entryability/EntryAbility.ets` 在 `onCreate` 中初始化外观设置并启动预置库检查；`onWindowStageCreate` 设置全屏布局并加载 `pages/Index`。
- **路由**：使用 `Navigation + NavPathStack`。根页面 `Index` 用 `Tabs` 承载三个一级页签；二级页通过 `pathStack.pushPathByName(name, param)` 打开，在 `PageMap(@Builder)` 中按名字渲染对应 `NavDestination`。
- **页面根节点**：所有二级页必须是 `NavDestination` 根节点，并自绘顶部栏（TopBar 模式：返回 + 标题 + 右侧动作位）。

## 2. 底部页签与路由

| 页签 | 组件 | 说明 |
| --- | --- | --- |
| 首页 | `HomePage` | 六板块横滑（推荐 / 百科 / Linux 命令 / OHOS API / FastAPI / Spring Boot）+ 全局搜索入口 |
| 工具 | `ToolsPage` | 工具入口列表 |
| 收藏 | `FavoritesPage` | 跨源收藏（按类型分组）+ 最近浏览 |

底部页签栏为 `MorphTabBar`（形态可变）：列表深滚时收缩为返回顶部箭头，回拉展开。

设置与日志不在页签中：`AppDrawer` 侧边抽屉内嵌 `SettingsPage`（`drawerView = 'settings'`）与 `LogViewerPage`（`drawerView = 'logs'`）。

`PageMap` 中注册的二级路由：

| 路由名 | 组件 | 入参 |
| --- | --- | --- |
| `CommandDetail` | `CommandDetailPage` | `Command` 对象 |
| `Search` | `SearchPage` | 空字符串 |
| `PermissionTool` | `PermissionToolPage` | 空字符串 |
| `TimestampTool` | `TimestampToolPage` | 空字符串 |
| `HashTool` | `HashToolPage` | 空字符串 |
| `PathTool` | `PathToolPage` | 空字符串 |
| `PldbDetail` | `PldbDetailPage` | id 字符串 |
| `OhosKit` | `OhosKitPage` | Kit id 字符串 |
| `OhosDoc` | `OhosDocPage` | id 字符串（支持 `docId#方法名` 锚点） |
| `FastapiDoc` | `FastapiDocPage` | id 字符串 |
| `SpringDoc` | `SpringDocPage` | id 字符串 |
| `SpringProps` | `SpringPropsPage` | 空字符串 |
| `About` | `AboutPage` | 空字符串 |

> 新增一级页面时，优先在 `components` 内新建组件，再在 `Index` 的页签配置中登记；新增二级页时，在 `PageMap` 增加分支，并将路由名加入入口处的 `pushPathByName`。

## 3. 状态管理

采用 **AppStorage（全局）+ @Provide/@Consume（局部组件树）**，全部为 V1 状态管理。

AppStorage 常用键（`@StorageLink` 可写 / `@StorageProp` 只读）：

| key | 类型 | 含义 |
| --- | --- | --- |
| `isDark` / `systemDark` / `followSystemTheme` | boolean | 深色模式与跟随系统 |
| `lang` | `Lang`（`'zh'` / `'en'`） | 界面语言 |
| `lightSense` / `pressGlow` / `vibrateOn` | boolean | 沉浸光感 / 按压光效 / 震动反馈开关 |
| `topInset` / `bottomInset` / `safeBottom` | number | 状态栏 / 底部安全区高度（沉浸式避让） |
| `drawerOpen` / `drawerView` | boolean / string | 侧边抽屉开关与当前视图（`settings` / `logs`） |
| `backTopMode` / `backTopTick` | boolean / number | MorphTabBar 收缩态与回顶触发 |
| `activeListId` / `homeSwipeActive` / `homeSwipeEndAt` / `tabListTail` | string / boolean / number | 首页板块横滑与页签联动状态 |

`Index` 通过 `@Provide` 提供给子组件 `@Consume`：

- `pathStack: NavPathStack` —— 路由栈；
- `selectedCmd: Command` —— 详情页当前命令；
- `favVersion: number` —— 收藏变更版本号：详情页收藏成功后 `+= 1`，`FavoritesPage` 以 `@Watch` 监听并静默刷新。

> 约定：跨页面共享的可变设置放 AppStorage（`@StorageLink` / `@StorageProp`）；仅在同一组件树内共享的用 `@Provide` / `@Consume`。依赖语言切换的动态文案在组件内读取 `lang`，避免使用不会随参数刷新的多参数 `@Builder` 传递文案。

## 4. 数据层

```
data/
 ├─ DbHelper.ets            # 预置库管理：seed_meta.txt sha256 指纹比对 + zip 流式解压
 ├─ SearchRepository.ets    # 全局搜索：FTS bigram AND → OR → 拼音 → LIKE 兜底，bm25 加权
 ├─ CommandRepository.ets   # 命令查询：列表 / 详情 / 分类 / 收藏 / 按名批量
 ├─ PldbRepository.ets      # 语言百科查询（列表 / 摘要 / 按id批量）
 ├─ OhosRepository.ets      # OpenHarmony API：Kit 列表 / 文档 / 接口 / 按id批量
 ├─ FastapiRepository.ets   # FastAPI 文档：目录树 / 页面正文 / 按id批量
 ├─ SpringRepository.ets    # Spring 文档 + spring_property 属性速查
 ├─ DocBodyParser.ets       # 文档正文块（标题/段落/表格/代码/折叠/提示）解析与渲染模型
 ├─ UserStore.ets           # 用户库 user.db：favorites(kind,item_id) 收藏 + recent_views 最近浏览
 └─ DbExporter.ets          # 六库导出：JSON / SQL / Markdown
model/                      # Command / Pldb / Ohos / Fastapi / Spring 结构定义
```

- **预置库**：中英双库 `termpedia.db` 由开发机 `tools/build_db.py` 从 `tools/data/*.json` 构建并压缩为 `rawfile/termpedia_db.zip` 随包分发（裸库约 620 MB，zip 后约 131 MB）；`seed_meta.txt` 记录 zip 与双库的 sha256，设备端指纹一致则跳过，不一致则流式解压整库重装。zip 与两份超大源数据超 Gitee 单文件 100 MB 限制，未入仓库（见 `.gitignore`）。
- **列表轻量化**：列表查询只取轻量列，详情页再按 id 回查全量；各库提供 `listXByIds` 批量接口，供收藏页 / 最近浏览解析元数据（zh 优先 en 回退）。
- **用户数据独立**：收藏与最近浏览存于独立 `user.db`，与预置库解耦，应用升级重灌预置库不会丢失用户数据。
- **旧收藏迁移**：favorites 表迁移走 `favorites_legacy` 中转（RENAME → 搬数据 → DROP），迁移中断可续传。

## 5. 组件与关键实现

| 文件 | 作用 | 要点 |
| --- | --- | --- |
| `common/Theme.ets` / `Ui.ets` | 配色与尺寸基线 | 所有页面取色走 `Ui.colors(isDark)`，尺寸走 `Ui.padPage/gapS/gapM/rCard/rBlock` |
| `common/Tokenizer.ets` / `Highlight.ets` | 搜索分词与高亮 | 与构建端 `seg_*` 变换一致 |
| `common/SourceRegistry.ets` | 内容源注册 | 五源元数据（图标、名称、路由） |
| `common/Logger.ets` | 双语结构化日志 | `Logger.info(tag, zh, en)`，JSONL 写 `filesDir/applog/app.log`，10 MB 自动淘汰 |
| `common/Effects.ets` | 沉浸光感集中管理 | `Env.api26()` 判断 + 材质降级 |
| `common/Haptic.ets` | 震动反馈 | 受 `vibrateOn` 控制，失败静默 |
| `components/MorphTabBar.ets` | 形态可变页签栏 | 深滚收缩为回顶箭头 |
| `components/HiText.ets` / `FaSegText.ets` | 关键词高亮文本 / 行内链接富文本 | 搜索与文档页复用 |
| `components/RecommendFeedPage.ets` | 推荐流 | 五源混排 + 横幅 + 冷知识卡，`LazyForEach` 按需渲染 |
| `components/SearchPage.ets` | 全局搜索 | 五源统一结果 + 关键词高亮 |
| `components/HomeMenuRow.ets` | 首页六板块入口行 | 板块横滑切换 |
| `components/FavoritesPage.ets` | 收藏个人中心 | 按类型分组 + 最近浏览（20 条上限） |
| `components/AboutPage.ets` | 关于页 | 六库导出面板 + 数据说明 |
| `components/CommandDetailPage.ets` 等五详情页 | 各源详情 | 统一心形收藏（先落库再改 UI）+ `recordView` 埋点 |

### 5.1 推荐流

1. 批量约 33 条，配额 ≈ 10 命令 + 8 语言 + 5 OHOS 文档 + 5 FastAPI + 5 Spring，每次从对应池随机抽取直到抽空，顺序完全随机。
2. 流首固定数据总览横幅（不参与混排），穿插「你知道吗」冷知识卡。
3. `List + LazyForEach` 按需渲染，触底增量追加。

### 5.2 搜索管道

- 单库检索：Lane A FTS bigram AND（中文子串 + 英文词统一通道）→ OR 降级 → 拼音 → LIKE 兜底 → tier 重排。
- bm25 列权重在 `SearchRepository` 中定义，标题命中权重最高；FTS 不可用（设备无 FTS5）时自动退化为纯 LIKE。

### 5.3 跨源收藏与最近浏览

- `FavKind` 五类：`command` / `pldb` / `ohos` / `fastapi` / `spring`；`favorites` 表以 `(kind, item_id)` 复合主键去重，`recent_views` 以 `INSERT OR REPLACE` 刷新时间。
- 详情页统一模式：`loadFavState` / `toggleFav` + TopBar 心形（收藏红 `#F87171`）；`onReady` 中 `recordView` 埋点（空 id 拦截）。
- `favVersion` 机制：详情页收藏成功 `+= 1` → `FavoritesPage` `@Watch` 静默刷新。

### 5.4 沉浸光感与版本兼容

- `module.json5` 配置 `ohos.arkui.UIMaterial.state = default`。
- 统一通过 `Env.api26()` 判断：API ≥ 26 且开关开启时使用 `uiMaterial.ImmersiveMaterial`，否则回退普通样式，保证 6.x 不崩溃。

### 5.5 安全区（沉浸式布局）

- `EntryAbility` 中 `setWindowLayoutFullScreen(true)` 实现上下全屏。
- `Index` 读取 `window.getWindowAvoidArea(TYPE_SYSTEM)`，把状态栏 / 底部安全区高度写入 `AppStorage`，各页面据 `topInset` / `bottomInset` 避让。

## 6. 新增一个内容板块（扩展指引）

1. `tools/build_db.py` 中新增源数据表与 FTS 列，重跑脚本生成预置库（需同时更新 `tools/data` 源数据）。
2. `data/` 新增 `XxxRepository.ets`（列表轻量列 + 详情 + `listXByIds` 批量），`model/` 新增模型。
3. `components/` 新增列表页与详情页（`NavDestination` 根节点，详情页带心形收藏 + `recordView`）。
4. `SourceRegistry` 登记源元数据；`SearchRepository` 接入检索管道；`Index` 的 `PageMap` 与首页板块配置中登记。
5. 运行 `devecocli build` 并在真机验证列表、搜索、收藏、最近浏览全链路。

## 7. 工程约定

- 所有尺寸 / 字号优先取自 `common/Ui.ets`，组件内避免散落魔法数字。
- 新增文案必须同时提供中英文，动态文案读取 `lang` 而非 `@Builder` 参数；中英文内容缺失时明确标注「暂无中文版本」。
- 日志统一走 `Logger.info(tag, zh, en)` 双语结构化输出。
- 数据查询异步化，列表只取轻量字段；耗时操作（解压、导出、哈希）必须有进度或加载态。
- 不提交构建与缓存产物：`build/`、`.hvigor/`、`.preview/`、`oh_modules/` 等已在 `.gitignore` 排除；超大文件（预置库 zip、OHOS 源数据）与签名证书、口令仅保存在本地，不进入仓库。
