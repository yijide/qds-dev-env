> 当前维护版本：QDS 0.2.8 / 向导 0.3.0-alpha.7，发布候选，非正式发布；旧版测试数据仅作历史，不作为本轮验收。

# Skill接入器 · QDS 0.2.8

`开发环境助手-Skill接入器.exe` 是轻量外壳，需要同目录 `qds-install.ps1` 与上级 `quick-dev-setup` 完整目录；不需要安装.NET SDK。它不安装/卸载任何开发软件，不修改PATH或注册表，不联网。

## 用法（在本目录的PowerShell里）

```powershell
.\开发环境助手-Skill接入器.exe -Action List
.\开发环境助手-Skill接入器.exe -Action Doctor
.\开发环境助手-Skill接入器.exe -Action Install -HostName claude -Scope user -DryRun
.\开发环境助手-Skill接入器.exe -Action Install -HostName codex -Scope project -ProjectPath "D:\我的项目"
.\开发环境助手-Skill接入器.exe -Action Uninstall -HostName codex -Scope project -ProjectPath "D:\我的项目"
```

- `List` 仅展示支持的目录，不证明宿主已安装；`Doctor` 核验源、精确目标回执和残留事务，不证明宿主已加载。
- 默认提示确认；`-Yes` 只确认本次明确的Skill文件操作；`-DryRun` 零写入。
- `Install -Repair` 只在有有效回执时补回缺失文件；修改过的受管文件仍整体拒绝覆盖。无回执的既有目录不能自动认领。
- `-Root` 可指定模拟用户根用于测试；真实使用默认USERPROFILE。项目范围必须显式提供ProjectPath。
- 发现联接点、非法清单、受管文件变化或残留事务即停止；不自动扩大权限或清理未知路径。

## 回执与备份

用户根下 `.qds-installer/receipts/<host>-<scope>-<目标SHA256>.json` 每目标独立；含精确文件路径与SHA256。只兼容目标身份一致的旧schema1回执。

升级/卸载有完整变更前备份，实际路径打印在终端；清单外用户文件及空目录保留。提交前重新检查回执与目标。未提交失败回滚；已提交但清理失败保留事务日志，不伪装完全清理成功。

`.qds-installer/transactions` 有旧日志时停止并保留现场。对照日志target/rollback/backup及哈希，由用户或维护人员批准恢复；不得只删除日志后直接重试。

## 执行策略和发行

EXE未签名。Windows执行策略/组织安全策略可能阻止脚本，此时返回非0并明确提示；不使用ExecutionPolicy Bypass、不修改执行策略、不建议无条件绕过SmartScreen。可让管理员按组织流程签名，或改为让AI显式读取Skill。

构建：`build-exe.ps1` 使用已发现的系统csc；`package.ps1` 验证全量路径后生成完整中文命名ZIP及SHA256，不覆盖已有产物。发布包包含向导源码与模块，不只包含Skill。


## 0.2.8安全与发布边界

- 向导默认不运行PATH程序；未核验版本不等于未安装。一次最多12项，挂起适配器受总超时与取消约束。
- 服务端版本探测须显式 `probeVersions:true` 且内部 `trustExecutable` 验证器返回可信证据；当前发行适配器不提供验证器，故保持元数据模式。不得从客户端接收“可信”自述替代验证。
- PowerShell显式版本检查新增 `-ExpectedSHA256`：必须来自已验证官方校验或签名后的可信记录，不能把刚对未知文件计算的哈希冒充来源证明。输出和等待时间有上限；不保证终止子进程树。
- EXE只接入/撤销Skill，未签名、不绕过策略。版本与计划测试不是软件安装成功证据。

## 安装落点与同名Skill

本版本 `-HostName codex -Scope user` 的配置落点是 `~/.agents/skills/quick-dev-setup`，不是 `~/.codex/skills`；`~`取USERPROFILE（测试时可显式传-Root）。项目范围为显式ProjectPath下的 `.agents/skills/quick-dev-setup`。Claude用户范围为 `~/.claude/skills/quick-dev-setup`。实际精确路径以List/计划输出为准。

这些是本版安装器的目标映射，不保证每个宿主版本都支持；不得推断DeepSeek Harness与Codex的加载规则相同。安装器不迁移或删除其他目录的同名Skill。若多处存在同名副本，加载优先级必须在目标宿主实测；不要先删旧副本来“验证”。

## 返回结果与保留状态

直接调用PS脚本与EXE公开返回码：0=本命令正常完成（仍需看语义；List/Doctor不代表安装），1=未执行/业务条件拒绝，2=失败或安全检查拒绝，3=事务/清理待核验。EXE与脚本使用内部受控退出协议；脚本未进入结果处理器时只报告FAIL和原始退出码，不根据退出码猜测策略原因。无协议的0也不当作成功。

`source`只记录安装时源目录，可能已经移动或删除；不是永久恢复地址，不会从该路径自动取回文件。恢复必须另外核验可信发布包及准确版本。回执归属校验依据精确target、host/scope、受管路径与哈希，不把source存在性当归属条件。

备份、锁文件与清理边界见 [状态与备份清理说明](状态与备份清理说明.md)。不要一键清空整个 `.qds-installer`。
