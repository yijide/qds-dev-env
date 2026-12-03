import { createWizardService } from './service.mjs';
import { COMPONENTS } from './catalog.mjs';

export const inject = ['commands', 'tools', 'fs'];
export function apply(ctx) {
  const service = createWizardService(ctx.fs);
  ctx.provide('qdsWizard', service);
  ctx.effect(() => () => service.dispose());
  ctx.commands.register({
    name: 'qds-wizard',
    description: '开发环境向导：只读检测与计划预览，不安装、不删除、不授权。',
    input: { hint: 'JSON: {"action":"catalog|detect|plan",...}' },
    handler: async ({ agent, rawInput, signal }) => {
      try {
        if (typeof rawInput !== 'string' || Buffer.byteLength(rawInput, 'utf8') > 32000) throw new Error('Request exceeds 32 KB.');
        const result = await service.run(agent.id, JSON.parse(rawInput.trim() || '{"action":"catalog"}'), signal);
        return { kind: 'success', text: JSON.stringify(result) };
      } catch (error) { return { kind: 'error', text: error.message }; }
    },
  });
  ctx.tools.register({
    name: 'qds_wizard',
    description: '开发环境向导共享只读操作：catalog 获取组件目录，detect 检查所选组件的宿主进程 PATH/HOME 元数据，plan 生成安装选择或移除预览。检测默认仅查元数据；版本探测须显式请求且宿主验证文件信任，没有信任适配器则不会执行PATH程序；不会运行安装器、删除、改变量或批准权限。plan 只使用本会话最近10分钟的检测。用户可在会话“环境向导”页集中选择；不要把计划当执行授权。',
    parameters: { type: 'object', properties: {
      action: { type: 'string', enum: ['catalog', 'detect', 'plan'] },
      components: { type: 'array', minItems: 1, maxItems: 12, uniqueItems: true, items: { type: 'string', enum: COMPONENTS.map(item => item.id) }, description: 'detect 必填，用户已选择的组件；不会扩展依赖。' },
      probeVersions: { type: 'boolean', description: '默认false。即使true仍需宿主内部可信文件验证器，不接受客户端的信任声明。' },
      draft: { type: 'object', additionalProperties: true, description: 'plan 必填：directions、components[{id,action,version,installPath,instancePath,scope:"user"}]、cachePath、projectPath、allowApprovedMirrors(false默认)。reuse/remove 必须精确 instancePath；remove 仅预览。' },
    }, required: ['action'], additionalProperties: false },
    output: { schema: { type: 'object', additionalProperties: true }, render: (_args, value) => [{ type: 'text', text: JSON.stringify(value, null, 2) }] },
    execute: async (args, exec) => service.run(exec.agent?.id, args, exec.signal),
  });
}
