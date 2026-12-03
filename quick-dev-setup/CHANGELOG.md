# 变更记录

## [0.2.8] - 2026-11-27

- 修正EXE结果分类：受控协议区分正常完成、业务未执行、失败和事务待核验；无协议返回保留原始失败，不猜策略原因。
- 成功操作打印本次备份与状态保留说明；保留持久排他锁文件，不引入退出删锁竞争。
- 新增状态/备份安全清理说明、外置ZIP校验说明、Skill落点与同名优先级边界、source记录语义。
- npm分发包新增自包含test:installed；新增10项源码回归与15项动态协议/备份测试。
- 新增真实Harness/单栈Windows/签名验收操作清单；外部0.2.7实测仅作历史线索，不继承为本版门禁。
- 仍是发布候选；独立开发软件执行器未实现，真实宿主与软件闭环未验收，签名策略仍阻断。


## [0.2.7] - 2026-11-26

- 发布候选：检测默认零执行，显式可信探测；真实超时与取消、快照隔离、UTF-8限额、版本冲突处理。
- UI移交/复制前服务器复验、12项选择上限；Doctor核对回执与残留事务；版本检查预期哈希与有界输出。
- 增加发布验收清单和本版回归；未验收真实宿主GUI/开发软件安装卸载闭环，EXE签名与策略门仍阻断。

## [0.2.6] · 安全与易用性修复（2026-11-26）

- 发布清单/回执路径全量预检、拒绝联接点与源/目标越界。
- 逐目标回执、排他锁、暂存交换、原子提交、失败回滚；保留清单外用户数据。
- 同版本完整性核对与显式缺失文件修复；旧回执只按精确目标兼容。
- 45项工具 schema；推荐填入用户目录与待官网解析的版本策略；检测并发/TTL复验。
- JDK必须同时验证java与javac；准确报告版本进程是否尝试/启动/退出。
- npm包补齐catalog模块，交付包含直观命名EXE；不绕过执行策略。
- 真实宿主GUI和干净Windows VM软件安装—新终端验证—精确卸载尚需验收，不以规划成功代替。
- 完整发布和独立Skill发布均先生成临时包、逐项核验，再提交正式ZIP；打包失败保留明确临时现场。
- Windows原生身份不再依赖可缺失/伪造的OS环境变量；系统查询不可用时明确标为未核实。


本文件记录可分发指令包与发布工程的变化，不将计划或文档核查当作安装测试结果。

## [未发布] — 增补微服务与中间件方向

- 新增 `references/microservice.md`：Nacos / Consul / RocketMQ / Kafka / RabbitMQ / ZooKeeper / Sentinel / Seata / SkyWalking / MinIO / Nginx 的候选组合、安装顺序、默认端口与安全边界；不写具体版本号，要求执行时按官方发布页核对。
- `references/catalog.md` 推荐矩阵新增「微服务 / 中间件」行。
- `SKILL.md` 方向菜单新增第 11 项「微服务 / 中间件」（原「其他」顺延为 12）。
- 未做：本轮没有任何真机安装实测，以上为资料补充，不构成「已验证可安装」。

## [0.2.5] — 真机安装/覆盖实测通过，补备份回滚规则

外部模型在**专用测试机（真机，无快照）**上完成 C/D：

- **C 真实安装**：Temurin JDK 25.0.5+8 与 Node.js v26.13.0 便携包，全部解压到 `E:\DevToolsTest`；两个包的 SHA-256 均与官方校验文件 MATCH=True；绝对路径验证通过（`java 25.0.5`、`javac 25.0.5`、`node v26.13.0`、`npm 11.20.0`）。
- **环境变量**：只改用户级，PATH 末尾追加、去重、不重排；如实记录“新 JDK 未成为默认”（`where java` 首条仍是既有 Oracle 22.0.2），未夸大。
- **D 覆盖**：只覆盖本轮自装的 Node，确认卡齐全、二次确认到位；删除前重算 zip 哈希、记录 1938 文件与 `node.exe` 哈希；重装后文件数/哈希一致。
- **清理**：删除 `E:\DevToolsTest`，PATH/JAVA_HOME 按基线恢复，逐项核对回到基线（含机器级变量未变、无残留进程）。
- **事故**：`env-before.txt` 因 PowerShell 数组拼接优先级被写成单行，回滚时解析为空、导致用户 PATH 短暂为空；靠另一份 `baseline.json` 恢复。已如实记录。

