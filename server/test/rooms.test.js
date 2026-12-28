import test, { after, before } from 'node:test';
import assert from 'node:assert/strict';
import { startRooms } from '../rooms/local.js';
import { signPass } from '../src/pass.js';
import { Phone } from './phone.js';

const SECRET = 'a-secret-for-the-tests';
let rooms;
before(async () => { rooms = await startRooms({ secret: SECRET }); });
after(() => rooms?.close());

const phone = (pass) => new Phone({ url: `${rooms.url.replace('http', 'ws')}/room`, pass });
const owner = async (room, session = 's1') => phone(await signPass({ role: 'owner', room, name: 'Ana', level: 4, session }, SECRET));
const visitor = async (room, code) => phone(await signPass({ role: 'visitor', room, code, name: `Hunter ${code}`, level: 2, host: 'Ana' }, SECRET));
const api = async (path, body, pass) => {
  const answer = await fetch(rooms.url + path, { method: 'POST', body: JSON.stringify(body), headers: { authorization: `Bearer ${pass ?? await signPass({ role: 'api' }, SECRET)}` } });
  return { status: answer.status, json: answer.ok ? await answer.json() : null };
};
/** What a host sends: a part for each visitor. */
const parts = (...list) => Buffer.concat(list.map(([id, text]) => {
  const head = Buffer.alloc(6);
  head.writeUInt16LE(id, 0);
  head.writeUInt32LE(text.length, 2);
  return Buffer.concat([head, Buffer.from(text)]);
}));

test('a host and visitors hear each other, and nobody else does', async () => {
  const host = await owner('ROOM1');
  assert.deepEqual(await host.next(), { event: 'hello', visitors: [] });
  const [ben, stranger] = [await visitor('ROOM1', 'BEN'), await owner('ROOM2')];
  assert.deepEqual(await ben.next(), { event: 'hello', id: 1, host: 'Ana', here: true });
  assert.deepEqual(await host.next(), { event: 'arrived', id: 1, code: 'BEN', name: 'Hunter BEN', level: 2 });
  const cleo = await visitor('ROOM1', 'CLEO');
  assert.equal((await cleo.next()).id, 2);
  assert.equal((await host.next()).code, 'CLEO');
  ben.socket.send(Buffer.from('roar'));
  const roar = await host.next();
  assert.deepEqual([roar.readUInt16LE(0), roar.subarray(2).toString()], [1, 'roar']);
  host.socket.send(parts([2, 'for cleo'], [1, 'for ben'], [9, 'for nobody']));
  assert.equal((await ben.next()).toString(), 'for ben');
  assert.equal((await cleo.next()).toString(), 'for cleo');
  host.socket.send(Buffer.from([1, 0, 255, 255, 255, 255, 7])); // Claims to be longer than it is.
  ben.socket.send(JSON.stringify({ do: 'drop' })); // Only the host gives orders.
  ben.socket.close();
  assert.deepEqual(await host.next(), { event: 'left', id: 1 });
  assert.deepEqual(await stranger.next(), { event: 'hello', visitors: [] });
  assert.equal(stranger.heard.length + cleo.heard.length, 0);
  host.socket.send(JSON.stringify({ do: 'drop', id: 2, reason: 'silent' }));
  assert.equal(await cleo.closed, 'silent');
});

test('made-up, old and foreign passes are refused', async () => {
  const good = await signPass({ role: 'owner', room: 'R', session: 's' }, SECRET);
  const changed = `${Buffer.from(JSON.stringify({ role: 'api', until: Date.now() + 9e9 })).toString('base64url')}.${good.split('.')[1]}`;
  for (const pass of ['', 'x', 'a.b', changed, await signPass({ role: 'owner', room: 'R' }, SECRET, -1),
    await signPass({ role: 'owner', room: 'R' }, 'another secret'), await signPass({ role: 'api' }, SECRET)]) {
    assert.equal(await phone(pass).closed, 'bad_pass', pass);
  }
  assert.equal((await api('/tell', { room: 'R', event: {} }, good)).status, 403, 'a player is not the API');
  assert.equal((await api('/status', { rooms: [] }, changed)).status, 403);
  assert.equal((await fetch(`${rooms.url}/room`)).status, 426);
  assert.deepEqual(await (await fetch(`${rooms.url}/health`)).json(), { ok: true, ready: true });
});

