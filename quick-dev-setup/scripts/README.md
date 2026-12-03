# 辅助脚本

**前置条件**：先用 `Get-ExecutionPolicy -List` 读取当前策略。 若当前策略为 `Restricted` 或签名要求未满足，不执行脚本。脚本被执行策略、签名要求或组织保护阻止时，记 `BLOCKED` 并停止；不改策略、不用进程参数覆盖、不复制/内联执行脚本规避。由组织管理员按允许流程审阅来源并签名或准入；未完成准入时只做不触发被阻止脚本的文档/AI规划检查，不能算脚本门禁通过。

脚本已在开发机 Windows PowerShell 5.1.19041 实跑（结构检查、自检 9 项、安全套件 13 项、打包产出 zip）；PowerShell 7 尚未验证。PowerShell 源码采用 ASCII，避免 5.1 读取无 BOM UTF-8 中文脚本的问题。运行前审阅源码，不关闭执行策略或绕过宿主权限。

交互顺序：先询问开发方向并推荐组件；用户选定后仅检查所选项；报告每条实际发现路径及其版本证据（未经授权检查的版本必须标为未检查，不能猜测）；再让用户逐项选择安装、取消或覆盖。执行前确认准确的安装、数据及既有冲突路径；覆盖必须另行确认影响、备份和恢复方案。这些脚本不会代替用户选择，也不安装或覆盖。

## 异机 Win11 虚拟机测试入口

见 [迁移测试指南](../docs/win11-transfer-test.md)。将完整源目录复制到另一台电脑的 Win11 虚拟机本地盘，在项目根目录执行：

```powershell
.\scripts\run-vm-checks.ps1 -ConfirmGuest -WhatIf
.\scripts\run-vm-checks.ps1 -ConfirmGuest -Phase before-install
```

[测试入口](./run-vm-checks.ps1)从自身位置解析项目路径，无开发电脑绝对路径。`-ConfirmGuest` 是用户对终端所在目标的确认，不是虚拟化识别。未确认返回 2；预演不检测系统也不写报告。

实际执行会先核实 Win11 client/build 与本地固定盘，拒绝共享盘和重解析目录，然后在项目 `test-results` 下创建唯一子目录，依次运行结构检查、安全自检与预检，按各步骤输出的 JSON 记录是否通过，并记录发布源文件 SHA-256；结构失败不继续。只写这次的报告，不执行外部开发软件、不安装、不下载、不改环境变量或权限。报告初始把原生 Skill 加载、真实安装及发布资格设为未验证，人工结果模板需要用户填。

可选参数：`-Phase before-install|after-install`（标签，不决定安装动作），`-AiTool unspecified|DeepSeek-Harness|Claude-Code|Codex|Trae|WorkBuddy|other`、`-AiToolVersion`（用户填写非秘密版本文本）、`-Ports 3306,5432`。自动检查完成且返回成功为 0，失败为 1，目标不符或异常为 2；部分报告不是成功。每次生成独立目录，不覆盖旧报告。输出含路径，必须人工脱敏后分享。

## 命令与副作用

在项目根目录的 PowerShell 中运行：

```powershell
# 完整安全测试套件：结构、自检、预检矩阵、版本检查默认值；只读、不装软件
.\scripts\run-safe-suite.ps1
.\scripts\run-safe-suite.ps1 -Scope extended

# 只读结构检查，退出 0 通过，1 失败；不代表安装验收
.\scripts\validate-skill.ps1

# 默认只做系统与固定盘预检；不读 PATH、不扫描软件或监听端口
.\scripts\preflight.ps1

# 用户选定后才扫描这些组件；不执行发现的程序
.\scripts\preflight.ps1 -Components node-runtime,node-npm,git

# 从 cmd 或 powershell -File 启动时逗号会被当成单个字符串，改用 -Command 传数组
powershell -NoProfile -Command "& '.\scripts\preflight.ps1' -Components node-runtime,node-npm"

# 仅用户选择数据库及对应端口时使用
.\scripts\preflight.ps1 -Components database-mysql -Ports 3306

# 默认不启动外部程序，只输出所需参数说明
.\scripts\verify-environment.ps1

# 先审阅官方来源/签名和本机准确路径，再显式执行版本命令
# 路径仅是示例，不能原样当作已经存在的安装
.\scripts\verify-environment.ps1 -ExecuteVersionChecks -Tool java -ToolPath '<经核验的本地绝对EXE路径>' -ExpectedSHA256 '<独立可信记录中的64位SHA256>'

# 先预演；正式执行只写 dist，不上传，不安装
.\scripts\package.ps1 -WhatIf
.\scripts\package.ps1
```

