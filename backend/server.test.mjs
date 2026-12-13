import assert from 'node:assert/strict';
import {fork} from 'node:child_process';
import {once} from 'node:events';
import test from 'node:test';

test('rejects unknown routes and unauthenticated interpretations', async () => {
  const child = fork(new URL('./server.mjs', import.meta.url), [], {
    env: {GCLOUD_PROJECT: 'demo-fitness-journal', HOST: '127.0.0.1', PORT: '0'},
  });
  const exited = once(child, 'exit');
  try {
    const signal = AbortSignal.timeout(10000);
    const [port] = await Promise.race([
      once(child, 'message', {signal}),
      exited.then(([code]) => { throw new Error(`Server exited during startup: ${code}`); }),
    ]);
    const base = `http://127.0.0.1:${port}`;
    assert.equal((await fetch(base + '/unknown', {signal})).status, 404);
    assert.equal((await fetch(base + '/interpret', {method: 'POST', signal})).status, 401);
  } finally {
    child.kill('SIGKILL');
    await exited;
  }
});
