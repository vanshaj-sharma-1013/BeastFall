import test, { after, before } from 'node:test';
import assert from 'node:assert/strict';
import { MongoMemoryServer } from 'mongodb-memory-server-core';
import { buildApp, saveProblem } from '../src/app.js';
import { connect, prepare } from '../src/db.js';
import { googleLogin } from '../src/google.js';

let mongo, database, build;
let googleId = 'g-1';
const CLIENT = 'x.apps.googleusercontent.com';
let lastNonce = '';
// Plays Google: answers the token request with an id token for `googleId`.
const fakeFetch = async (_url, { body }) => {
  const claims = { aud: CLIENT, iss: 'https://accounts.google.com', sub: googleId, nonce: lastNonce, exp: Date.now() / 1000 + 60 };
  const ok = body.get('code') === 'good';
  return { ok, json: async () => (ok ? { id_token: `h.${Buffer.from(JSON.stringify(claims)).toString('base64url')}.s` } : { error: 'invalid_grant' }) };
};

before(async () => {
  mongo = await MongoMemoryServer.create();
  database = await connect(mongo.getUri(), 'test');
  await prepare(database.db);
  const google = googleLogin({ clientId: CLIENT, clientSecret: 's', redirectUri: 'http://localhost:8080/auth/google/callback' }, fakeFetch);
  build = () => buildApp({ db: database.db, google });
});
after(async () => {
  await database?.client.close();
  await mongo?.stop();
});

let address = 0;
const call = async (method, url, { token, body, headers = {} } = {}) => {
  address += 1; // Another address each time, so the rate limit does not get in the way.
  const app = await build(); // And another copy of the API, as it can happen on Netlify.
  const answer = await app.inject({
    method, url, remoteAddress: `10.0.${address >> 8}.${address & 255}`, payload: body,
    headers: { ...headers, ...(token ? { authorization: `Bearer ${token}` } : {}) },
  });
  return { status: answer.statusCode, text: answer.body, json: answer.headers['content-type']?.includes('json') ? answer.json() : null };
};
const guest = async (key) => (await call('POST', '/auth/guest', { body: { key: key.padEnd(30, '_') } })).json;
const save = (extra = {}) => ({
  schema_version: 1, account_id: 'someone-else', display_name: 'Ana', level: 1, xp: 0, coins: 5, meat: 0,
  owned_warriors: { lynx: { level: 1, hp_ratio: 0.5 } }, squad: ['lynx'], ...extra,
});

async function google(token, id) {
  googleId = id;
  const start = (await call('POST', '/auth/google/start', { token })).json;
  const query = new URL(start.url).searchParams;
  lastNonce = query.get('nonce');
  assert.deepEqual((await call('POST', '/auth/google/poll', { body: { login_id: start.login_id } })).json, { done: false });
  const back = await call('GET', `/auth/google/callback?code=good&state=${query.get('state')}`);
  assert.ok(back.text.includes(start.code), 'the page shows the number from the game');
  assert.deepEqual((await call('POST', '/auth/google/poll', { body: { login_id: start.login_id } })).json, { done: false }, 'not before the player confirms');
  const form = { headers: { 'content-type': 'application/x-www-form-urlencoded' }, body: '' };
  assert.equal((await call('POST', `/auth/google/confirm?key=${query.get('state')}`, form)).status, 400, 'the state is not the confirmation key');
  const confirm = back.text.match(/action="([^"]+)"/)[1];
  assert.equal((await call('POST', confirm, form)).status, 200);
  assert.equal((await call('POST', confirm, form)).status, 400, 'works once');
  const done = (await call('POST', '/auth/google/poll', { body: { login_id: start.login_id } })).json;
  assert.equal((await call('POST', '/auth/google/poll', { body: { login_id: start.login_id } })).status, 410, 'the token is handed out once');
  return done;
}

test('a guest comes back to the same account', async () => {
  const [a, b] = await Promise.all([guest('same'), guest('same')]);
  const other = await guest('other');
  assert.equal(a.account_id, b.account_id);
  assert.notEqual(a.token, b.token);
  assert.notEqual(a.account_id, other.account_id);
  assert.equal((await call('POST', '/auth/guest', { body: { key: 'short' } })).status, 400);
});

