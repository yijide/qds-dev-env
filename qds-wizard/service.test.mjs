import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { detectSelected } from './detect.mjs';
import { createWizardService } from './service.mjs';
import { apply } from './index.js';
import { versionSatisfies, buildPlan, compareVersions } from './core.mjs';

test('version order is compared numerically, not as strings', () => {
  assert.equal(compareVersions('21.7.1', '17'), 1);
  assert.equal(compareVersions('21.7.1', '21.10'), -1);
  assert.equal(compareVersions('21.7', '21.7.0'), 0);
  assert.equal(compareVersions('lts', '21'), null);
});
test('installing below the detected version is warned as a downgrade', () => {
  const inventory = [{ id: 'node', status: 'found', instances: [{ path: 'D:\\node js\\', version: '21.7.1', scope: 'unknown' }] }];
  const plan = buildPlan({ components: [{ id: 'node', action: 'install', version: '17', installPath: 'C:\\a', cachePath: 'D:\\a' }] }, inventory);
  assert.ok(plan.warnings.some(warning => warning.code === 'VERSION_DOWNGRADE'));
  const upgrade = buildPlan({ components: [{ id: 'node', action: 'install', version: '22', installPath: 'C:\\a', cachePath: 'D:\\a' }] }, inventory);
  assert.equal(upgrade.warnings.some(warning => warning.code === 'VERSION_DOWNGRADE'), false);
});

test('major-only targets are satisfied by any build of that major', () => {
  assert.equal(versionSatisfies('21', '21.7.1'), true);
  assert.equal(versionSatisfies('21.7', '21.7.1'), true);
  assert.equal(versionSatisfies('21', '17.0.12'), false);
  assert.equal(versionSatisfies('21.7', '21.6.9'), false);
  assert.equal(versionSatisfies('lts', '21.7.1'), null);
  assert.equal(versionSatisfies('21', null), null);
});
test('installing an already satisfied version is refused, not silently duplicated', () => {
  const inventory = [{ id: 'node', status: 'found', instances: [{ path: 'D:\\node js\\', version: '21.7.1', scope: 'unknown' }] }];
  const plan = buildPlan({ components: [{ id: 'node', action: 'install', version: '21', installPath: 'E:\\d', cachePath: 'E:\\c' }] }, inventory);
  assert.equal(plan.valid, false);
  assert.ok(plan.errors.some(error => error.code === 'ALREADY_SATISFIED'));
  const ok = buildPlan({ components: [{ id: 'node', action: 'install', version: '22', installPath: 'E:\\d', cachePath: 'E:\\c' }] }, inventory);
  assert.equal(ok.valid, true);
});
test('a path on a drive detection could not confirm is refused', () => {
  const inventory = [{ id: 'node', status: 'found', instances: [{ path: 'D:\\node js\\', version: '21.7.1', scope: 'unknown' }] }];
  const draft = { components: [{ id: 'node', action: 'install', version: '22', installPath: 'W:\\k', cachePath: 'W:\\c' }] };
  const plan = buildPlan(draft, inventory, { drives: ['C', 'D', 'E'] });
  assert.equal(plan.valid, false);
  assert.ok(plan.errors.some(error => error.code === 'DRIVE_NOT_FOUND'));
  const unverified = buildPlan(draft, inventory, { drives: null });
  assert.equal(unverified.errors.some(error => error.code === 'DRIVE_NOT_FOUND'), false);
});
test('incomplete detection is surfaced instead of hidden', () => {
  const inventory = [{ id: 'node', status: 'found', incomplete: true, skipped: 2, skippedReasons: ['链接或不支持的类型: E:\\x'], instances: [{ path: 'D:\\node js\\', version: '21.7.1', scope: 'unknown' }] }];
  const plan = buildPlan({ components: [{ id: 'node', action: 'install', version: '22', installPath: 'E:\\d', cachePath: 'E:\\c' }] }, inventory);
  assert.ok(plan.warnings.some(warning => warning.code === 'DETECTION_INCOMPLETE'));
  assert.deepEqual(plan.inventory[0].skippedReasons, ['链接或不支持的类型: E:\\x']);
});
test('service refuses a plan whose install drive does not exist on this host', async () => {
  const detection = { collectedAt: 't', source: 's', warnings: [], inventory: [{ id: 'node', status: 'not-found', instances: [] }] };
  const fs = { processPathFromHostPath: p => p, async lstat(p) { return p.toUpperCase().startsWith('W:') ? undefined : { type: 'directory' }; } };
  const service = createWizardService(fs, { detect: async () => detection });
  await service.run('S', { action: 'detect', components: ['node'] });
  const plan = await service.run('S', { action: 'plan', draft: { cachePath: 'E:\\c', components: [{ id: 'node', action: 'install', version: '22', installPath: 'W:\\k' }] } });
  assert.equal(plan.valid, false);
  assert.ok(plan.errors.some(error => error.code === 'DRIVE_NOT_FOUND'));
});

