import path from 'node:path';
import { execFile as nativeExecFile } from 'node:child_process';
import { COMPONENTS } from './catalog.mjs';
import { bounded, deadlineScope, timeoutValue } from './async-control.mjs';

export const EXECUTABLES = Object.freeze(Object.fromEntries(COMPONENTS.map(item => [item.id, item.exeHints.map(hint => hint[0])])));

// 服务端产品（Nacos / RocketMQ / Kafka …）声明 probe:'none'：只按文件名判断是否存在。
// 它们的 bin 目录里全是 startup.cmd / zkServer.cmd 这类会真正把服务跑起来的脚本，
// 执行它们就不再是“只读检测”。
const NOT_PROBED = Object.freeze(Object.fromEntries(COMPONENTS.map(item => [item.id, item.probe === 'none'])));
// 发行包里没有稳定文件名的产品（jar 带版本号、或只有构建产物）：不做存在性判断，直接报未确认，
// 而不是谎报「未安装」。
const UNANCHORED = Object.freeze(new Set(COMPONENTS.filter(item => item.unanchored).map(item => item.id)));

// Only these fixed, read-only inquiries are run. Arguments come from the catalog and are passed as an
// array with shell:false, so a path containing spaces or quotes can never become shell syntax.
const VERSION_ARGS = Object.freeze(Object.fromEntries(
  COMPONENTS.filter(item => item.probe !== 'none').flatMap(item => item.exeHints).map(([name, ...args]) => [path.win32.basename(name).toLowerCase(), args]),
));

// 供测试断言：只有这些可执行文件名会被真正执行，服务端组件永远不在此列。
export const PROBED_BASENAMES = Object.freeze(Object.keys(VERSION_ARGS));

const homes = { java: 'JAVA_HOME', maven: 'MAVEN_HOME', go: 'GOROOT' };
const win = path.win32;
const localAbsolute = value => typeof value === 'string' && /^[A-Za-z]:[\\/]/.test(value) && !/[\x00-\x1f%*?"<>|]/.test(value) && !value.slice(2).includes(':');

// .cmd/.bat wrappers would need cmd.exe; they are reported as not probed instead of being executed.

function parseVersion(output) {
  const text = String(output || '');
  const patterns = [
    /(?:openjdk|java)\s+version\s+"?(\d+[^\s"]*)/i,
    /version\s+"?(\d+\.\d+[^\s"]*)/i,
    /(?:^|\s)v?(\d+\.\d+\.\d+[^\s]*)/,
  ];
  for (const pattern of patterns) {
    const match = text.match(pattern);
    if (match) return match[1];
  }
  const loose = text.match(/\b(\d+\.\d+(?:\.\d+)?)\b/);
  return loose ? loose[1] : null;
}

export function probe(file, timeoutMs = 4000, options = {}) {
  const execFile = options.execFile ?? nativeExecFile;
  const args = VERSION_ARGS[path.win32.basename(file).toLowerCase()];
  if (!args || /\.(cmd|bat)$/i.test(file)) return Promise.resolve({ version: null, status: 'not-probed', command: null, probeAttempted: false, processStarted: false, exitStatus: null, versionParsed: false });
  const command = path.win32.basename(file) + ' ' + args.join(' ');
  return new Promise(resolve => {
    let settled = false, started = false;
    const done = value => { if (!settled) { settled = true; resolve({ command, probeAttempted: true, processStarted: started, ...value }); } };
    try {
      const child = execFile(file, args, { timeout: timeoutMs, windowsHide: true, shell: false, maxBuffer: 65536, signal: options.signal }, (error, stdout, stderr) => {
        const version = parseVersion(String(stdout || '') + '\n' + String(stderr || ''));
        const status = error?.name === 'AbortError' ? 'cancelled' : error?.killed ? 'timeout' : error ? (started ? 'nonzero-exit' : 'failed-to-start') : version ? 'executed' : 'unparsed';
        done({ version, versionParsed: !!version, exitStatus: error ? (typeof error.code === 'number' ? error.code : null) : 0, status, errorCode: error?.code ?? null });
      });
      child.once('spawn', () => { started = true; });
      child.once('error', error => done({ version: null, versionParsed: false, exitStatus: null, status: error.name === 'AbortError' ? 'cancelled' : 'failed-to-start', errorCode: error.code ?? null }));
    } catch (error) { done({ version: null, versionParsed: false, exitStatus: null, status: 'failed-to-start', errorCode: error.code ?? null }); }
  });
}

