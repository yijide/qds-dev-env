> 当前维护版本：QDS 0.2.8 / 向导 0.3.0-alpha.7，发布候选，非正式发布；旧版测试数据仅作历史，不作为本轮验收。

# 开发环境安装向导 · 0.3.0-alpha.7

quick-dev-setup 的可选 Harness 可视化扩展。配套 Skill 0.2.8；向导为独立预览模块，不是静默安装执行器。

## 组件目录（45 项，13 个方向）

| 分类 | 组件 |
| --- | --- |
| 语言与运行时 | Java、Node.js、Python、Go、Rust、.NET、PHP、Ruby、Kotlin、MinGW-w64、MSVC Build Tools |
| 构建与包管理 | Maven、Gradle、CMake |
| 编辑器与 IDE | VS Code、IntelliJ IDEA |
| 数据库 | MySQL、PostgreSQL、SQLite、Redis |
| 容器与运维 | Docker、kubectl、Terraform |
| 移动端 | Android SDK、Flutter |
| 数据与 AI | CUDA Toolkit、JupyterLab |
| 通用工具 | Git、7-Zip、curl |

方向：Java / Web / Python / Go / Rust / .NET / C-C++ / 移动端 / 数据库 / 容器运维 / AI / 自定义。

**推荐版本是提示，不是事实**：历史示例统一标记为未核验（`asOf: null`），只保留来源 `sourceUrl`；安装前必须按官方来源复核，界面与计划里都不得把它说成"当前最新版"。

## 页面入口与流程

通过 Harness 插件管理器安装本目录，在已开始的会话顶部选择 **环境向导** 标签（与聊天、轨迹并列）。空白会话的标签栏可能隐藏，先进入已有会话。无需另开服务器。

1. 选择 Java/Web/Python/自定义方向并勾选组件（Java、Node、Git、Python、Maven）。采用推荐是显式操作，不会自动扫描。
2. 点击只读检测；查看路径与真实的“版本未验证”状态。选择另装/复用/跳过/移除预览，填具体组件目录、缓存目录与版本要求（如 `21`、`lts`）。
3. 预览计划与移除范围。镜像默认关闭；目录移除候选默认不勾选；未知范围有警告。修改任何输入后旧计划确认失效。
4. 勾选核对并发送给 AI。用户消息进入当前会话；AI 先完善来源、许可、准确版本与具体改动，随后沿用原 Skill 的计划批准与宿主权限机制。

**业务选择不是权限弹窗，也不是执行授权。** 本版没有安装、删除、改变量或授权端点。后续工具调用/权限请求/执行结果在聊天中，不提供虚假进度条。

## 检测边界

- 运行在 Harness Host 电脑，不是浏览器设备或另一台测试机。
- 读取宿主进程 PATH 与相关 HOME 的所选文件元数据；默认不执行任何发现的程序，不递归扫描整盘，不读卸载注册表。路径失效/链接/访问失败会跳过或标 unknown。
- 显式 `probeVersions:true` 仍须内部可信文件验证器批准才查询版本（固定参数数组、无shell、有超时和输出限额）；当前生产适配器未接入验证器，保持零执行。`.cmd/.bat` 包装脚本不执行。取不到就显示"未验证"，绝不按目录名猜。
- 安装根为候选，用户/机器归属未知；not-found 不代表整个电脑未安装。
- 检测快照会话隔离且 10 分钟到期；计划操作不能接受客户端伪造的 inventory。
- 草稿仅页面内存保留，刷新清空；确认发送的文本进入会话。选择中不得输入密码/密钥。

## 文件与开发

- `core.mjs` / `core.test.mjs`：纯函数目录、计划、安全路径与精确移除预览。
- `detect.mjs`：用 Harness filesystem 读元数据；版本查询有显式请求与内部信任双门禁。当前生产接入仅元数据检测。
- `service.mjs` / `service.test.mjs`：UI 命令与 AI 工具共享操作；按会话绑定快照。
- `index.js`：Host service、`/qds-wizard` 人类命令、`qds_wizard` AI 工具。
- `client-source.js` + `ui-text.mjs` → `client.js`：React 会话 View，使用主题 token、中英字典。
- `SKILL.md`：AI 交接规则与其他宿主的集中表单回退。
- `removal-policy.md`：移除预览边界。

