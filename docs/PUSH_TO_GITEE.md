# 发布与同步指南（Gitee）

> 适用：Windows + DevEco Studio 工程，已安装 Git 并配置 SSH。
> 仓库地址：<https://gitee.com/xuangui-swengway/linux-command-for-harmony>
> 主分支：`master`

---

## 1. 克隆与首次构建

```powershell
git clone git@gitee.com:xuangui-swengway/linux-command-for-harmony.git
cd linux-command-for-harmony
```

用 DevEco Studio 打开工程根目录（含 `README.md` 与 `build-profile.json5` 的那一层），等待 `ohpm install` 完成，然后：

```powershell
devecocli build
devecocli run --skip-build --device <设备名或序列号>
```

首次启动会自动解压内置预置数据库（中英双库），完成即可离线使用。

> **注意**：预置数据库 `entry/src/main/resources/rawfile/termpedia_db.zip`（131.5 MB）超出 Gitee 单文件 100 MB 限制，未随仓库分发（已在 `.gitignore` 排除）。克隆后可以直接编译运行，但应用内无内容数据；需要完整体验请从应用市场安装，或向维护者索取该文件放入上述目录后重新构建。

---

## 2. 签名配置（仅保存在本地）

仓库中的 `build-profile.json5` **不包含任何证书与密码**。请在自己的机器上配置：

1. DevEco Studio → **File → Project Structure → Signing Configs**；
2. 勾选自动生成或选择已有证书，填写别名与口令；
3. 确认 `build-profile.json5` 已写入你本机的配置后即可构建 / 调试。

> **安全提醒**：签名证书路径、`storePassword`、`keyPassword` 属于敏感信息，**不要提交到仓库**。如果误提交，应立即在 Gitee/GitHub 撤销并更换证书口令。

---

## 3. 提交代码

```powershell
git status                 # 确认改动范围
git add .
git commit -m "说明这次改了什么"
git push
```

提交前建议检查：

```powershell
git diff --cached --stat
```

应只包含源码、资源、文档等有效文件；`build/`、`.hvigor/`、`.preview/`、`oh_modules/`、`ui-dump.txt` 已在 `.gitignore` 中排除。

---

## 4. 分支与协作

- 日常开发建议新建功能分支：`git switch -c feat/xxx`，完成后合并回 `master`。
- 合并前先同步远端：

  ```powershell
  git fetch origin
  git rebase origin/master
  ```

- 推送新分支：`git push -u origin feat/xxx`，然后在 Gitee 发起 Pull Request。

---

## 5. 常见问题

| 现象 | 原因与解决 |
| --- | --- |
| `fatal: not a git repository` | 不在项目根目录，`cd` 到含 `README.md` 的目录再操作。 |
| `Authentication failed` | HTTPS 方式下密码要填 **私人令牌（Personal Access Token）**，不是登录密码；推荐改用 SSH。 |
| `rejected ... fetch first` | 远端有本地没有的提交：`git pull --rebase origin master` 后再推送。 |
| `src refspec master does not match any` | 本地还没有提交：先 `git add .` 与 `git commit`。 |
| 提交里出现了 `build/`、`oh_modules/` | `.gitignore` 未生效或文件已被跟踪：`git rm -r --cached <路径>` 后再提交。 |
| `LF/CRLF` 警告 | 不影响使用；仓库已通过 `.gitattributes` 统一换行符。 |
| 构建成功但安装失败 | 检查签名配置是否为本机有效证书，或设备是否已开启调试。 |

---

## 6. 发布检查清单

- [ ] `devecocli build` 构建通过
- [ ] 真机 / 模拟器上关键页面与工具自测通过
- [ ] `git status` 无构建产物、无签名证书、无临时文件
- [ ] README / docs 与实际功能一致
- [ ] 版本号（`AppScope/app.json5` 的 `versionCode` / `versionName`）已更新
- [ ] `git push` 成功，Gitee 页面可见最新提交
