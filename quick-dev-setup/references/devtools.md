# 可选开发工具分支

## 推荐与授权边界

根据用途推荐 Git、VS Code/其他 IDE、Docker Desktop、Postman、DBeaver 等少量组件；全部可选，不强装，不以“标准开发环境”默认全选。先勾选，再只检测所选工具及用户同意的必要依赖。遵守[主流程](../SKILL.md)的 `install` / `cancel` / `replace`，已有工具只建议确认复用或取消安装；覆盖必须先读[覆盖策略](./replacement-policy.md)。

先确认软件、下载暂存、配置/扩展、项目、缓存及测试目录；Docker 还需镜像/磁盘映像/卷存储位置。安装器不支持指定路径时先说明，不能静默使用默认盘。安装、首次启动、插件或镜像下载可能执行代码及写入用户目录，须说明授权范围。

## 只检测所选工具：版本 + 路径

| 工具 | 只读检测方法 | 不可混淆 |
| --- | --- | --- |
| Git | `Get-Command git -All` 或 `where.exe git`，`git --version`；核对真实安装目录 | IDE 内置 Git 与用户终端 Git 可能不同，不输出凭据/helper 秘密 |
| VS Code | `code --version`、命令路径、安装记录；需要扩展时仅查所选扩展版本 | code shim 路径不一定是程序根目录；VS Code 不等于 C/C++/Java 编译器 |
| 其他 IDE | 所选产品安装记录、可执行文件版本与 Help → About | IDE 自带运行时不是项目 SDK；项目 SDK 必须核实真实路径/版本 |
| Docker Desktop | Desktop About/安装记录；`docker --version` 与 CLI 路径；经允许 `docker version`、`docker context show` | Desktop、CLI、Engine 版本分别记录；context 可能指向远程，不擅自操作远程 Engine |
| Postman / DBeaver | 安装记录、目标可执行文件路径、应用 About | 未注册 CLI 不等于未安装；GUI 启动未验证就标待验 |

安装记录查询仅限选中产品，避免 Win32_Product 触发全盘 MSI 修复。PATH 未命中时允许用户提供位置，不扫描所有软件/盘符。启动 GUI 可能迁移配置或下载更新，不当作无副作用检测。

## Git

- install：从官方 Windows 入口选择当前稳定版与架构，核对用户/系统安装范围。先确认 PATH 集成、凭据管理器、SSH、换行设置，不擅自改已有全局配置；用户名/邮箱由用户决定，不读取或生成私钥作为附带动作。
- replace：确认实际安装管理方式，保留仓库、未提交改动、Git 配置、SSH 密钥和凭据存储；只移除指定 Git 版本，不删除所有同名路径。
- 验收：新终端版本和路径；可在独立测试目录授权 `git init`/本地状态检查，无需提交或远程 push。远程认证单独授权，不把本地成功当远程连通。

## VS Code 与其他 IDE

- 先选择免费功能/已有有效许可/考虑付费或试用/复用跳过；核对产品、扩展及商业用途限制。不因付费意向强推付费产品，不自动购买、订阅、试用注册或收集激活密钥。
- install：核对架构、系统要求及用户级/系统级/便携形态。扩展按用途逐项选择、核实发布者与许可；不能强装多套冲突语言服务。自动下载 SDK、同步配置、信任工作区等须告知确认。
- replace：先备份相关设置与扩展清单，说明不同渠道的迁移/兼容风险；不删除用户配置、项目或 IDE 管理的其他 SDK。SDK 显示名称不能代替实际二进制版本。
- 验收：版本/路径，GUI 能启动并打开独立样例；语言服务和调试另验。无法 GUI 操作时提供最短用户步骤并标待完成，不声称已配置。

## Docker Desktop

- Windows 具体版本/版本类型、CPU、内存、硬件虚拟化、WSL2/Hyper-V 后端与公司许可必须按当前官方要求核实；Windows 10/11 名称本身不保证满足支持条件。收费资格/商业条款不能凭“可免费下载”推断。
- 只在用户选中 Docker 后检测所需系统功能状态。**禁止自动开启 WSL、Hyper-V、虚拟化、BIOS、系统服务或修改驱动**；提权、系统功能变更及重启均须单独确认，并受平台启用范围和宿主权限约束。依赖未满足时停止安装，提供手动处理/待验证项。
- install：确认后端、存储、资源限制、联网及镜像来源；Docker 安装不是授权拉取/运行任意镜像。不要启动替代远程 Engine，不默认启用 Kubernetes、不开放未加密远程 Docker API。
- replace：保留并备份重要容器/镜像/volumes、Desktop 配置和磁盘映像；产品卸载可能影响数据，先核实官方保留行为。不得使用 factory reset、prune 或删除虚拟磁盘来“修复重装”。
- 验收：明确当前 context/本地 Engine，客户端与服务端版本、运行状态。运行最小测试容器需另获镜像拉取/代码执行许可，固定已核实镜像版本/摘要且不挂载敏感目录；只清理本次明确测试对象，不删除用户容器/卷。只 CLI 可用记 Engine 待验。

## Postman / DBeaver 等

- 按 API 调试/数据库客户端用途选择，不必同时安装多个同类工具。核对当前免费/商业功能、账号登录及云同步政策，用户自行登录；不默认把接口凭据、连接配置或数据同步云端。
- install：先确认项目/工作区和缓存路径；DBeaver JDBC 驱动、Postman 组件等额外下载需核实来源并授权。数据库密码通过可信输入，不写入聊天/命令参数。
- replace：备份用户配置、工作区和连接定义的安全副本，保留数据库本身；只替换客户端程序，不升级/重启数据库服务。
- 验收：版本/程序路径、GUI 启动；对用户授权的本机测试 API/数据库做最小请求或只读查询。Postman 测试脚本会执行代码，先审阅授权；DBeaver 连通不等于数据库写入/管理权限已验证。

## 官方入口与读取边界（2026-11-10）

[Docker Windows 安装](https://docs.docker.com/desktop/setup/install/windows-install/)本次抓取仅标题，系统要求/许可细节仍待执行时核实。其余为官方待核验入口：[Git Windows](https://git-scm.com/downloads/win)、[VS Code Windows](https://code.visualstudio.com/docs/setup/windows)、[Visual Studio 许可](https://visualstudio.microsoft.com/license-terms/)、[JetBrains](https://www.jetbrains.com/legal/)、[Docker 订阅](https://www.docker.com/pricing/)、[Postman 安装](https://learning.postman.com/docs/getting-started/installation/installation-and-updates/)、[DBeaver 下载](https://dbeaver.io/download/)。不声称本次已读全部正文，不猜最新版本、许可价格或包管理器精确 ID。
