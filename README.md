# 令典 Termpedia（HarmonyOS）

> **令典（Termpedia）** 是一个运行在 HarmonyOS（鸿蒙）上的**全离线开发者百科**。装进口袋的五大知识库：Linux 命令、编程语言百科、OpenHarmony API、FastAPI 官方文档、Spring Boot 官方文档，配合全局搜索、跨源收藏、推荐流与数据导出，飞行模式也能随时查阅。

- 包名：`com.swengway.termpedia`
- 版本：`1.2.0`（versionCode 1002000）
- 目标版本：`targetSdkVersion 26.0.0` / `compatibleSdkVersion 6.1.1(24)`
- 运行方式：**全离线**，预置数据库随安装包内置，首启自动解压就绪；无网络权限，零流量、零隐私顾虑
- 界面与内容：中文 / English 双语

---

## 功能特性

### 五大知识库（中英双语）

| 板块 | 内容规模 |
| --- | --- |
| **Linux 命令** | 近万条命令：TLDR 快速示例、语法、参数、退出状态、相关文件、注意事项、安装方式 |
| **编程语言百科** | PLDB 收录 5100+ 语言、框架与工具条目：排名、评分、创造者、首次出现年份、规范链接 |
| **OpenHarmony API** | 49 个 Kit 全量接口文档：参数、返回值、错误码、示例代码，导入语句一键复制 |
| **FastAPI 官方文档** | 完整教程与高级指南，行内链接站内跳转 |
| **Spring Boot 官方文档** | 官方教程 + 19 大类约 2000 项应用属性速查 |

### 首页

- **六板块结构**：推荐 / 百科 / Linux 命令 / OpenHarmony API / FastAPI / Spring Boot，横滑或底部页签切换。
- **推荐流**：五源内容混排（一批约 33 条 ≈ 10 命令 + 8 语言 + 5 OHOS 文档 + 5 FastAPI + 5 Spring），叠加数据总览横幅与「你知道吗」冷知识卡，「换一批」随时刷新。
- **形态可变页签栏**（MorphTabBar）：列表深滚时底部页签收缩为返回顶部箭头，回拉展开。

### 全局搜索

- 五大知识库**一次搜完**：命令、语言、OHOS 接口、FastAPI、Spring 文档统一结果页。
- 检索管道：FTS bigram 精确匹配 → OR 降级 → 拼音 → LIKE 兜底，bm25 加权排序；FTS 不可用时自动退化为 LIKE，功能不中断。
- 命中关键词**高亮**展示；搜索结果可直达文档内目标方法。

### 收藏（个人中心）

- **跨源收藏**：命令、百科、OHOS、FastAPI、Spring 任意详情页点击心形即可收藏。
- **按类型分组**管理，五类内容各归其位；旧版命令收藏自动迁移，不丢数据。
- **最近浏览**：自动记录最近打开的 20 条内容，点击直达，支持一键清空。

### 数据导出

- 六个数据库全量导出：命令 / 百科 / OHOS 文档 / FastAPI / Spring 文档 / Spring 属性。
- 三种格式：**JSON / SQL / Markdown**；多库多选一次打包，全离线生成。

### 工具

- **权限转换器**：数字权限（`644`）与符号权限（`rw-r--r--`）互转，权限矩阵勾选、常用预设、生成并复制 `chmod` 命令。
- **时间戳转换器**：Unix 时间戳与日期时间互转，支持秒 / 毫秒。
- **路径速查**：Linux FHS 目录结构速查，区分 Debian / RHEL 发行版差异，标注危险等级。
- **哈希校验工具**：文本 / 文件 / 批量 / 对比四种模式；MD5、SHA-1、SHA-256/384/512 多算法并行，支持预期值匹配校验。

### 设置与外观

- **跟随系统深浅色**，也可手动切换；**沉浸光感**（HarmonyOS 7 / API 26），低版本自动降级保证 6.x 兼容。
- **按压光效**、**震动反馈** 开关；**中 / EN 界面语言**切换。
- 侧边抽屉集中放置设置与应用内**日志查看器**（双语结构化日志）。
- 沉浸式全面屏：状态栏 / 底部安全区自动避让。

---

## 技术栈