test('a world needs its host and has room for three visitors', async () => {
  assert.equal(await (await visitor('EMPTY', 'BEN')).closed, 'host_left');
  const host = await owner('FULL');
  await host.next();
  const guests = [];
  for (const code of ['A', 'B', 'C']) {
    guests.push(await visitor('FULL', code));
    await guests.at(-1).next();
    await host.next();
  }
  assert.equal(await (await visitor('FULL', 'D')).closed, 'room_full');
  const again = await visitor('FULL', 'B'); // Came back over another connection, so not a fourth.
  assert.equal((await again.next()).id, 4);
  assert.equal(await guests[1].closed, 'replaced');
  assert.deepEqual(await host.next(), { event: 'left', id: 2 });
  assert.equal((await host.next()).id, 4);
});

test('visitors wait while the host reconnects', async () => {
  const host = await owner('BACK');
  await host.next();
  const ben = await visitor('BACK', 'BEN');
  await ben.next();
  host.socket.close();
  assert.deepEqual(await ben.next(), { event: 'host', here: false });
  const back = await owner('BACK');
  assert.deepEqual((await back.next()).visitors.map(({ code }) => code), ['BEN']);
  assert.deepEqual(await ben.next(), { event: 'host', here: true });
  const quick = await owner('BACK'); // The old connection was not known to be dead yet.
  assert.equal(await back.closed, 'replaced');
  assert.equal((await quick.next()).visitors.length, 1);
  assert.equal((await ben.next()).here, true);
  const otherPhone = await owner('BACK', 's2');
  assert.equal(await quick.closed, 'played_elsewhere');
  assert.equal((await otherPhone.next()).event, 'hello');
});

test('a host who closes their world sends everybody home at once', async () => {
  const host = await owner('CLOSE');
  await host.next();
  const ben = await visitor('CLOSE', 'BEN');
  await ben.next();
  host.socket.close(4000);
  assert.equal(await ben.closed, 'host_left');
});

test('the API can tell, ask and send somebody home', async () => {
  const host = await owner('DOOR');
  await host.next();
  assert.deepEqual((await api('/tell', { room: 'DOOR', event: { event: 'invite', name: 'Ben' } })).json, { state: 'home' });
  assert.deepEqual(await host.next(), { event: 'invite', name: 'Ben' });
  host.socket.send(JSON.stringify({ do: 'busy', value: true }));
  host.socket.send('ping');
  assert.equal(await host.next(), 'pong');
  assert.deepEqual((await api('/status', { rooms: ['DOOR', 'NOBODY'] })).json, { DOOR: 'visiting', NOBODY: 'away' });
  assert.deepEqual((await api('/tell', { room: 'NOBODY', event: {} })).json, { state: 'away' });
  const ben = await visitor('DOOR', 'BEN');
  await ben.next();
  assert.deepEqual((await api('/drop', { room: 'DOOR', visitor: 'BEN' })).json, { dropped: true });
  assert.equal(await ben.closed, 'sent_home');
  assert.deepEqual((await api('/drop', { room: 'DOOR', visitor: 'BEN' })).json, { dropped: false });
});

test('a phone that leaves gets its goodbye answered', async () => {
  const host = await owner('BYE');
  await host.next();
  host.socket.close();
  assert.equal(await host.closed, 'closed 1000');
});

test('a phone gone wild is cut off', async () => {
  const host = await owner('WILD');
  await host.next();
  const ben = await visitor('WILD', 'BEN');
  await ben.next();
  for (let i = 0; i < 150; i += 1) ben.socket.send(Buffer.from([i]));
  assert.equal(await ben.closed, 'too_fast');
  const cleo = await visitor('WILD', 'CLEO');
  await cleo.next();
  cleo.socket.send(Buffer.alloc(70_000));
  assert.equal(await cleo.closed, 'too_fast');
});
