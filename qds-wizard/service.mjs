import path from 'node:path';
import { CATALOG, buildPlan, validateWindowsPath } from './core.mjs';
import { detectSelected } from './detect.mjs';
import { bounded, deadlineScope, timeoutValue } from './async-control.mjs';

async function verifyDrives(fs, values, signal) {
  if (!fs || typeof fs.processPathFromHostPath !== 'function' || typeof fs.lstat !== 'function') return null;
  const letters = [...new Set(values.map(value => /^([A-Za-z]):[\\/]/.exec(value || '')?.[1]).filter(Boolean).map(letter => letter.toUpperCase()))];
  const present = []; let reliable = true;
  for (const letter of letters) {
    if (signal.aborted) throw signal.reason;
    try {
      const mapped = fs.processPathFromHostPath(letter + ':\\');
      if (!mapped) { reliable = false; continue; }
      const info = await bounded(() => fs.lstat(mapped, {}, signal), signal);
      if (info?.type === 'directory') present.push(letter); else if (info) reliable = false;
    } catch (error) { if (signal.aborted) throw error; reliable = false; }
  }
  return reliable ? present : null;
}
export function suggestedDefaults(env = process.env) {
  const local = env.LOCALAPPDATA || (env.USERPROFILE ? path.win32.join(env.USERPROFILE, 'AppData', 'Local') : '');
  if (!validateWindowsPath(local).valid) return { available: false, warning: '无法验证宿主用户目录；请填写真实目录，不猜盘符。', components: {} };
  const root = path.win32.join(local, 'QDS');
  return { available: true, createsDirectories: false, pathsAreSuggestions: true, cachePath: path.win32.join(root, 'Cache'), components: Object.fromEntries(CATALOG.components.map(item => [item.id, { version: ['java', 'node', 'dotnet'].includes(item.id) ? 'lts' : 'stable', installPath: path.win32.join(root, 'Tools', item.id), requiresOfficialCheck: true }])) };
}
export function createWizardService(fs, options = {}) {
  const sessions = new Map(), active = new Set(); let disposed = false, detections = 0;
  const now = options.now ?? Date.now, detect = options.detect ?? detectSelected;
  const lifetime = 10 * 60 * 1000, operationTimeout = timeoutValue(options.operationTimeoutMs, 30000);
  const validSnapshot = (sessionId, state, snapshot, signal) => {
    if (disposed || signal?.aborted) throw new Error('Planning cancelled or service disposed.');
    if (sessions.get(sessionId) !== state || state.snapshot !== snapshot) throw new Error('Detection changed. Detect the selected items again.');
    if (!snapshot || now() - snapshot.time > lifetime || now() < snapshot.time) throw new Error('Detection is missing or older than 10 minutes. Detect the selected items again.');
  };
  const clone = value => structuredClone(value);
  return {
    dispose() { disposed = true; for (const scope of active) scope.abort(new Error('Operation cancelled or service disposed.')); sessions.clear(); },
    async run(sessionId, request, signal) {
      if (disposed || signal?.aborted) throw new Error('Operation cancelled or service disposed.');
      if (typeof sessionId !== 'string' || !sessionId || sessionId.length > 256) throw new Error('An active session is required.');
      if (!request || typeof request !== 'object' || Array.isArray(request)) throw new Error('Expected an operation object.');
      if (Buffer.byteLength(JSON.stringify(request), 'utf8') > 32000) throw new Error('Request exceeds 32 KB.');
      if ('probeVersions' in request && typeof request.probeVersions !== 'boolean') throw new Error('probeVersions must be a boolean.');
      if (request.action === 'catalog') return { catalog: { ...clone(CATALOG), maxSelection: 12, defaults: suggestedDefaults(options.env ?? process.env) }, version: '0.3.0-alpha.7', readOnly: true, metadataOnlyByDefault: true, trustedVersionProbeAvailable: typeof options.trustExecutable === 'function', executionAvailable: false };
      if (!['detect', 'plan'].includes(request.action)) throw new Error('Unsupported operation. Only catalog, detect and plan are available. No install, delete or authorize operation exists.');
      const scope = deadlineScope(signal, operationTimeout); active.add(scope);
      try {
        if (request.action === 'detect') {
          // Invalid selections still invalidate an old snapshot; do not preserve stale authority.
          const previous = sessions.get(sessionId); previous?.controller?.abort(new Error('Detection superseded.'));
          const state = { snapshot: null, controller: scope }; sessions.set(sessionId, state);
          if (sessions.size > 128) { const oldest = sessions.keys().next().value; sessions.get(oldest)?.controller?.abort(new Error('Session evicted.')); sessions.delete(oldest); }
          if (detections >= 4) throw new Error('Detection busy: at most 4 concurrent detections. Retry later.');
          detections++;
          try {
            const result = await bounded(() => detect(request.components, fs, { signal: scope.signal, env: options.env, probeVersions: request.probeVersions === true, trustExecutable: options.trustExecutable }), scope.signal);
            if (disposed || signal?.aborted) throw new Error('Detection cancelled or service disposed.');
            if (sessions.get(sessionId) !== state) return { superseded: true, usableForPlanning: false, inventory: [] };
            // Keep detached server evidence, never an object shared with an adapter or caller.
            state.snapshot = { result: clone(result), time: now() };
            return { ...clone(result), usableForPlanning: true, expiresAt: new Date(state.snapshot.time + lifetime).toISOString() };
          } catch (error) { if (!disposed && !signal?.aborted && sessions.get(sessionId) !== state) return { superseded: true, usableForPlanning: false, inventory: [] }; throw error; }
          finally { detections--; }
        }
        const state = sessions.get(sessionId), snapshot = state?.snapshot;
        if (!snapshot) throw new Error('Detection is missing or older than 10 minutes. Detect the selected items again.');
        validSnapshot(sessionId, state, snapshot, scope.signal);
        const selected = request.draft?.components;
        if (!Array.isArray(selected)) throw new Error('A component selection is required.');
        if (selected.some(row => !row || typeof row !== 'object' || row.action !== 'skip' && !snapshot.result.inventory.some(item => item.id === row.id))) throw new Error('Selection changed. Detect the selected items again.');
        const paths = [];
        for (const row of selected) for (const field of ['installPath', 'cachePath', 'projectPath']) if (typeof row?.[field] === 'string') paths.push(row[field]);
        for (const field of ['cachePath', 'projectPath']) if (typeof request.draft?.[field] === 'string') paths.push(request.draft[field]);
        const drives = await verifyDrives(fs, paths, scope.signal);
        validSnapshot(sessionId, state, snapshot, scope.signal);
        const plan = buildPlan(request.draft, snapshot.result.inventory, { drives });
        return { ...plan, policy: { ...plan.policy, noDetectionPerformed: false }, collectedAt: snapshot.result.collectedAt, detectionSource: snapshot.result.source, detectionWarnings: snapshot.result.warnings, drivesChecked: drives, expiresAt: new Date(snapshot.time + lifetime).toISOString(), executionAvailable: false };
      } finally { scope.dispose(); active.delete(scope); }
    },
  };
}
