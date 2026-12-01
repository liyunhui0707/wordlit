// Runs only on disposable GitHub-hosted macOS runners. Never pair with a daily installation.
import assert from 'node:assert/strict';
import { randomBytes } from 'node:crypto';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { execFileSync, spawn } from 'node:child_process';
import { setTimeout as delay } from 'node:timers/promises';
import { packageApp, signingOptions } from '../../scripts/qa-app.mjs';

assert.equal(process.env.RUNNER_ENVIRONMENT, 'github-hosted');
assert.equal(process.env.RUNNER_OS, 'macOS');
const library = path.join(os.homedir(), 'Library');
const support = path.join(library, 'Application Support', 'DictionaryApp');
assert.ok(!fs.existsSync(support), 'Expected a fresh Wordlit configuration');
assert.ok(!fs.existsSync(path.join(library, 'Preferences', 'com.liyunhui.DictionaryApp.plist')));

const stage = fs.mkdtempSync(path.join(os.tmpdir(), 'wordlit-first-use-'));
const bin = execFileSync('swift', ['build', '-c', 'release', '--show-bin-path'], {encoding: 'utf8'}).trim();
const app = packageApp(stage, path.join(bin, 'Wordlit'), {}, undefined, signingOptions(), false);
// Install a random test-only loopback pairing credential; leave all service and voice preferences unset.
const token = randomBytes(32).toString('hex');
fs.mkdirSync(support, {mode: 0o700});
fs.writeFileSync(path.join(support, 'token'), token, {mode: 0o600, flag: 'wx'});
const child = spawn(path.join(app, 'Contents/MacOS/DictionaryApp'), [], {stdio: 'ignore'});
try {
  const origin = 'http://127.0.0.1:49152';
  let ready = false;
  for (let attempt = 0; attempt < 60 && !ready; attempt++) {
    assert.equal(child.exitCode, null, 'Wordlit exited during launch');
    try {
      const response = await fetch(origin + '/v1/status', {
        headers: {Authorization: 'Bearer ' + token}, signal: AbortSignal.timeout(2000)
      });
      ready = response.ok;
    } catch { /* Wait for the app listener. */ }
    if (!ready) await delay(250);
  }
  assert.ok(ready, 'The packaged app did not become ready');
  const sample = await fetch(origin + '/reading-sample');
  assert.equal(sample.status, 200);
  assert.match(await sample.text(), /bank/i);
  const response = await fetch(origin + '/v1/translate', {
    method: 'POST', headers: {Authorization: 'Bearer ' + token, 'Content-Type': 'application/json'},
    body: JSON.stringify({target: 'readers', context: '', source_app: 'Synthetic sample'}),
    signal: AbortSignal.timeout(10000)
  });
  assert.equal(response.status, 200);
  const result = await response.json();
  assert.equal(result.dictionary_headword, 'reader');
  assert.match(result.meaning_in_context, /读者/);
  console.log('Packaged app served the bundled reading sample and first offline lookup.');
} finally {
  child.kill('SIGTERM');
}
