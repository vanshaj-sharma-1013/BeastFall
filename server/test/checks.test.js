// What "npm run check" and "npm run deploy" rely on.
import test, { after, before } from 'node:test';
import assert from 'node:assert/strict';
import { startRooms } from '../rooms/local.js';
import { buildApp } from '../src/app.js';
import { apiProblem, roomProblem } from '../src/checks.js';
import { withSetting } from '../src/env.js';
import { roomsAt } from '../src/rooms.js';

const SECRET = 'a-secret-for-the-tests';
let rooms;
before(async () => { rooms = await startRooms({ secret: SECRET }); });
after(() => rooms?.close());

test('a live room that works, one with another key, and none at all', async () => {
  assert.equal(await roomProblem(rooms.url, SECRET), '');
  assert.match(await roomProblem(rooms.url, 'another key'), /do not accept/);
  assert.match(await roomProblem('http://127.0.0.1:9', SECRET), /do not answer/);
});

test('the API tells whether it reaches the live rooms', async () => {
  for (const [secret, problem] of [[SECRET, /^$/], ['another key', /cannot reach the live rooms/]]) {
    const app = await buildApp({ db: { collection: () => ({}) }, google: null, rooms: roomsAt({ address: rooms.url, secret, log() {} }) });
    const address = await app.listen({ host: '127.0.0.1', port: 0 });
    assert.match(await apiProblem(address), problem);
    assert.deepEqual(await (await fetch(`${address}/nothing/here`)).json(), { error: 'not_found' });
    await app.close();
    assert.match(await apiProblem(address), /does not answer/);
  }
});

test('changing one setting leaves the rest of .env alone', () => {
  assert.equal(withSetting('# Mine\r\nA=1\r\nROOMS_URL=\r\nB=$& #\r\n', 'ROOMS_URL', 'https://x'), '# Mine\r\nA=1\r\nROOMS_URL=https://x\r\nB=$& #\r\n');
  assert.equal(withSetting('A=1', 'ROOMS_URL', 'https://x'), 'A=1\nROOMS_URL=https://x\n');
});