function fakeFs(files = {}, visits = []) { return {
  processPathFromHostPath: p => p,
  async lstat(p) { visits.push(p); if (files[p]) return files[p]; if (!/\.[a-z]+$/i.test(p)) return { type: 'directory' }; return undefined; },
}; }
const env = { Path: 'E:\\Tools\\node;E:\\Tools\\java\\bin;E:\\Links', JAVA_HOME: 'E:\\Tools\\java' };
const files = { 'E:\\Tools\\node\\node.exe': { type: 'file', size: 100 }, 'E:\\Tools\\java\\bin\\java.exe': { type: 'file', size: 200 }, 'E:\\Links': { type: 'symlink' } };

test('detection is selection-bounded, metadata-only, and does not invent versions', async () => {
  const visits = [];
  const result = await detectSelected(['node'], fakeFs(files, visits), { env, platform: 'win32' });
  assert.equal(result.inventory.length, 1);
  assert.equal(result.inventory[0].status, 'found');
  assert.equal(result.inventory[0].instances[0].version, null);
  assert.equal(result.inventory[0].instances[0].scope, 'unknown');
  assert.equal(result.inventory[0].instances[0].executables[0].executed, false);
  assert.equal(visits.some(p => p.endsWith('java.exe')), false);
  assert.equal(visits.some(p => p === 'E:\\Links\\node.exe'), false);
});
test('no selection does not probe paths', async () => {
  const visits = []; await assert.rejects(detectSelected([], fakeFs({}, visits), { env, platform: 'win32' }), /1-12/); assert.deepEqual(visits, []);
});
test('unexpected component is rejected', async () => { await assert.rejects(detectSelected(['../../evil'], fakeFs(), { env, platform: 'win32' })); });
test('missing, blocked and unsupported are distinct', async () => {
  const clean = await detectSelected(['node'], fakeFs(), { env: { Path: 'E:\\Tools' }, platform: 'win32' });
  assert.equal(clean.inventory[0].status, 'not-found');
  const blocked = await detectSelected(['node'], { ...fakeFs(), lstat: async () => { throw new Error('access denied'); } }, { env, platform: 'win32' });
  assert.equal(blocked.inventory[0].status, 'unknown');
  const other = await detectSelected(['node'], fakeFs(), { env, platform: 'linux' });
  assert.equal(other.inventory[0].status, 'unknown');
});
test('absolute path allowlist rejects UNC and device paths', async () => {
  const visits = [];
  await detectSelected(['node'], fakeFs({}, visits), { env: { Path: '\\\\server\\share;\\\\?\\C:\\Tools;relative;C:relative' }, platform: 'win32' });
  assert.deepEqual(visits, []);
});
test('abort is propagated', async () => {
  const controller = new AbortController(); controller.abort();
  await assert.rejects(detectSelected(['node'], fakeFs(), { env, platform: 'win32', signal: controller.signal }), /cancelled/);
});
test('version probing is fixed-argument, shell-free and read-only', async () => {
  const source = await readFile(new URL('./detect.mjs', import.meta.url), 'utf8');
  // The only process entry point must be execFile with shell:false and an allowlisted argument map.
  assert.match(source, /execFile\(file, args,/);
  assert.match(source, /shell: false/);
  assert.doesNotMatch(source, /shell:\s*true|execSync|spawnSync|\.spawn\(/);
  assert.doesNotMatch(source, /writeFile|mkdir|rm\(|unlink/);
  assert.match(source, /const VERSION_ARGS = Object\.freeze/);
});
test('a probed version reaches the instance and marks execution', async () => {
  const visits = [];
  const probeStub = async file => ({ version: '21.0.5', status: 'executed', command: 'java.exe -version' });
  const detected = await detectSelected(['java'], fakeFs(files, visits), { env, platform: 'win32', probeVersions: true, trustExecutable: async () => ({ trusted: true, basis: 'isolated-test-fixture' }), probe: probeStub });
  const instance = detected.inventory[0].instances[0];
  assert.equal(instance.version, '21.0.5');
  assert.equal(instance.versionSource, 'executed');
  assert.equal(detected.inventory[0].versionStatus, 'checked');
  assert.equal(instance.executables[0].executed, true);
});

const result = { collectedAt: 'test', source: 'fixture', warnings: [], inventory: [{ id: 'node', status: 'not-found', instances: [] }] };
const draft = { directions: ['Web'], cachePath: 'E:\\Downloads', components: [{ id: 'node', action: 'install', version: 'lts', installPath: 'E:\\DevTools\\node' }] };
test('service requires scoped fresh detection and rejects newly selected components', async () => {
  let now = 0; const service = createWizardService({}, { detect: async () => result, now: () => now });
  await assert.rejects(service.run('A', { action: 'plan', draft }), /missing/);
  await service.run('A', { action: 'detect', components: ['node'] });
  const plan = await service.run('A', { action: 'plan', draft }); assert.equal(plan.valid, true); assert.equal(plan.executable, false);
  await assert.rejects(service.run('B', { action: 'plan', draft }), /missing/);
  await assert.rejects(service.run('A', { action: 'plan', draft: { ...draft, components: [{ id: 'java', action: 'install' }] } }), /Selection changed/);
  now = 600001; await assert.rejects(service.run('A', { action: 'plan', draft }), /older/);
});
test('client cannot supply fabricated inventory or execute / authorize', async () => {
  const service = createWizardService({}, { detect: async () => result });
  for (const action of ['install', 'delete', 'confirm', 'authorize', 'execute']) await assert.rejects(service.run('A', { action }), /Unsupported/);
  await assert.rejects(service.run('', { action: 'catalog' }), /session/);
  await assert.rejects(service.run('A', { action: 'plan', draft, inventory: result.inventory }), /missing/);
});
test('failed redetection invalidates earlier snapshot', async () => {
  let fail = false;
  const service = createWizardService({}, { detect: async () => { if (fail) throw new Error('fail'); return result; } });
  await service.run('A', { action: 'detect', components: ['node'] }); fail = true;
  await assert.rejects(service.run('A', { action: 'detect', components: ['node'] }));
  await assert.rejects(service.run('A', { action: 'plan', draft }), /missing/);
});
test('plugin tool and UI command share the same operation and errors', async () => {
  let command, tool, service, dispose;
  apply({ fs: fakeFs(), provide: (name, value) => { assert.equal(name, 'qdsWizard'); service = value; }, effect: fn => { dispose = fn(); }, commands: { register: def => { command = def; } }, tools: { register: def => { tool = def; } } });
  const agent = { id: 'A' };
  const ui = await command.handler({ agent, rawInput: ' {"action":"catalog"}' });
  const model = await tool.execute({ action: 'catalog' }, { agent });
  assert.deepEqual(JSON.parse(ui.text), model);
  assert.equal((await command.handler({ agent, rawInput: '{"action":"delete"}' })).kind, 'error');
  await assert.rejects(tool.execute({ action: 'delete' }, { agent }), /Unsupported/);
  assert.equal((await command.handler({ agent, rawInput: '{broken' })).kind, 'error');
  dispose(); assert.ok(service);
});
test('locale keys match and UI cannot grant permissions', async () => {
  const { zh, en } = await import('./ui-text.mjs');
  assert.deepEqual(Object.keys(zh).sort(), Object.keys(en).sort());
  const source = await readFile(new URL('./client-source.js', import.meta.url), 'utf8');
  assert.doesNotMatch(source, /remote\.approval|remote\.permission|dangerouslySetInnerHTML|document\.body|<iframe|@deepseek-ai\/dsh-client-ui-primitives/);
  assert.match(source, /setConfirmed\(false\)/);
  assert.match(source, /generation\.current === epoch/);
});
