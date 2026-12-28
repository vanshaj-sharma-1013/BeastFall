// Invites and visits, the way they run for real: through the Netlify function, with live rooms.
import test, { after, before } from 'node:test';
import assert from 'node:assert/strict';
import { MongoMemoryServer } from 'mongodb-memory-server-core';
import { startRooms } from '../rooms/local.js';
import { connect, prepare } from '../src/db.js';
import { Phone } from './phone.js';

const SECRET = 'a-secret-for-the-tests';
let mongo, rooms, database;
const copies = [];
before(async () => {
  [mongo, rooms] = await Promise.all([MongoMemoryServer.create(), startRooms({ secret: SECRET })]);
  Object.assign(process.env, { MONGODB_URI: mongo.getUri(), MONGODB_DB: 'test', ROOMS_URL: rooms.url, ROOMS_SECRET: SECRET, GOOGLE_CLIENT_ID: '' });
  database = await connect(mongo.getUri(), 'test');
  await prepare(database.db);
  // Two copies of the API take turns, as they may on Netlify.
  for (const copy of [1, 2]) copies.push((await import(`../netlify/functions/api.mjs?copy=${copy}`)).default);
});
after(async () => {
  await database?.client.close();
  await Promise.all([rooms?.close(), mongo?.stop()]);
});

let turn = 0;
async function call(who, method, path, body) {
  turn += 1;
  const answer = await copies[turn % 2](new Request(`https://beastfall.example${path}`, {
    method, body: body && JSON.stringify(body), headers: { ...(body && { 'content-type': 'application/json' }), ...(who && { authorization: `Bearer ${who.token}` }) },
  }), { ip: `10.1.${turn >> 8}.${turn & 255}` });
  return { status: answer.status, ...await answer.json() };
}
/** A signed-in player with a save. */
async function player(name, level = 3) {
  const who = await call(null, 'POST', '/auth/guest', { key: name.padEnd(30, '_') });
  await call(who, 'PUT', '/profile', { base: 0, profile: { schema_version: 1, display_name: name, level, xp: 0, coins: 0, meat: 0, owned_warriors: { lynx: {} }, squad: ['lynx'] } });
  who.code = (await call(who, 'GET', '/friends')).code;
  who.name = name;
  return who;
}
/** Their phone, playing in their own world. */
async function plays(who) {
  const phone = new Phone(await call(who, 'POST', '/world/pass'));
  assert.equal((await phone.next()).event, 'hello');
  return phone;
}
const visits = async (who) => new Phone(await call(who, 'POST', '/visit/pass'));

test('everybody has a code of their own that stays the same', async () => {
  const [a, b] = await Promise.all([player('Code A'), player('Code B')]);
  assert.match(a.code, /^[A-HJKMNP-Z2-9]{8}$/);
  assert.notEqual(a.code, b.code);
  const both = await Promise.all([call(a, 'GET', '/friends'), call(a, 'GET', '/friends')]);
  assert.deepEqual(both.map(({ code }) => code), [a.code, a.code]);
  assert.deepEqual(both[0], { status: 200, code: a.code, name: 'Code A', level: 3, rooms: true, friends: [], invites: [], visit: null });
});

