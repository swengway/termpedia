# 手把手：把项目推送到 Gitee（新手版）

> 适用：Windows + DevEco Studio 工程，已安装 Git，已有 Gitee 账号。
> 全程在项目根目录（包含 `README.md`、`build-profile.json5` 的那一层）操作。

---

## 第 0 步：确认 Git 已安装并配置身份

打开 PowerShell，执行：

```powershell
git --version
```

能显示版本号即可。然后配置你的提交身份（只需做一次，换成你自己的信息）：

```powershell
git config --global user.name "你的名字或昵称"
git config --global user.email "你的邮箱"
```

---

## 第 1 步：在 Gitee 上创建一个“空仓库”

1. 登录 Gitee，右上角 **+ → 新建仓库**。
2. 填写仓库名（例如 `linux-command-harmony`）。
3. **重要：不要勾选**「使用 Readme 文件初始化仓库」「.gitignore」「开源许可证」——保持**空仓库**，否则第一次推送会因两边都有文件而冲突。
4. 点击「创建」，创建完成后页面会给你仓库地址，形如：

```
https://gitee.com/你的用户名/仓库名.git
```

复制这个地址备用。

---

## 第 2 步：在项目根目录初始化本地 Git 仓库

在项目根目录（**不是** `entry` 目录）执行：

```powershell
git init
git add .
git commit -m "初始化：令典 Termpedia HarmonyOS 应用"
git branch -M master
```

说明：
- `git add .` 会把项目文件加入版本库；已通过 `.gitignore` 自动排除 `oh_modules`、`build`、`.idea`、`local.properties`、`.hvigor` 等不该上传的内容。
- `git branch -M master` 把主分支命名为 `master`（Gitee 默认分支名）。

---

## 第 3 步：关联远程仓库

把下面的地址换成你第 1 步复制的地址：

```powershell
git remote add origin https://gitee.com/你的用户名/仓库名.git
```

检查是否关联成功：

```powershell
git remote -v
```

---

## 第 4 步：推送到 Gitee（HTTPS 方式）

```powershell
git push -u origin master
```

第一次推送会弹窗要求登录：

- **用户名**：你的 Gitee 用户名（不是昵称）。
- **密码**：**不要填登录密码**，要用 **私人令牌（Personal Access Token）**。

### 如何获取 Gitee 私人令牌

1. Gitee 右上角头像 → **设置** → 左侧 **安全设置 → 私人令牌**。
2. 点击「生成新令牌」，勾选 `projects` 权限即可，生成后**复制保存**（只显示一次）。
3. 推送时把令牌粘贴到密码框。

推送成功后，刷新 Gitee 仓库页面即可看到代码。

---

## 可选：改用 SSH 方式（免每次输入令牌）

如果你觉得令牌麻烦，可以配置 SSH：

```powershell
# 1. 生成密钥（一路回车即可）
ssh-keygen -t ed25519 -C "你的邮箱"

# 2. 查看并复制公钥内容
Get-Content $env:USERPROFILE\.ssh\id_ed25519.pub
```

3. 打开 Gitee → 设置 → **SSH 公钥** → 粘贴刚复制的内容 → 确定。
4. 把远程地址换成 SSH 形式：

```powershell
git remote set-url origin git@gitee.com:你的用户名/仓库名.git
git push -u origin master
```

---

## 后续日常提交（改了代码之后）

```powershell
git add .
git commit -m "说明这次改了什么"
git push
```

---

## 常见问题排查

| 现象 | 原因与解决 |
| --- | --- |
| `fatal: not a git repository` | 不在项目根目录，或还没执行 `git init`。`cd` 到含 `README.md` 的目录再操作。 |
| `Authentication failed` / 一直要密码 | 密码要填**私人令牌**，不是登录密码。 |
| `rejected ... fetch first` | 远程仓库不是空仓库（建库时勾选了初始化）。执行 `git pull --rebase origin master` 再 `git push`；或新建空仓库重新推送。 |
| 提示 `src refspec master does not match any` | 还没提交过。先 `git add .` 和 `git commit`，再 push。 |
| 担心把 `oh_modules`/`build` 传上去 | 已在 `.gitignore` 排除；可用 `git status` 查看将要提交的文件确认。 |
| `LF/CRLF` 警告 | 不影响使用，可忽略；如需统一可在仓库加 `.gitattributes`。 |

---

## 检查清单

- [ ] Gitee 新建的是**空仓库**（未初始化 README）
- [ ] 在项目根目录执行了 `git init`
- [ ] 已 `git add .` 并 `git commit`
- [ ] `git remote add origin <你的仓库地址>`
- [ ] `git push -u origin master`（密码用私人令牌）
- [ ] 刷新 Gitee 页面能看到文件