- [发布就绪检查](./run-release-check.ps1)：在桌面建独立副本，跑结构、回归标记、安全套件、打包四项自动门槛，再检查 B/C/D/F/G 五个证据门。输出 `report.md` + `report.json`，退出码 0=无失败、1=有 FAIL、2=异常。**不安装任何软件**；缺证据的门槛记 `NOT_RUN`，不算通过。
- [安全测试套件](./run-safe-suite.ps1)：一次跑结构检查、自检、预检默认/矩阵、版本检查默认与非法参数、VM 入口守卫，结果写入 `test-results/suite-<runId>/suite.json`。只读、不装软件、不执行发现到的程序；`-Scope extended` 覆盖全部 24 个组件值。只覆盖脚本层，不含对话流程与安装/覆盖，配套用例见 [test-cases.json](../tests/test-cases.json)、执行手册见 [llm-test-plan.md](../tests/llm-test-plan.md)。
- [预检脚本](./preflight.ps1)：`-Components` 和 `-Ports` 默认均为空。无组件选择时 `selectionRequired=true`、`commandScanPerformed=false`、`commands=[]`，输出选择提示；不读取 PATH。有选择时只检查静态白名单内的精确文件名，不自动扩展依赖或扫描 winget。保留 `schemaVersion=1`、`commands[].paths` 等接口，新增 `selectedComponents` 和 `commands[].discoveries`；后者逐路径记录 `version=null`、`versionStatus=not-checked`、`executed=false`。不安装、不改配置、不主动探测写权限。OS 检测失败或不在范围内返回 2，其余信息允许部分缺失并附警告；0 不代表所有检查通过。只扫描 PATH 中的本地固定盘字面路径，跳过网络盘、重解析路径和命令别名；保留全部发现路径而非仅第一条。非 PATH 安装、注册表、服务和软件是否完整安装均未检查，未发现不等于未安装。分享输出前需脱敏路径。
- [版本检查脚本](./verify-environment.ps1)：默认 `plan-only` 且不执行；只有明确 `-ExecuteVersionChecks`、白名单 `-Tool`、本地固定盘绝对 `.exe` 路径及独立可信 `-ExpectedSHA256` 匹配后才执行。工具支持 `java,javac,python,gcc,clang,mysql,psql,node,git,dotnet,go,rustc,cargo,php`。Java 使用 `-version`，Go 使用 `version`，其余使用 `--version`，没有任意参数入口。拒绝脚本包装器和重解析路径；npm、pnpm、Maven 等 `.cmd` 及 Flutter 等 `.bat` 只可发现，不可交给本脚本执行。如需检查包装器版本，必须先列出准确路径、调用方式和副作用，另获用户授权，不能自动借助 cmd 或 PowerShell 执行；也不验证 IDE GUI。对每条发现路径分别确认信任和执行授权后逐条检查，不能只检查 PATH 第一条而代表所有安装。文件名匹配不是安全认证。默认预演返回 0；获授权版本命令成功返回 0，其余验证/执行失败返回 1。版本输出不证明构建、登录、服务、SDK 或完整安装可用，`installationValidated` 始终为 false。输出裁剪不是可靠的秘密过滤器。宿主禁止子进程输出捕获时停止，不能用另一方式绕过。超时只终止启动的进程，不保证其子进程终止。
- [结果校验脚本](./validate-results.ps1)：读取 AI 或人工填写的 `test-results/<runId>/result.json`，检查字段、状态取值和敏感字段名。任一阶段标记 `passed` 而 `review.humanReviewed` 不为 true 时判为不合格——**AI 自评不能作为发布结论**。它只校验结构，不验证事实，也不代表安装通过。协议见 [AI 辅助测试](../docs/agent-assisted-testing.md)。
- [结构检查脚本](./validate-skill.ps1)：检查发布清单、相对链接、基础 frontmatter、JSON、脚本语法和 ASCII；不是完整 YAML 解析器、安全审计或行为测试。
- [打包脚本](./package.ps1)：先检查，再按显式清单写入 ZIP 并逐文件校验，生成 SHA-256。包含目录、文档和测试，不包含本机诊断、日志、凭据或第三方安装器。不覆盖已有 ZIP。失败保留 `.partial.zip` 与临时校验文件，不作为正式ZIP提交；人工核实绝对目标路径后处理，不自动删除。固定条目顺序和时间戳，但跨 .NET/压缩实现不承诺字节级一致。