test('progress is kept, and only for its owner', async () => {
  const a = await guest('saver');
  assert.deepEqual((await call('GET', '/profile', a)).json, { revision: 0, profile: null, mine: false });
  assert.equal((await call('PUT', '/profile', { ...a, body: { base: 0, profile: save() } })).json.revision, 1);
  assert.equal((await call('GET', '/profile', a)).json.mine, true);
  const kept = (await call('GET', '/profile', await guest('saver'))).json;
  assert.equal(kept.profile.coins, 5);
  assert.equal(kept.profile.account_id, a.account_id, 'a save cannot claim another account');
  assert.equal((await call('GET', '/profile', await guest('nosy'))).json.profile, null);
  assert.equal((await call('GET', '/profile', { token: 'wrong' })).status, 401);
  assert.equal((await call('GET', '/profile')).status, 401);
});

test('an old device cannot wipe out newer progress', async () => {
  const [old, fresh] = [await guest('two'), await guest('two')];
  await call('PUT', '/profile', { ...old, body: { base: 0, profile: save() } });
  assert.equal((await call('PUT', '/profile', { ...old, body: { base: 0, profile: save({ coins: 6 }) } })).status, 200, 'a lost answer is no conflict');
  assert.equal((await call('PUT', '/profile', { ...fresh, body: { base: 2, profile: save({ coins: 99 }) } })).status, 200);
  assert.equal((await call('PUT', '/profile', { ...old, body: { base: 2, profile: save({ coins: 7 }) } })).status, 409);
  assert.equal((await call('GET', '/profile', old)).json.profile.coins, 99);
});

test('broken saves are refused', async () => {
  const a = await guest('broken');
  for (const bad of [{ coins: -1 }, { coins: '5' }, { level: 0 }, { squad: ['tiger'] }, { schema_version: 9 }, { x: { $gt: 1 } }, { x: { 'a.b': 1 } }]) {
    assert.equal((await call('PUT', '/profile', { ...a, body: { base: 0, profile: save(bad) } })).status, 400, JSON.stringify(bad));
  }
  assert.equal((await call('PUT', '/profile', { ...a, body: { base: 0, profile: save({ x: 'a'.repeat(300_000) }) } })).status, 413);
  assert.equal(saveProblem(save()), '');
});

test('Google: a guest keeps their progress, and finds it again on another phone', async () => {
  const a = await guest('linker');
  await call('PUT', '/profile', { ...a, body: { base: 0, profile: save({ coins: 42 }) } });
  const first = await google(a.token, 'g-link');
  assert.equal(first.linked, true);
  assert.equal(first.account_id, a.account_id);
  const phone2 = await google(undefined, 'g-link');
  assert.equal(phone2.account_id, a.account_id);
  assert.equal(phone2.linked, false);
  assert.equal((await call('GET', '/profile', phone2)).json.profile.coins, 42);
  assert.notEqual((await guest('linker')).account_id, a.account_id, 'the guest key no longer opens a Google account');
  const b = await guest('second');
  const existing = await google(b.token, 'g-link');
  assert.equal(existing.account_id, a.account_id, 'an existing Google player gets their own progress');
  assert.equal(existing.linked, false);
  assert.equal((await guest('second')).account_id, b.account_id, 'and the guest is left alone');
});

test('Google: bad logins get nowhere', async () => {
  assert.equal((await call('GET', '/auth/google/callback?code=good&state=made-up')).status, 400);
  const start = (await call('POST', '/auth/google/start')).json;
  const state = new URL(start.url).searchParams.get('state');
  lastNonce = 'another login';
  assert.equal((await call('GET', `/auth/google/callback?code=good&state=${state}`)).status, 502);
});

test('logging out ends the session, and too many logins are slowed down', async () => {
  const a = await guest('leaver');
  assert.equal((await call('POST', '/auth/logout', a)).status, 200);
  assert.equal((await call('GET', '/profile', a)).status, 401);
  const app = await build();
  const answers = await Promise.all(Array.from({ length: 25 }, () => app.inject({ method: 'POST', url: '/auth/guest', remoteAddress: '9.9.9.9', payload: { key: 'k'.repeat(30) } })));
  assert.equal(answers.filter((answer) => answer.statusCode === 429).length, 5);
});
