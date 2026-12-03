import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { pathToFileURL } from 'node:url';
import path from 'node:path';
import { CATALOG } from './core.mjs';
import { createWizardService } from './service.mjs';
import { apply, inject } from './index.js';

// Deliberately uses only published runtime files. No host configuration, subprocess or disk writes.
export async function smokeInstalledPackage() {
  const results = [];
  async function check(name, fn) { await fn(); results.push({ name, passed: true }); }
  const pkg = JSON.parse(readFileSync(new URL('./package.json', import.meta.url), 'utf8'));
  let metadataReads = 0;
  const fsFixture = {
    processPathFromHostPath: p => p,
    lstat: async p => { metadataReads++; return /^[a-z]:\\$/i.test(p) ? { type: 'directory' } : undefined; },
  };
  const service = createWizardService(fsFixture, { env: { PATH: '', LOCALAPPDATA: 'C:\\Users\\Fixture\\AppData\\Local' } });
  let disposePlugin;
  try {
    const catalog = await service.run('artifact', { action: 'catalog' });
    await check('catalog/version and 45 unique runtime components', () => {
      assert.equal(catalog.version, pkg.version);
      assert.equal(catalog.catalog.components.length, 45);
      assert.equal(new Set(CATALOG.components.map(c => c.id)).size, 45);
    });
    await check('45 isolated metadata detections and install plans, no execution', async () => {
      for (const component of CATALOG.components) {
        await service.run('artifact', { action: 'detect', components: [component.id] });
        const plan = await service.run('artifact', { action: 'plan', draft: {
          cachePath: catalog.catalog.defaults.cachePath,
          components: [{ id: component.id, action: 'install', ...catalog.catalog.defaults.components[component.id] }],
        } });
        assert.equal(plan.valid, true);
        assert.equal(plan.executionAvailable, false);
      }
      assert(metadataReads > 0);
    });
    await check('runtime rejects an execution action', async () => {
      await assert.rejects(service.run('artifact', { action: 'execute' }));
    });
    let command, tool, provided;
    apply({ fs: fsFixture,
      provide: (name, value) => { assert.equal(name, 'qdsWizard'); provided = value; },
      effect: fn => { disposePlugin = fn(); },
      commands: { register: value => { command = value; } },
      tools: { register: value => { tool = value; } },
    });
    await check('published server entry registers real command/tool with simulated host', () => {
      assert.deepEqual(inject, ['commands', 'tools', 'fs']);
      assert.equal(command.name, 'qds-wizard');
      assert.equal(tool.name, 'qds_wizard');
      assert.equal(tool.parameters.properties.components.items.enum.length, 45);
      assert.equal(typeof provided.dispose, 'function');
    });
    await check('registered command returns catalog', async () => {
      const response = await command.handler({ agent: { id: 'command' }, rawInput: '{"action":"catalog"}' });
      assert.equal(response.kind, 'success');
      assert.equal(JSON.parse(response.text).version, pkg.version);
    });
    await check('registered command rejects oversized UTF8 request', async () => {
      const response = await command.handler({ agent: { id: 'command' }, rawInput: '中'.repeat(11000) });
      assert.equal(response.kind, 'error');
      assert.match(response.text, /32 KB/);
    });
    await check('registered tool returns catalog', async () => {
      const response = await tool.execute({ action: 'catalog' }, { agent: { id: 'tool' } });
      assert.equal(response.catalog.components.length, 45);
    });
    await check('tool rejects execution and malformed detection flag', async () => {
      await assert.rejects(tool.execute({ action: 'install' }, { agent: { id: 'tool' } }));
      await assert.rejects(tool.execute({ action: 'detect', components: ['node'], probeVersions: 'yes' }, { agent: { id: 'tool' } }));
    });
    await check('plugin disposal callback is available', () => { assert.equal(typeof disposePlugin, 'function'); });
    return { packageSmokePassed: true, version: pkg.version, total: results.length, results,
      components: 45, plans: 45, executionAvailable: false, realHostVerified: false, browserUiVerified: false,
      scope: 'Published runtime modules and simulated host API only. No software install/remove or host configuration changes.' };
  } finally { service.dispose(); disposePlugin?.(); }
}
if (process.argv[1] && import.meta.url === pathToFileURL(path.resolve(process.argv[1])).href) {
  try { console.log(JSON.stringify(await smokeInstalledPackage(), null, 2)); }
  catch (error) { console.error(JSON.stringify({ packageSmokePassed: false, error: error.message })); process.exitCode = 1; }
}
