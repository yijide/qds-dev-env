# 真机安装验收计划

状态：未执行。适用于**专用测试机（真机）**，不要求虚拟机或快照。日常使用机请按 [测试手册](./llm-test-plan.md) 的 B 模式，只做只读与计划类用例。

## 开始前要确认

- 这台机器可否只为测试使用、装的东西能否删干净。
- 专用测试根目录（如 `E:\DevToolsTest`），以及它在开始前不存在。
- 该机上没有不能动的业务数据；已有开发工具不可覆盖。
- AI 工具名称、版本、接入方式、实际终端位置。
- 网络与授权范围；管理员操作与 IDE 登录由用户完成，不提供密码或许可证密钥。

## 安装前基线（必须做）

```powershell
[Environment]::GetEnvironmentVariable('PATH','User')
[Environment]::GetEnvironmentVariable('PATH','Machine')
[Environment]::GetEnvironmentVariable('JAVA_HOME','User')
Test-Path 'E:\DevToolsTest'
Get-Command java,node,mvn,git -ErrorAction SilentlyContinue | Select-Object Name,Source
```

把输出存进本轮证据目录；结束时逐项比对。

## 分支成功标准（按所选方向取用）

| 分支 | 最低实际验收 |
| --- | --- |
| Java | 新终端 JDK/Javac/Maven 路径与版本正确，最小程序编译运行、Maven 构建、IDEA 项目 SDK 和运行；GUI 无法验证则单列待验 |
| Node/Web | Node 与 npm 实际路径版本、项目内 Vue/React 等 installed 版本与解析路径、构建与页面渲染 |
| MySQL | 新实例/数据目录，端口和本机监听、真实交互登录、只读查询、服务重启后复验；秘密不进入聊天日志 |
| C | 所选编译器、调试器、目标架构一致，最小 C 编译/链接/运行，VS Code 断点调试 |
| Python | 目标解释器与 IDE 项目解释器一致，独立 venv、pip 路径、脚本运行 |
| 其他方向 | 按 [languages.md](../references/languages.md) 与 [devtools.md](../references/devtools.md) 各自的验收项执行 |

## 每个分支还要覆盖

1. 重复执行：复用而非重装，PATH 不重复。
2. 权限拒绝：拒绝后停止，不换路径绕过。
3. 网络失败：下载中断/校验失败即停，不换镜像。
4. 冲突：端口占用、同名目录、目标不可写。
5. 覆盖：**只覆盖本轮自己装的组件**，核对项目与数据未受影响。

## 清理与复核（无快照时的关键步骤）

1. 用官方卸载方式移除本轮安装；便携包删除前核对绝对路径确为本轮创建的测试根目录。
2. 重新读取 PATH 与环境变量，与基线逐项比对。
3. 确认测试根目录已删除、无残留进程与服务。
4. 把“清理了什么、是否回到基线”写进证据。

清理属于删除操作，需用户确认目标；不得以“测试收尾”为理由删除其他内容。

## 记录

每次记录 OS/build、宿主/模型版本、Skill 版本、测试场景、组件版本、实际命令（脱敏）、结果、未验项与残留。更新 [支持矩阵](../docs/support-matrix.md)。不能仅凭 AI 自述记录通过。

报告默认留在本地被忽略的目录，审查后才可摘录进公开证据。真机无法“回滚”，所以清理复核记录比快照更关键。