export async function detectSelected(ids, fs, options = {}) {
  const scope = deadlineScope(options.signal, timeoutValue(options.totalTimeoutMs, 15000));
  try { return await bounded(() => collectSelected(ids, fs, { ...options, signal: scope.signal }), scope.signal); }
  finally { scope.dispose(); }
}
async function collectSelected(ids, fs, options = {}) {
  if (!Array.isArray(ids) || ids.length < 1 || ids.length > 12 || new Set(ids).size !== ids.length || ids.some(id => typeof id !== 'string' || !Object.hasOwn(EXECUTABLES, id))) throw new Error('Select 1-12 supported components.');
  const selected = [...new Set(ids)];
  const env = options.env ?? process.env;
  const platform = options.platform ?? process.platform;
  const signal = options.signal;
  const now = options.now ?? Date.now;
  const probeFn = options.probe ?? probe;
  const deadline = now() + 15000;
  const source = 'host-process-PATH-and-selected-HOME-metadata';
  const warnings = ['仅检测运行 Harness 的这台电脑，不是另一台测试机。', '默认只查询文件元数据，不运行 PATH 程序；版本查询须用户明确请求且宿主逐文件验证信任。只读参数不能证明未知程序安全。', '服务端类组件（Nacos、RocketMQ 等）只按文件名判断存在性，不执行其启动脚本，因此通常拿不到版本号。', '不查卸载注册表、不遍历磁盘。未发现不等于未安装；用户/系统归属和目录所有权尚未核实。'];
  if (platform !== 'win32') return { collectedAt: new Date().toISOString(), source, warnings: [...warnings, '此检测器只支持 Windows。'], inventory: selected.map(id => ({ id, status: 'unknown', instances: [] })) };
  const pathValue = env.Path ?? env.PATH ?? '';
  const paths = [...new Set(pathValue.split(';').map(s => s.trim().replace(/^"(.*)"$/, '$1')).filter(localAbsolute))];
  if (paths.length > 96) warnings.push('PATH 超过 96 项，仅检查前 96 项；结果不完整。');
  const cache = new Map();
  const check = async absolute => {
    if (signal?.aborted) throw new Error('Detection cancelled.');
    if (now() > deadline) throw new Error('Detection time budget exceeded.');
    if (!localAbsolute(absolute)) return undefined;
    const normalized = win.normalize(absolute);
    const segments = normalized.slice(3).split('\\').filter(Boolean);
    let cursor = normalized.slice(0, 3);
    for (let i = 0; i < segments.length; i++) {
      cursor = win.join(cursor, segments[i]);
      if (!cache.has(cursor.toLowerCase())) {
        const mapped = fs.processPathFromHostPath(cursor);
        if (!mapped) throw new Error('Filesystem cannot map this Host path.');
        const callScope = deadlineScope(signal, timeoutValue(options.metadataTimeoutMs, 1500));
        try { cache.set(cursor.toLowerCase(), await bounded(() => fs.lstat(mapped, {}, callScope.signal), callScope.signal)); }
        finally { callScope.dispose(); }
      }
      const info = cache.get(cursor.toLowerCase());
      if (!info) return undefined;
      if (info.type === 'symlink' || info.type === 'other') throw new Error('Link or unsupported file type skipped.');
      if (i < segments.length - 1 && info.type !== 'directory') return undefined;
      if (i === segments.length - 1) return info;
    }
    return undefined;
  };
  const inventory = [];
  for (const id of selected) {
    if (UNANCHORED.has(id)) {
      inventory.push({ id, status: 'unknown', instances: [], incomplete: false, skipped: 0, skippedReasons: [], versionStatus: 'not-checked', scope: 'unknown', detectionNote: '该产品没有稳定可识别的文件名，未做存在性判断；请按安装目录自行确认。' });
      continue;
    }
    const dirs = paths.slice(0, 96);
    if (homes[id] && localAbsolute(env[homes[id]])) dirs.push(win.join(env[homes[id]], 'bin'));
    const instances = [];
    let incomplete = paths.length > 96 || dirs.length === 0;
    let skipped = 0;
    const skippedReasons = [];
    for (const dir of [...new Set(dirs)]) {
      for (const name of EXECUTABLES[id]) {
        try {
          const exePath = win.join(dir, name);
          const stat = await check(exePath);
          if (!stat || stat.type !== 'file') continue;
          const root = ['bin', 'cmd'].includes(win.basename(dir).toLowerCase()) ? win.dirname(dir) : dir;
          let instance = instances.find(item => item.path.toLowerCase() === root.toLowerCase());
          if (!instance) {
            instance = { path: root, exePath, version: null, scope: 'unknown', environment: [], pathEntries: paths.filter(p => win.normalize(p).toLowerCase() === win.normalize(dir).toLowerCase()), evidence: 'metadata-only; installation root inferred, ownership unverified', executables: [] };
            instances.push(instance);
          }
          if (instance.executables.some(entry => entry.path.toLowerCase() === exePath.toLowerCase())) continue;
          const executable = { path: exePath, bytes: stat.size ?? null, executed: false, probeAttempted: false, processStarted: false, exitStatus: null, versionParsed: false, version: null };
          instance.executables.push(executable);
          if (NOT_PROBED[id]) {
            instance.versionStatus = 'not-probed (server product: no safe version command)';
          } else {
            let trust = null;
            if (options.probeVersions === true && typeof options.trustExecutable === 'function') {
              trust = await bounded(() => options.trustExecutable(exePath, { size: stat.size ?? null, componentId: id, signal }), signal);
              // Re-read after async trust validation; an identity/hash verifier must also revalidate at actual execution.
              const mapped = fs.processPathFromHostPath(exePath);
              const current = await bounded(() => fs.lstat(mapped, {}, signal), signal);
              if (!current || current.type !== 'file' || current.size !== stat.size) trust = null;
            }
            executable.trustVerified = trust?.trusted === true && typeof trust.basis === 'string' && trust.basis.length > 0;
            executable.trustBasis = executable.trustVerified ? trust.basis : null;
            if (!executable.trustVerified) { executable.status = 'metadata-only'; instance.versionStatus = 'not-probed (trust or explicit request missing)'; continue; }
            const probed = await bounded(() => probeFn(exePath, Math.min(4000, Math.max(1, deadline - now())), { signal }), signal);
            if (signal?.aborted) throw new Error('Detection cancelled.');
            executable.probeAttempted = probed.probeAttempted ?? probed.status !== 'not-probed';
            executable.processStarted = probed.processStarted ?? ['executed', 'unparsed', 'timeout', 'nonzero-exit'].includes(probed.status);
            executable.executed = executable.processStarted;
            executable.exitStatus = probed.exitStatus ?? (probed.status === 'executed' || probed.status === 'unparsed' ? 0 : null);
            executable.versionParsed = !!probed.version; executable.version = probed.version ?? null; executable.status = probed.status;
            if (probed.version && executable.exitStatus === 0 && !instance.version) {
              instance.version = probed.version; instance.versionSource = 'executed'; instance.versionCommand = probed.command;
            } else if (!instance.version) { instance.versionStatus = probed.status || 'not-probed'; instance.versionCommand = probed.command; }
          }
        } catch (error) {
          if (signal?.aborted) throw error;
          incomplete = true;
          skipped++;
          if (skippedReasons.length < 8) {
            const reason = /link|unsupported/i.test(error.message) ? '链接或不支持的类型'
              : /map/i.test(error.message) ? '无法映射路径'
              : '无法读取（权限或其他错误）';
            skippedReasons.push(reason + ': ' + dir);
          }
          if (now() > deadline) break;
        }
      }
      if (now() > deadline) break;
    }
    for (const instance of instances) {
      const versions = new Set(instance.executables.filter(e => e.exitStatus === 0 && e.version).map(e => e.version));
      if (versions.size > 1) { instance.version = null; instance.versionStatus = 'conflict'; instance.versionSource = null; instance.developmentReady = false; }
    }
    if (id === 'java') for (const instance of instances) {
      const runtime = instance.executables.find(e => win.basename(e.path).toLowerCase() === 'java.exe');
      const compiler = instance.executables.find(e => win.basename(e.path).toLowerCase() === 'javac.exe');
      instance.capabilities = { runtimePresent: !!runtime, compilerPresent: !!compiler, runtimeVersion: runtime?.version ?? null, compilerVersion: compiler?.version ?? null };
      instance.developmentReady = !!runtime?.version && !!compiler?.version && runtime.exitStatus === 0 && compiler.exitStatus === 0 && runtime.version === compiler.version;
      if (!instance.developmentReady) instance.developmentNote = '未验证完整 JDK：需要 java/javac 都可用、版本一致，实际安装后仍需最小编译运行验收。';
    }
    const probedAny = instances.some(item => item.version);
    const versionStatus = probedAny ? 'checked' : (instances.some(item => item.versionStatus) ? 'partial' : 'not-checked');
    inventory.push({ id, status: instances.length ? 'found' : incomplete ? 'unknown' : 'not-found', instances, incomplete, skipped, skippedReasons, versionStatus, scope: 'unknown' });
  }
  const referencedDrives = [...new Set(paths.map(item => item.slice(0, 1).toUpperCase()).filter(letter => /^[A-Z]$/.test(letter)))];
  return { collectedAt: new Date().toISOString(), source, warnings, referencedDrives, inventory };
}