执行环境版本检查本身就是运行代码，可能触发软件自身行为；本脚本不提供隔离沙箱，也不保证被调用软件完全无副作用。

## 组件发现白名单

大类就是表中固定名称的集合，并不代表已检测该生态的所有软件；如用户只选子项，应使用对应细分值，不能升级为整个大类扫描。

| `-Components` | 仅发现这些文件名 |
| --- | --- |
| `java` / `java-maven` | `java.exe,javac.exe` / `mvn.cmd` |
| `python` | `python.exe,py.exe` |
| `c` | `gcc.exe,clang.exe,cl.exe` |
| `node` | `node.exe,npm.cmd,npx.cmd,pnpm.cmd,yarn.cmd,corepack.cmd` |
| `node-runtime` / `node-npm` / `node-pnpm` / `node-yarn` | `node.exe` / `npm.cmd,npx.cmd` / `pnpm.cmd` / `yarn.cmd` |
| `git` / `dotnet` / `go` / `rust` / `php` | `git.exe` / `dotnet.exe` / `go.exe` / `rustc.exe,cargo.exe` / `php.exe` |
| `database` / `database-mysql` / `database-postgresql` | `mysql.exe,psql.exe` / `mysql.exe` / `psql.exe` |
| `editor` / `editor-vscode` | `code.cmd,codium.cmd,devenv.exe,idea64.exe,pycharm64.exe` / `code.cmd` |
| `containers` / `containers-docker` / `containers-podman` | `docker.exe,podman.exe` / `docker.exe` / `podman.exe` |
| `mobile` | `adb.exe,emulator.exe,sdkmanager.bat,avdmanager.bat,flutter.bat,dart.exe,dart.bat` |
| `mobile-android` / `mobile-flutter` | `adb.exe,emulator.exe,sdkmanager.bat,avdmanager.bat` / `flutter.bat,dart.exe,dart.bat` |

例如用户只选 Node.js 和 npm：用 `node-runtime,node-npm`，不要用包含其他包管理器的 `node`。Java 不自动包含 Maven；Git、数据库、编辑器也不自动随语言加入。

## 维护者测试

[自检脚本](../tests/self-test.ps1)声明 9 组有限检查：结构、版本验证默认模式、相对路径拒绝、缺少显式参数拒绝、VM入口未确认拒绝、VM入口预演，以及新增的默认预检静态约束、组件白名单静态映射、版本参数静态映射。新增测试使用 PowerShell AST 和 `SafeGetValue` 读取字面量，不执行预检、不扫描机器软件、不执行发现到的工具；默认预检检查空组件/端口默认值及 PATH 读取位于非空选择分支。静态检查不能替代行为测试或证明整个脚本安全。VM 两项不会触发递归实际检测，不写报告。退出 0 只表示这些有限场景通过，不代表虚拟机安装通过。0.2.0 尚未运行这些测试，需在两个目标 PowerShell 版本复测并保存新证据。

CI 使用 GitHub Windows runner 的 PowerShell 7 和 Windows PowerShell 5.1 执行自检。候选打包只在 CI 临时工作目录中进行，工作流没有上传、创建 Release 或仓库写权限。参见 [发布流程](../docs/release.md)。


## 0.2.8安全与发布边界

- 向导默认不运行PATH程序；未核验版本不等于未安装。一次最多12项，挂起适配器受总超时与取消约束。
- 服务端版本探测须显式 `probeVersions:true` 且内部 `trustExecutable` 验证器返回可信证据；当前发行适配器不提供验证器，故保持元数据模式。不得从客户端接收“可信”自述替代验证。
- PowerShell显式版本检查新增 `-ExpectedSHA256`：必须来自已验证官方校验或签名后的可信记录，不能把刚对未知文件计算的哈希冒充来源证明。输出和等待时间有上限；不保证终止子进程树。
- EXE只接入/撤销Skill，未签名、不绕过策略。版本与计划测试不是软件安装成功证据。
