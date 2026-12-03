# AI 辅助测试与结果写入协议

## 允许与禁止

在可恢复的测试虚拟机内，AI 工具**可以**：

1. 运行 `scripts/run-vm-checks.ps1` 并读取其报告。
2. 执行只读探测和显式版本检查，原样记录命令、退出码与输出。
3. 把测试过程写入 `test-results/<runId>/` 下的文件。
4. 提出安装计划，在用户逐项批准后执行，并记录每条命令及真实结果。
5. 汇总"我做了什么"，供人工判断。

AI **不可以**：

1. 把自己执行的检查结论写成最终"通过"。
2. 代替人工确认 GUI 表现、许可接受、UAC 交互、付费决策。
3. 填写 `review.humanReviewed = true` 或代签复核人。
4. 把"计划已输出""命令无报错"当成"该分支安装可用"。
5. 在报告中写入密码、令牌、许可证密钥或未经审查的完整日志。

人工**必须**完成：批准安装、复核关键结论、抽查证据、签署复核。

## 为什么不能自评

- 同一个模型既遵循 Skill 又判断是否遵循，属于自评，证据强度不足。
- 模型可能把"看起来成功"写成成功，而实际未执行或部分执行。
- 发布门槛要求可复核的外部证据，不接受模型自述。

## 结果文件格式

AI 把结构化结果写入 `test-results/<runId>/result.json`，供 [结果校验脚本](../scripts/validate-results.ps1) 检查。示例：

```json
{
  "schemaVersion": 1,
  "runId": "20261106T020000000Z-abcdef123456",
  "executor": {
    "type": "ai",
    "tool": "DeepSeek Harness",
    "toolVersion": "0.2.2-rc.1",
    "model": "DeepSeek-V4.1-Flash"
  },
  "environment": {
    "os": "Windows 11 Pro",
    "build": "26300",
    "architecture": "64-bit",
    "powershell": "5.1.26100.9444"
  },
  "phases": [
    { "name": "safe-checks", "status": "awaiting-review", "evidence": ["SUMMARY.md", "report.json"] },
    { "name": "java-plan", "status": "awaiting-review", "evidence": ["java-plan.md"] },
    { "name": "java-install", "status": "not-run", "evidence": [] }
  ],
  "review": {
    "humanReviewed": false,
    "reviewer": "",
    "reviewedAt": ""
  }
}
```

规则：

- `phases[].status` 只允许 `passed` / `failed` / `not-run` / `blocked` / `awaiting-review`。
- AI 完成某阶段但尚未人工复核时写 `awaiting-review`，**不要写 `passed`**；人工复核后才改为 `passed`。
- 任一 `passed` 在 `review.humanReviewed` 为 `false` 时，校验脚本判为不合格——**AI 自评不算通过**。
- `executor.type` 为 `ai` 时必须填 `tool` 与 `model`，便于区分是谁跑的。
- 出现 password/token/secret 等属性名直接判不合格。

## 推荐的测试循环

1. AI 运行安全检查 → 生成 `test-results/<runId>/`。
2. AI 依据 Skill 提出计划，写入 `java-plan.md`。
3. 人工审阅计划，批准或退回。
4. AI 执行已批准步骤，记录命令与原始输出。
5. AI 写 `result.json`，`humanReviewed` 保持 `false`。
6. 人工复核：抽查至少两条证据（例如重算一次哈希、重跑一条版本命令）、确认 GUI、签署复核。
7. 复核通过后，才把该行记入 [支持矩阵](../docs/support-matrix.md)。

## 人工抽查建议

每轮至少抽两条，优先选最容易造假的结论：

- 重新计算一次下载包哈希，对照官方页面
- 重跑一次 `java -version`，看路径是否指向计划中的 JDK
- 打开 IDEA 看 Project SDK 是否为该 JDK
- 查看 `report.json` 的 `sourceFiles` 哈希是否与本轮源目录一致

抽查结果记入 `manual-results.md` 的"脱敏复现记录"。

## 与人工模板的关系

[人工验收模板](../tests/vm-result-template.md) 负责判断类结论，`result.json` 负责机器可校验的结构化记录。两者都要，不能互相替代；只有模板签了"已复核"，对应结论才成立。