| 领域 | 选型 |
| --- | --- |
| 语言 / UI | ArkTS + ArkUI（声明式 UI，V1 状态管理） |
| 存储 | `@kit.ArkData` RelationalStore（预置库 `termpedia.db` ×2 中英双库 + 用户库 `user.db`） |
| 检索 | SQLite FTS5（bigram 分词 + bm25 排序），不可用时 LIKE 兜底 |
| 压缩 | `@kit.ArkTS` zlib（预置库流式解压） |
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
├─ docs/                            # 说明文档（结构说明、Gitee 同步指南）
├─ entry/                           # 主模块
│  ├─ src/main/
│  │  ├─ ets/
│  │  │  ├─ common/                 # 主题、尺寸、分类、推荐权重、高亮、分词、日志、数据源注册
│  │  │  ├─ components/             # 业务页面与复用组件（30+）
│  │  │  ├─ data/                   # 数据层：预置库管理、六库仓储、搜索管道、用户库、导出
│  │  │  ├─ model/                  # 数据模型（Command / Pldb / Ohos / Fastapi / Spring）
│  │  │  ├─ entryability/           # UIAbility 入口（全屏、数据库初始化）
│  │  │  └─ pages/Index.ets         # 根页面：三页签 + 路由表 + 形态页签栏
│  │  ├─ resources/
│  │  │  ├─ base/profile/           # 页面路由 main_pages.json
│  │  │  └─ rawfile/                # termpedia_db.zip 预置库 + seed_meta.txt 指纹
│  │  └─ module.json5               # 模块配置（仅 VIBRATE 权限）
│  └─ build-profile.json5
├─ tools/                           # 数据构建脚本（Python）
│  ├─ build_db.py / verify_db.py    # 由源数据生成/校验预置库
│  └─ data/                         # 各知识库源数据（JSON）
├─ CHANGELOG.md                     # 更新日志
├─ build-profile.json5              # 工程构建配置（不含签名材料）
└─ oh-package.json5
```

页面、路由、状态管理与数据流的详细说明见 [`docs/PROJECT_STRUCTURE.md`](docs/PROJECT_STRUCTURE.md)。

---

## 构建与运行

1. 安装 **DevEco Studio**（建议 26.x，需 HarmonyOS SDK API 26）。
2. 用 DevEco Studio 打开工程根目录 `MyApplication2`，首次打开会自动执行 `ohpm install`。
3. 连接真机或启动模拟器，点击 **Run** 运行；或使用命令行：

   ```powershell
   devecocli build
   devecocli run --skip-build --device <设备名或序列号>
   ```

> **预置库说明**：`entry/src/main/resources/rawfile/termpedia_db.zip`（131.5 MB）因超出 Gitee 单文件 100 MB 限制未随仓库分发（见 `.gitignore`）。克隆仓库后可以直接编译，但构建产物不含内容数据；需要完整体验请从应用市场安装，或向维护者索取该文件放入上述目录后重新构建。

> **签名说明**：仓库中的 `build-profile.json5` **不包含任何签名证书或密码**，请在本地 DevEco Studio 中通过 *File → Project Structure → Signing Configs* 配置自己的调试 / 发布证书，切勿把证书、口令提交到仓库。

---

## 关键设计

- **预置数据库架构**：rawfile 在 HAP 内零压缩存储，带裸库会使安装包高达 620 MB，因此中英双库由 `tools/build_db.py` 构建后压缩为 `termpedia_db.zip`（约 131 MB）随包分发；设备端只做 sha256 指纹比对（`seed_meta.txt`）+ 流式解压，首装与结构升级自动完成。
- **搜索架构 v2**：构建端与端上共用同一套分词变换（`Tokenizer`），FTS bigram 主通道承接中文子串与英文词，多级降级保证任何设备可用；结果按 bm25 加权排序（标题命中权重最高）。
- **跨源收藏**：用户库 `user.db` 以 `(kind, item_id)` 复合主键统一存五类收藏，`recent_views` 表记录浏览足迹；页面间通过 `favVersion` 版本号通知刷新。
- **推荐流配额**：按 33 ≈ 10 命令 + 8 语言 + 5 OHOS + 5 FastAPI + 5 Spring 的配额随机交错，每次从对应池抽取直到抽空，顺序完全随机。
- **沉浸光感降级**：`Env.api26()` 运行时判断，API ≥ 26 使用 `uiMaterial.ImmersiveMaterial`，否则回退普通样式，保证 6.x 不崩溃。
- **安全区**：`EntryAbility` 设置全屏布局，`Index` 将状态栏 / 底部安全区高度写入 `AppStorage`，各页面据 `topInset` / `bottomInset` 避让。

---

## 更新日志

见 [`CHANGELOG.md`](CHANGELOG.md)。

---

## 数据来源与许可

- 命令数据来自开源项目：`linux-command`（MIT）与 `LinuxCommandLibrary`（Apache-2.0）。
- 语言百科数据来自 [PLDB](https://pldb.com)；OpenHarmony API、FastAPI、Spring Boot 文档分别整理自各自官方文档，版权归原作者所有。
- 应用代码采用 MIT 许可证，详见 [`LICENSE`](LICENSE)。

---

## 贡献

欢迎提交 Issue / Pull Request。提交前请确保：

- `devecocli build` 构建通过；
- 新增 / 修改的页面在真机或模拟器上运行正常；
- 不提交构建产物（`build/`、`.hvigor/`、`.preview/`、`oh_modules/` 等已在 `.gitignore` 中排除）。

---

## 联系

如有问题，欢迎在 Gitee 仓库提 Issue：<https://gitee.com/xuangui-swengway/linux-command-for-harmony>
