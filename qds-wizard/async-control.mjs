/** Bound host calls even when the adapter ignores AbortSignal. Does not grant execution permission. */
export function deadlineScope(parent, milliseconds = 30000) {
  const controller = new AbortController();
  const cancel = () => controller.abort(new Error('Operation cancelled.', { cause: parent?.reason }));
  if (parent?.aborted) cancel(); else parent?.addEventListener('abort', cancel, { once: true });
  const timer = setTimeout(() => controller.abort(new Error('Operation time budget exceeded.')), milliseconds);
  return { signal: controller.signal, abort: reason => controller.abort(reason ?? new Error('Operation cancelled.')),
    dispose() { clearTimeout(timer); parent?.removeEventListener('abort', cancel); } };
}
export function bounded(task, signal) {
  return new Promise((resolve, reject) => {
    let settled = false;
    const cleanup = () => signal?.removeEventListener('abort', cancel);
    const finish = (fn, value) => { if (settled) return; settled = true; cleanup(); fn(value); };
    const cancel = () => finish(reject, signal.reason instanceof Error ? signal.reason : new Error('Operation cancelled.'));
    if (signal?.aborted) { cancel(); return; }
    signal?.addEventListener('abort', cancel, { once: true });
    Promise.resolve().then(() => { if (signal?.aborted) throw signal.reason; return task(); })
      .then(value => finish(resolve, value), error => finish(reject, error));
  });
}
export function timeoutValue(value, fallback, maximum = fallback) {
  return Number.isFinite(value) && value > 0 ? Math.min(value, maximum) : fallback;
}
