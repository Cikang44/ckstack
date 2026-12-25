// One write at a time per store. A write cannot be cancelled once it runs, so the queue follows the write itself and not
// the reply: the next write starts only when the running one ends, however late.

/** Returns queueWrite(key, write), which answers within `boundMs`. */
export function createWriteQueue(boundMs: number) {
  const queues = new Map<string, Promise<void>>();
  const seconds = boundMs / 1000;
  const notRun = `the write was not run: it waited ${seconds} s for earlier writes`;
  const stillRunning = `the write did not finish within ${seconds} s. It is still running and may still be applied: read the store before retrying`;

  return function queueWrite<T>(key: string, write: () => T | Promise<T>): Promise<T> {
    const deadline = Date.now() + boundMs;
    let started = false;
    let dropped = false;
    const run = (queues.get(key) ?? Promise.resolve()).then(() => {
      if (dropped || Date.now() >= deadline) throw new Error(notRun);
      started = true;
      return write();
    });
    queues.set(key, run.then(() => undefined, () => undefined));
    return new Promise<T>((resolve, reject) => {
      const timer = setTimeout(() => {
        dropped = !started; // a write reported as not run must never run
        reject(new Error(started ? stillRunning : notRun));
      }, boundMs);
      run.then(resolve, reject).finally(() => clearTimeout(timer));
    });
  };
}