test('invited, said yes, and in the same world', async () => {
  const [ana, ben] = await Promise.all([player('Ana', 7), player('<b>Ben')]);
  const [anasPhone, bensPhone] = await Promise.all([plays(ana), plays(ben)]);
  const typed = `${ben.code.slice(0, 4).toLowerCase()}-${ben.code.slice(4)} `;
  assert.deepEqual(await call(ana, 'POST', '/invites', { code: typed, kind: 'invite' }), { status: 200, name: 'bBen', state: 'home', agreed: false, visit: null });
  const alert = await bensPhone.next();
  assert.deepEqual({ ...alert, id: '' }, { event: 'invited', id: '', kind: 'invite', code: ana.code, name: 'Ana', level: 7 });
  assert.equal((await call(ben, 'POST', '/visit/pass')).error, 'visit_over', 'not before saying yes');
  assert.equal((await call(ana, 'POST', `/invites/${alert.id}/answer`, { yes: true })).error, 'invite_gone', 'nobody answers for somebody else');
  assert.deepEqual(await call(ben, 'POST', `/invites/${alert.id}/answer`, { yes: true }), { status: 200, visit: { code: ana.code, name: 'Ana', level: 7 } });
  assert.equal((await call(ben, 'POST', `/invites/${alert.id}/answer`, { yes: true })).error, 'invite_gone', 'an invite works once');
  assert.deepEqual(await anasPhone.next(), { event: 'accepted', kind: 'invite', code: ben.code, name: 'bBen', level: 3 });
  const there = await visits(ben);
  assert.equal((await there.next()).host, 'Ana');
  assert.deepEqual(await anasPhone.next(), { event: 'arrived', id: 1, code: ben.code, name: 'bBen', level: 3 });
  const list = await call(ana, 'GET', '/friends');
  assert.deepEqual(list.friends, [{ code: ben.code, name: 'bBen', level: 3, state: 'home' }]);
  assert.equal(JSON.stringify(list).includes(ben.account_id), false, 'nobody learns account numbers');
  // Ana sends Ben home, and he cannot just come back.
  assert.equal((await call(ana, 'DELETE', `/visitors/${ben.code}`)).ok, true);
  assert.equal(await there.closed, 'sent_home');
  assert.equal((await call(ben, 'POST', '/visit/pass')).error, 'visit_over');
  assert.deepEqual(await anasPhone.next(), { event: 'left', id: 1 });
});

test('asked, answered no, asked again and let in', async () => {
  const [host, guest] = await Promise.all([player('Host'), player('Guest')]);
  const [hostPhone, guestPhone] = await Promise.all([plays(host), plays(guest)]);
  await call(guest, 'POST', '/invites', { code: host.code, kind: 'ask' });
  const first = await hostPhone.next();
  assert.equal(first.kind, 'ask');
  assert.deepEqual(await call(host, 'POST', `/invites/${first.id}/answer`, { yes: false }), { status: 200, visit: null });
  assert.equal((await guestPhone.next()).event, 'declined');
  assert.equal((await call(guest, 'GET', '/friends')).friends.length, 0, 'a no makes no friends');
  await call(guest, 'POST', '/invites', { code: host.code, kind: 'ask' });
  const waiting = (await call(host, 'GET', '/friends')).invites;
  assert.deepEqual(waiting.map(({ kind, name }) => [kind, name]), [['ask', 'Guest']]);
  assert.deepEqual(await call(host, 'POST', `/invites/${waiting[0].id}/answer`, { yes: true }), { status: 200, visit: null }, 'the host stays at home');
  assert.deepEqual(await guestPhone.next(), { event: 'accepted', kind: 'ask', code: host.code, name: 'Host', level: 3 });
  assert.equal((await call(guest, 'GET', '/friends')).visit.name, 'Host');
  const there = await visits(guest);
  await there.next();
  await call(guest, 'DELETE', '/visit');
  assert.equal((await call(guest, 'POST', '/visit/pass')).error, 'visit_over');
});

test('two who want the same need no answer', async () => {
  const [a, b] = await Promise.all([player('Same A'), player('Same B')]);
  await call(a, 'POST', '/invites', { code: b.code, kind: 'invite' });
  assert.equal((await call(b, 'POST', '/invites', { code: a.code, kind: 'ask' })).visit.name, 'Same A');
  const [c, d] = await Promise.all([player('Same C'), player('Same D')]);
  await call(c, 'POST', '/invites', { code: d.code, kind: 'ask' });
  assert.deepEqual(await call(d, 'POST', '/invites', { code: c.code, kind: 'invite' }), { status: 200, name: 'Same C', state: 'home', agreed: true, visit: null }, 'the host stays');
  assert.equal((await call(c, 'GET', '/friends')).visit.name, 'Same D');
});