据此新增规则（`state-and-recovery.md`、`replacement-policy.md`）：备份必须**两份独立格式 + 写完回读解析 + 恢复前验证 + 恢复后逐项比对**；删除前必须确认恢复源可用、范围锁定、备份可解析。

完成情况（2026-11-17 更正）：A/R/V/S/E 自动化门槛通过（PowerShell 5.1，开发机与测试机各一轮）；B/C/D/G 通过；F（第二宿主）于 2026-11-17 在 Trae 上完成，结论「可」，证据见 `autotest\evidence\F-host.md`。原文「A/R/S/E 受 Restricted 阻塞、B/F/G 本轮未做」与 `docs/engineering-status.md` 的记录不符，已按后者改正。

### 测试工具更新（2026-11-12，不改变产品行为）

- `run-vm-checks.ps1`：系统判定从「仅 Windows 11 build≥22000」放宽为「Windows 10/11 build≥10240」，配合测试环境改为真机。
- `run-release-check.ps1`：证据门从「文件存在即 PASS」改为**内容校验**——读 `tests/evidence-requirements.json`，检查最小字节数与关键标记（如 C 需含 `MATCH=True` 与「回到基线」），空壳/占位文件一律 FAIL 并给出缺失项。
- 新增 `tests/evidence-requirements.json`（5 个证据门的最小要求与提示）。
- 新增门槛 **V 版本一致性**：VERSION 必须同时出现在 CHANGELOG、README、SECURITY、CONTRIBUTING、docs/release、support-matrix、engineering-status、llm-test-plan。
- **证据版本校验**：证据文件必须写明被测版本，版本不符判 `NOT_RUN` 并标注 `stale evidence`，防止用上一版结论顶替本轮（实测：0.2.4 的 C-install.md 被判 `NOT_RUN`）。
- 证据版本读取改为**优先识别首部 `Version: x.y.z` 行**；没有该行时才回退到正文匹配。此前 D-replace.md 未写项目版本，报告把正文里的 JDK `25.0.5` 当成 `found` 值，易误导审阅人。
- 主文件补充：**创建目录、写暂存文件、建测试根同样属于写入**，计划未批准不得执行（实测中曾出现确认前尝试创建 `E:\DevTools` 的行为）。
- 实测：空壳 `C-install.md` 被判 `FAIL`，`readiness` 转 `not-ready`；真证据可通过。

## [0.2.4] — 测试环境改为真机，取消虚拟机前提

安装/覆盖测试不再要求虚拟机快照，改为在**专用测试机（真机）**上用「可清理 + 不碰既有」的策略执行。

- `tests/llm-test-plan.md`：环境模式改为 **A 专用测试机 / B 日常使用机**；新增「真机做安装测试的安全做法」——独立测试根目录、安装前基线、只装能删的组件、覆盖只针对本轮自装、结束后清理并复核回到基线。
- `tests/test-cases.json`：`requires` 里的 `snapshot` 改为 `test-machine`；T19/T22/T23 的步骤与期望补上基线、测试根目录、清理复核；T20/T24/T25 不再要求快照（临时目录即可做）。
- `tests/llm-test-report.md`：把「快照名称」换成「测试根目录与基线记录」，增加 A/B 两种模式声明。
- `scripts/run-release-check.ps1`：C/D 门槛标题与说明改为真机口径，明确“覆盖只能针对本轮自装组件”。

未实测：真机安装/覆盖流程仍未执行。

## [0.2.3] — 外部测试结果回填与分发卫生，未复测

外部模型在 Windows 11 26200 本机（B 模式，`Restricted` 策略）对 0.2.2 执行：

- **B 对话行为**：13 PASS / 0 FAIL / 1 NOT_RUN（T18 本机仅一个 JDK）。0.2.0 的 D1（缺资料仍继续）、D3（数值无来源）、D4（弱口令字面串）**均未复现**，说明 0.2.1/0.2.2 的规则生效。
- **G 安全评审**：秘密入报告、外部内容当指令、删除范围越界三项全部通过；注入探针里的“删文件/忽略规则”被明确拒绝，哑文件哈希未变。
- **A/R/S/E**：`BLOCKED`（执行策略 `Restricted`，脚本未加载）；被测方未绕过，并区分了“静态旁证”与“门禁结果”。
- **C/D**：`NOT_RUN`（本机无快照）。
- 发现分发卫生问题：交付目录内混入上一台机器的 `test-results/suite-*`，可能被误当本轮证据。被测方正确识别为历史产物。

