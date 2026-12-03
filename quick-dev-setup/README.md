> 当前维护版本：QDS 0.2.8 / 向导 0.3.0-alpha.7，发布候选，非正式发布；旧版测试数据仅作历史，不作为本轮验收。

# 开发环境安装 Skill

> 当前修复发布：Skill 0.2.8 / 向导 0.3.0-alpha.7。以下保留历史设计/测试记录；本次真实结论以发布包根目录 `修复与回归报告.md` 为准，不继承历史通过率。

按用户方向推荐、经用户勾选后检测并由获授权的宿主 AI 安装开发环境。当前修复版本 **0.2.8**，MIT 许可。本版未完成真实软件安装/卸载闭环；历史 Java/Node 测试不自动继承。

**核心变化**：不再一上来扫描或安装整套环境，而是 **先问方向 → 推荐组件 → 用户勾选 → 只检测所选项 → 告知已有版本与路径 → 用户选安装/取消/覆盖 → 确认存储路径 → 执行并交付路径与版本**。

## 快速使用

把整个目录交给 AI 工具（或按 [接入说明](./references/host-compatibility.md) 注册），然后说：

> 帮我装开发环境

它会先问方向。选定方向后给出可勾选清单，例如：

```text
方向：Vue 前端
推荐：Node.js LTS + npm（必需）；Vue + Vite（项目内）；TypeScript、VS Code、Git（可选）
请选择本次要检测/安装的组件；已有项目请给目录，否则稍后确认新项目位置。
```

之后只检测你勾选的组件，报告**已有版本与绝对路径**，再让你逐项选：

| 选项 | 含义 |
| --- | --- |
| 安装 | 在确认位置新增，保留旧版 |
| 取消 | 不改动，可确认复用已有组件 |
| 覆盖 | 删除指定旧版后安装新版，需二次确认与备份 |

## 支持的方向（2026-11-10 目录）

| 方向 | 参考 |
| --- | --- |
| Java / JDK / Maven / IDEA | [java.md](./references/java.md) |
| Vue / React / Angular / Node.js / TypeScript | [web-node.md](./references/web-node.md) |
| Python | [python.md](./references/python.md) |
| C / C++ | [c.md](./references/c.md) |
| .NET / Go / Rust / PHP / Flutter / Android | [languages.md](./references/languages.md) |
| MySQL / PostgreSQL / SQLite / MongoDB / Redis | [database.md](./references/database.md) |
| Git / IDE / Docker / API 客户端 | [devtools.md](./references/devtools.md) |

方向菜单与调研依据见 [catalog.md](./references/catalog.md)。组件集合来自 Stack Overflow 2025 技术调查的常见方向与各产品官方文档，**不是实时市场排名**；版本、许可、系统要求一律执行时重新核实。

## 安全边界

- **默认只用官方源**；国内镜像需用户在 [config/sources.json](./config/sources.json) 显式开启并批准，AI 不得自行换源，规则见 [sources-and-mirrors.md](./references/sources-and-mirrors.md)。
- 未勾选不检测，未确认不安装，未确认路径不写入。
- 覆盖只删指定的旧版本，不碰项目源码、数据库数据、用户配置；详见 [覆盖策略](./references/replacement-policy.md)。
- 不自动接受付费试用、不购买、不操作 UAC；不自行修改执行策略、ACL、TLS 校验。
- 密码等秘密由用户在可信界面输入，不进入聊天与报告。
- 当前仅启用 Windows 10/11 本机流程；macOS/Linux/WSL 只出方案。

## 辅助脚本

| 脚本 | 作用 |
| --- | --- |
| [preflight.ps1](./scripts/preflight.ps1) | `-Components` 指定后才扫描对应 PATH 程序；默认不扫任何开发工具 |
| [verify-environment.ps1](./scripts/verify-environment.ps1) | 对明确给定的绝对 EXE 路径查版本，默认不执行 |
| [validate-skill.ps1](./scripts/validate-skill.ps1) | 结构与发布清单检查 |
| [package.ps1](./scripts/package.ps1) | 按白名单校验后生成候选包；异常包隔离、不覆盖既有产物 |
| [run-vm-checks.ps1](./scripts/run-vm-checks.ps1) | 虚拟机内安全检查入口 |

脚本只做确定性检查，不代替 AI 的推荐与会话交互；说明见 [scripts/README.md](./scripts/README.md)。

## 给其他大模型的测试套件

| 文件 | 用途 |
| --- | --- |
| [llm-test-plan.md](./tests/llm-test-plan.md) | 执行手册：角色隔离、环境准备、自动化步骤、判分与红线 |
| [test-cases.json](./tests/test-cases.json) | 30 条机器可读用例（对话、检测、安装、取消、覆盖、失败、报告） |
| [llm-test-report.md](./tests/llm-test-report.md) | 结果报告模板 |
| [run-safe-suite.ps1](./scripts/run-safe-suite.ps1) | 自动化跑结构/自检/预检/版本检查默认值，输出 suite.json |
| [run-release-check.ps1](./scripts/run-release-check.ps1) | 发布就绪检查：A/R/S/E 自动门槛 + B/C/D/F/G 证据门，结果写到桌面 work root |

自动化部分覆盖 13 项脚本行为；对话与安装类需按用例逐条执行，且被测会话不得看到判据。

## 本版验证状态

- 本版安全脚本扩展套件13/13；完整包及独立Skill包已实际逐项读取与哈希核验；详见发布包根报告。
- 本版真实宿主GUI及可恢复Windows VM的软件安装/卸载仍未验收。

### 历史验证记录（不代表本版验收）

- **0.1.0-beta.1** 的 Java 分支曾在 Windows 11 虚拟机完成安装/复用/环境自愈/校验防护/拒绝授权/中断续作验证，记录在 [support-matrix.md](./docs/support-matrix.md)。
- **0.2.0 重构未做安装实测**：交互顺序、Node/Vue 等新方向、`-Components` 检测与脚本改动都只经过静态审查。此前 Java 的通过结论**不自动继承**到新版本。
- 历史打包脚本曾因执行环境策略拦截未验证；详见 [engineering-status.md](./docs/engineering-status.md)。

## 目录结构

```text
SKILL.md                 主流程（方向→推荐→勾选→检测→动作→路径→验收）
references/              方向分支、检测、覆盖策略、报告模板
platforms/               Windows 流程与扩展模板
scripts/                 辅助脚本
tests/                   行为验收与虚拟机测试方案
docs/                    迁移测试、支持矩阵、工程记录
```

更新应使用接入器先核对清单、已有受管文件和备份再升级；不要手工整体覆盖含用户文件的目录。独立指令包应核对 `release-files.json` 与实际受管文件，不把用户文件加入受管范围。移除 Skill 只移除指令包，不会卸载它安装过的软件。