无运行时第三方依赖、无安装构建脚本、无外部 CDN。图标为本项目原创 SVG，MIT。

```text
node build.mjs
npm test
```

安装/更新应使用 Harness 的 plugin_manager（会影响当前 profile 的所有会话），不要手工改 profile 配置。更新已安装代码可能需要重启 Harness；不要认为编辑源文件就必然热更新。卸载本 bundle 不会卸载任何 Java/Node 软件，因为本版从不安装它们。

## 验收清单

- 自动：核心/服务/只读检测夹具、调用者一致性、非法删除/授权请求拒绝、草稿更改失效、locale键一致、JS语法和资源完整性。
- 需要真实 GUI：面板可见、中英文标题/图标、亮暗主题、键盘焦点、窄屏、真实检测错误提示、确认选择后消息进入当前会话。
- 未覆盖：跨宿主原生界面、安装/卸载自动执行、多机器兼容性、生产级安全审计。

0.2.5 的历史 9/10 门槛不继承为本扩展通过；此版本为独立预览版。

## 宿主依赖与适配（P2-12）

面板依赖宿主的**内部 API** 与**设计令牌**，两者都不属于稳定契约。宿主大版本升级后请先核对这张表，再决定是否发布本插件。

| 依赖面 | 具体项 | 缺失时的表现 |
| --- | --- | --- |
| 宿主服务 | `slots`、`locale`、`sessions`、`commands`、`tools`、`fs` | 面板显示「加载失败」并**列出缺了哪一项**，不白屏 |
| 设计令牌 | `--dsw-alias-*`（11 个：背景 3、边框 2、品牌 1、文字 2、状态 3） | 使用内置兜底色，界面会显得与主题不搭，但**仍可读可操作** |

两处兜底都有测试守着：

- `每个宿主设计令牌都有兜底色`：CSS 里不允许出现没有 fallback 的 `var(--dsw-alias-*)`；
- `宿主缺少依赖时报出缺哪一项`：`apply()` 在缺 API 时抛出带缺项名的错误。

这些声明同时写在 `package.json` 的 `dsh.compat` 里（`hostApi` / `cssTokens` / `degradation`），便于发布前批量核对。


## 0.2.8安全与发布边界

- 向导默认不运行PATH程序；未核验版本不等于未安装。一次最多12项，挂起适配器受总超时与取消约束。
- 服务端版本探测须显式 `probeVersions:true` 且内部 `trustExecutable` 验证器返回可信证据；当前发行适配器不提供验证器，故保持元数据模式。不得从客户端接收“可信”自述替代验证。
- PowerShell显式版本检查新增 `-ExpectedSHA256`：必须来自已验证官方校验或签名后的可信记录，不能把刚对未知文件计算的哈希冒充来源证明。输出和等待时间有上限；不保证终止子进程树。
- EXE只接入/撤销Skill，未签名、不绕过策略。版本与计划测试不是软件安装成功证据。

## 分发包冒烟测试（0.2.8起）

源码目录用 `npm test` 运行开发期完整回归。npm分发包有意不包含client-source/ui-text等构建源和完整测试资产；不要把源码测试复制进安装目录后运行。

在已安装包的目录运行 `npm run test:installed` 或 `node smoke-installed.mjs`。它只用随包运行时模块与模拟宿主API，验证45项检测/计划、入口注册、严格请求拒绝及dispose。不会运行真实PATH程序、安装软件、改环境或改宿主配置。

输出包含 `realHostVerified:false` 与 `browserUiVerified:false`；通过不代表Harness面板兼容、来源认证或软件安装成功。client.js是浏览器宿主产物，不用Node直接import判定UI好坏。
