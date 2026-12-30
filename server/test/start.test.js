// How the API on Netlify starts, and what it says when it cannot. With a database that asks for a password, as Atlas does.
import test, { after, before } from 'node:test';
import assert from 'node:assert/strict';
import { MongoMemoryServer } from 'mongodb-memory-server-core';
import { apiProblem, googleProblem } from '../src/checks.js';

let mongo, address;
before(async () => {
  mongo = await MongoMemoryServer.create({ auth: { enable: true, customRootName: 'me', customRootPwd: 'Right1234' } });
  address = (password) => `mongodb://me:${password}@127.0.0.1:${mongo.instanceInfo.port}/?authSource=admin`;
});
after(() => mongo?.stop());

let copy = 0;
/** What a newly started API answers, and what it wrote into the log. */
async function health(settings) {
  const [before, log, logged] = [{ ...process.env }, console.error, []];
  Object.assign(process.env, { MONGODB_URI: '', MONGODB_DB: 'test', ROOMS_URL: '', ROOMS_SECRET: '', GOOGLE_CLIENT_ID: '', ...settings });
  console.error = (error) => logged.push(error);
  try {
    copy += 1;
    const api = (await import(`../netlify/functions/api.mjs?start=${copy}`)).default;
    const answer = await api(new Request('https://x.example/health'), { ip: '10.0.0.1' });
    return { status: answer.status, text: await answer.text(), logged };
  } finally {
    console.error = log;
    process.env = before;
  }
}

test('it gets in with the password', async () => {
  assert.deepEqual(JSON.parse((await health({ MONGODB_URI: address('Right1234') })).text), { ok: true, google: false, rooms: false });
});

test('it says why it does not get in, and gives nothing away', async () => {
  for (const [settings, why] of [
    [{ MONGODB_URI: address('Wrong1234') }, 'password'],
    [{}, 'settings'],
    [{ MONGODB_URI: 'something else' }, 'settings'],
    [{ MONGODB_URI: 'mongodb+srv://me:pw@nowhere.invalid/' }, 'address'],
  ]) {
    const { status, text, logged } = await health(settings);
    assert.equal(status, 503);
    assert.deepEqual(JSON.parse(text), { error: 'server_error', why });
    assert.equal(logged.length, 1, 'the whole story is in the log');
  }
});

test('"npm run check" passes the reason on', async () => {
  for (const [body, says] of [
    [{ error: 'server_error', why: 'password' }, /turns down the user name or password/], [{ error: 'server_error', why: 'address' }, /does not find the address/],
    [{ error: 'server_error', why: 'network' }, /Network Access/], [{ error: 'server_error', why: 'settings' }, /does not have your settings/],
    [{ error: 'server_error', why: 'other: TypeError' }, /TypeError.*Logs/], [{ error: 'server_error' }, /cannot say why/],
    [{ ok: true, rooms: true }, /^$/],
  ]) {
    assert.match(await apiProblem('https://x.example', async () => Response.json(body, { status: body.ok ? 200 : 503 })), says);
  }
});

test('whether Google login can work', async () => {
  /** Plays Google: `said` to the browser, and `refused` to the API with its made-up login. */
  const google = (said, refused = 'invalid_grant') => async (url, { body }) => {
    if (body) {
      assert.equal(body.get('client_secret'), 'secret');
      return Response.json({ error: refused }, { status: 400 });
    }
    assert.match(url, /redirect_uri=https%3A%2F%2Fgame\.example%2Fauth%2Fgoogle%2Fcallback/);
    return new Response(null, { status: 302, headers: { location: said ? `/signin/oauth/error?authError=${Buffer.from(`\n\x15${said}\x12\x05Hello`).toString('base64url')}` : 'https://accounts.google.com/v3/signin/identifier?x=1' } });
  };
  const ask = (fetchFn) => googleProblem({ clientId: 'id', clientSecret: 'secret', redirectUri: 'https://game.example/auth/google/callback' }, fetchFn);
  assert.equal(await ask(google('')), '');
  assert.match(await ask(google('', 'invalid_client')), /GOOGLE_CLIENT_SECRET/);
  assert.match(await ask(google('redirect_uri_mismatch')), /does not know the address.*add https:\/\/game\.example\/auth\/google\/callback$/);
  assert.match(await ask(google('invalid_client')), /GOOGLE_CLIENT_ID/);
  assert.match(await ask(async () => { throw new Error('offline'); }), /does not answer/);
});