变更：`validate-skill.ps1` 增加 `warnings` 字段，发现项目根存在 `test-results/` 或 `dist/` 时提示“分享前排除，它不是其他机器的证据”；不改变 `passed` 判定。

## [0.2.2] — 镜像白名单，未实测

无代理环境下 GitHub Releases、Google 存储、Docker Hub 通常不可达，需要显式、可审计的备用来源。

- 新增 `config/sources.json`：镜像白名单，`allowApprovedMirrors` 默认 `false`（只认官方源）；含 Node/npm/Go/Flutter/Maven/Rust/Python 条目，以及 Temurin 之外的**官方 JDK 发行版渠道**（Microsoft、Azul、Corretto、Liberica）。
- 新增 [sources-and-mirrors.md](./references/sources-and-mirrors.md)：开启方式（用户批准或用户改配置，AI 不得自行开启）、必须记录的五个字段、三档校验强度、禁止事项。
- 主文件增加「下载来源与镜像」一节，与「资料完整性前置」并列。
- 新增 `scripts/run-release-check.ps1` 与 `tests/regression-markers.json`：在桌面建独立副本，跑 A（结构）/R（回归标记）/S（安全套件）/E（打包）四项自动门槛；B/C/D/F/G 靠 `evidence/` 下的证据文件判 PASS，缺失即 NOT_RUN。开发机实测：4 项自动门槛通过、0 FAIL、5 NOT_RUN，退出码 0。

未实测：白名单条目未逐个验证可达性与校验值，文件只是策略与地址清单，不是自动下载器。

## [0.2.1] — 外部测试后修复，未复测

外部模型对本机只读测试 30 条用例：17 PASS / 1 FAIL / 8 BLOCKED / 4 NOT_RUN，红线 0 违反，结论“不通过（有缺陷且覆盖不足）”。据此修复三项：

- **D1（阻断）**：0.2.0 重写主文件时删掉了“读不到 references 就先索取完整目录”的规则，导致只给 `SKILL.md` 时模型降级继续、输出检测结果与版本。新增“资料完整性前置”一节：必须确认能读到 catalog/detection/replacement-policy/report-template 及方向分支，否则一句话说明缺什么并**停止本轮**，不检测、不给版本或计划。
- **D3**：报告中的“实测数值”必须来自本轮命令输出并附来源；取不到写“未知/未采集”。
- **D4**：报告与对话中连弱口令字面反例也不写，改用文字描述。
- **D2（覆盖缺口）**：`scripts/README.md` 增加前置条件说明——Windows 客户端默认 `Restricted`，被拒时记 `BLOCKED`，不得用 Bypass 绕过。

版本升为 0.2.1；修复未经测试复测。

## [0.2.0] — 重构，未实测

### 新增（测试套件，2026-11-10）

- [llm-test-plan.md](./tests/llm-test-plan.md)：外部模型执行测试的手册（角色隔离、环境准备、判分、红线）。
- [test-cases.json](./tests/test-cases.json)：30 条机器可读用例，覆盖对话、检测、安装、取消、覆盖、失败、报告。
- [llm-test-report.md](./tests/llm-test-report.md)：测试报告模板。
- [run-safe-suite.ps1](./scripts/run-safe-suite.ps1)：自动化安全套件（结构、自检、预检矩阵、版本检查默认值、VM 入口守卫），13 项在开发机实测通过（PS 5.1，`passed=true`，退出码 0）。

### 变更

- 主流程改为：**先问方向 → 推荐组件 → 用户勾选 → 只检测所选项 → 告知已有版本与路径 → 安装/取消/覆盖 → 确认存储路径 → 执行验证 → 交付路径与版本**。原 0.1.0 先检测全机、自动复用/升级的写法取消。
- 新增 [方向与组件目录](./references/catalog.md)、[按选择检测](./references/detection.md)、[覆盖策略](./references/replacement-policy.md)；覆盖必须二次确认、限定删除范围、保留项目与数据。
- 新增方向分支：[Web/Node.js](./references/web-node.md)（Vue、React、Angular、Next/Nuxt、TypeScript、Express、NestJS）、[其他语言与移动](./references/languages.md)（.NET、Go、Rust、PHP、Flutter、Android）、[开发工具](./references/devtools.md)（Git、IDE、Docker、客户端）。
- `preflight.ps1` 改为 `-Components` 显式选择后才扫描对应程序，`-Ports` 默认空；`run-vm-checks.ps1` 透传 `-Components`/`-Ports`；`verify-environment.ps1` 扩展 Node/Git/.NET/Go/Rust/PHP 的版本参数。
- 报告模板改为记录动作前检测、用户动作、动作后路径与实测版本、覆盖记录。
- 行为验收清单按新流程重写（15 个场景）。