test('a removed friend is gone, sent home and cannot ask any more', async () => {
  const [a, b] = await Promise.all([player('Keeps'), player('Pest')]);
  const phone = await plays(a);
  await call(b, 'POST', '/invites', { code: a.code, kind: 'ask' });
  await call(a, 'POST', `/invites/${(await phone.next()).id}/answer`, { yes: true });
  const there = await visits(b);
  await there.next();
  await phone.next();
  assert.equal((await call(a, 'DELETE', `/friends/${b.code}`)).ok, true);
  assert.equal(await there.closed, 'sent_home');
  assert.deepEqual(await phone.next(), { event: 'left', id: 1 });
  assert.equal((await call(b, 'POST', '/visit/pass')).error, 'visit_over');
  assert.deepEqual(await call(b, 'POST', '/invites', { code: a.code, kind: 'ask' }), { status: 200, name: 'Keeps', state: 'away', agreed: false, visit: null });
  assert.deepEqual([(await call(a, 'GET', '/friends')).invites, (await call(b, 'GET', '/friends')).friends], [[], []]);
  assert.equal(phone.heard.length, 0);
  // Until they are invited again.
  assert.equal((await call(a, 'POST', '/invites', { code: b.code, kind: 'invite' })).name, 'Pest');
  await call(b, 'POST', `/invites/${(await call(b, 'GET', '/friends')).invites[0].id}/answer`, { yes: true });
  assert.equal((await call(a, 'GET', '/friends')).friends[0].name, 'Pest');
});

test('wrong codes, old invites and too many invites', async () => {
  const [a, b] = await Promise.all([player('Loud'), player('Quiet')]);
  assert.equal((await call(a, 'POST', '/invites', { code: 'ZZZZZZZZ', kind: 'ask' })).error, 'unknown_code');
  assert.equal((await call(a, 'POST', '/invites', { code: a.code, kind: 'ask' })).error, 'own_code');
  assert.equal((await call(a, 'POST', '/invites', { code: b.code, kind: 'fight' })).status, 400);
  assert.equal((await call(null, 'GET', '/friends')).status, 401);
  assert.equal((await call(a, 'POST', '/invites', { code: b.code, kind: 'ask' })).state, 'away', 'not playing, but they can still see it later');
  await database.db.collection('invites').updateMany({}, { $set: { expires_at: new Date(Date.now() - 1000) } });
  assert.deepEqual((await call(b, 'GET', '/friends')).invites, []);
  const answers = [];
  for (let i = 0; i < 5; i += 1) answers.push((await call(a, 'POST', '/invites', { code: b.code, kind: 'invite' })).status);
  assert.deepEqual(answers, [200, 200, 200, 200, 429]);
  assert.equal((await call(b, 'GET', '/friends')).invites.length, 1, 'only the last one counts');
});

test('without the rooms, playing alone and the friends list still work', async () => {
  const a = await player('Alone');
  const secret = process.env.ROOMS_SECRET;
  try {
    process.env.ROOMS_SECRET = '';
    const lone = (await import('../netlify/functions/api.mjs?copy=lone')).default;
    const ask = async (method, path, body) => (await lone(new Request(`https://x.example${path}`, {
      method, body: body && JSON.stringify(body), headers: { authorization: `Bearer ${a.token}`, ...(body && { 'content-type': 'application/json' }) } }), { ip: '10.9.9.9' })).json();
    assert.equal((await ask('GET', '/friends')).rooms, false);
    assert.equal((await ask('GET', '/profile')).profile.display_name, 'Alone');
    assert.equal((await ask('POST', '/world/pass')).error, 'rooms_not_set_up');
    assert.equal((await ask('POST', '/invites', { code: 'ABCDEFGH', kind: 'ask' })).error, 'rooms_not_set_up');
    assert.deepEqual(await ask('GET', '/health'), { ok: true, google: false, rooms: false });
  } finally {
    process.env.ROOMS_SECRET = secret;
  }
});
