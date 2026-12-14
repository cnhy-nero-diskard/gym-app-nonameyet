// Run with firebase emulators:exec --project demo-fitness-journal --only auth,firestore "node tool/check_owner_rules.mjs"
import assert from 'node:assert/strict';
import {randomUUID} from 'node:crypto';

const project = 'demo-fitness-journal';
const auth = process.env.FIREBASE_AUTH_EMULATOR_HOST;
const store = process.env.FIRESTORE_EMULATOR_HOST;
assert.ok(auth && store, 'Run inside the Auth and Firestore emulators');

async function signIn(method, credentials) {
  const url = `http://${auth}/identitytoolkit.googleapis.com/v1/accounts:${method}?key=demo`;
  const response = await fetch(url, {
    method: 'POST',
    headers: {'Content-Type': 'application/json'},
    body: JSON.stringify({...credentials, returnSecureToken: true}),
  });
  assert.equal(response.status, 200);
  return response.json();
}

async function record(account, owner, method, path = 'sessions/check', field = 'note') {
  const url = `http://${store}/v1/projects/${project}/databases/(default)/documents/users/${owner}/${path}`;
  return fetch(url, {
    method,
    headers: {'Authorization': `Bearer ${account.idToken}`, 'Content-Type': 'application/json'},
    body: method === 'PATCH' ? JSON.stringify({fields: {[field]: {stringValue: owner}}}) : undefined,
  });
}

// Each account's Jev key lives in users/{uid}/settings/ai.
const aiSettings = ['settings/ai', 'typesafeApiKey'];

const accounts = [];
for (let i = 0; i < 2; i++) {
  const credentials = {email: `${randomUUID()}@example.test`, password: randomUUID()};
  const account = await signIn('signUp', credentials);
  assert.equal((await record(account, account.localId, 'PATCH')).status, 200);
  const reopened = await signIn('signInWithPassword', credentials);
  const response = await record(reopened, account.localId, 'GET');
  assert.equal(response.status, 200);
  assert.equal((await response.json()).fields.note.stringValue, account.localId);
  assert.equal((await record(account, account.localId, 'PATCH', ...aiSettings)).status, 200);
  const key = await record(reopened, account.localId, 'GET', ...aiSettings);
  assert.equal(key.status, 200);
  assert.equal((await key.json()).fields.typesafeApiKey.stringValue, account.localId);
  accounts.push(reopened);
}
for (const [i, account] of accounts.entries()) {
  const other = accounts[1 - i].localId;
  for (const method of ['GET', 'PATCH', 'DELETE']) {
    assert.equal((await record(account, other, method)).status, 403);
    assert.equal((await record(account, other, method, ...aiSettings)).status, 403);
  }
}
console.log('Both accounts reopened their own record and AI settings and could not read, write, or delete the other account\'s.');