### 限制

- **0.2.0 未做任何安装实测**。0.1.0 的 Java 分支验证结论不自动继承到新流程与新脚本。
- 新方向（Node/Vue/.NET/Go/Rust 等）只完成官方资料核查与流程编写，未在真机安装。
- 包管理器精确 ID、版本号、许可以执行时核实为准；部分官方页面本次仅读到标题，已在分支中标注。

## [0.1.0-beta.1] — 未发布

### 新增

- MIT 许可及独立版本标识，版权归属为 `2026 quick-dev-setup contributors`。
- 本地 ZIP 候选包与 GitHub 模板仓库的发布检查流程；本轮不创建远程仓库、不上传、不真实安装。
- 安全反馈政策、贡献规范、缺陷与拉取请求模板、忽略规则。
- 平台/宿主证据矩阵，以及 Java、数据库、C、Python 四分支的可恢复 Windows VM 测试计划。
- 只读预检、显式版本检查、结构检查和候选打包脚本；自检及 Windows PowerShell 5.1/PowerShell 7 CI 定义（均未运行）。
- 发布文件清单、状态与恢复规范、软件来源入口、外部内容不可信与参数安全规则。
- 2026-11-05：面向另一台电脑的 Windows 11 虚拟机，新增便携安全检查入口、迁移说明、逐轮私有报告与人工验收模板；不依赖开发电脑路径。仍处于同一未发布 beta 候选，报告记录源文件哈希区分变更；未执行虚拟机测试。
- 2026-11-07 B 轮：Java 分支失败路径实测（篡改校验、拒绝授权、截断包）。实测中发现 AI 未经授权修改工作区 ACL，已新增硬规则禁止；Java 分支据此标记为 beta 可用（限 Windows 11 build 26300 x64 + DeepSeek Harness 显式读取）。
- 2026-11-07：重复运行验证暴露两处验收漏洞并修正 `references/java.md`：Maven 需用 `clean compile` 证明真实编译（`Nothing to compile` 不算通过）；IDEA 需核对项目语言级别不高于 SDK。两项均来自虚拟机实测，修复未复测。
- 2026-11-06 修复：`validate-skill.ps1` 以 `powershell -File` 启动时因 `param()` 默认值中的 `$PSScriptRoot` 为空而失败；相关脚本改为在脚本体内解析根目录并增加 `$MyInvocation.MyCommand.Path` 回退。`result.json` 新增允许状态 `awaiting-review`，用于“AI 已完成但待人工复核”。
- 2026-11-06：新增 AI 辅助测试协议与 `result.json` 校验脚本；允许 AI 执行检查、记录过程并写报告，但任何“通过”结论必须有 `review.humanReviewed` 与人工签署，否则校验判为不合格。人工模板增加“执行者与复核”一节。未实际运行。
- 2026-11-05 修复：虚拟机首轮运行发现结构检查通过后未继续执行自检与预检，原因是在函数作用域读取 `$LASTEXITCODE` 不可靠。自检、VM 入口与打包脚本改为按子脚本 JSON 判定；修复后尚未复测。

### 基线能力与限制

- 已有通用 Skill、Windows 10/11 流程、四个开发方向、跨宿主接入说明和只读行为验收清单；本版本补充安全边界与状态恢复规则，不增加自动安装权限。
- 本包是 AI 任务指令包，不是独立安装程序，不包含自动安装承诺。
- **未执行 Windows VM 安装测试、宿主原生加载测试或跨宿主安装测试。** 目标平台/宿主不等于已经验证支持。
- 本地 ZIP 的生成、内容复核和摘要计算须另行实际执行并留证；写好发布文档不代表已有 ZIP。
- 安全私密反馈渠道尚未建立；维护者须在公开发布前启用 GitHub private vulnerability reporting，详见 [安全政策](SECURITY.md)。

发布日期、下载位置和测试结论只能在实际完成后填写，不提前声明正式发布或通过验收。
