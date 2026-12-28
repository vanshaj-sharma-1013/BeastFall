// Starts everything on this PC: the API and the live rooms, and with --windows=2 also two game windows.
import { spawn } from 'node:child_process';
import { randomBytes } from 'node:crypto';
import { existsSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { startRooms } from './rooms/local.js';
import { explain, prepare } from './src/db.js';
import { readConfig } from './src/env.js';
import { answerFinders } from './src/finder.js';
import { roomsAt } from './src/rooms.js';
import { openApi } from './src/serve.js';

const PROJECT = fileURLToPath(new URL('..', import.meta.url)).replace(/[\\/]$/, '');
const config = readConfig();
const windows = Number(process.argv.find((arg) => arg.startsWith('--windows='))?.split('=')[1] ?? 0);
const secret = randomBytes(32).toString('hex'); // Only for the rooms on this PC.
const open = [];
let closing = false;

/** Goes on when `starting` works out, or says what is wrong and stops. */
async function need(starting, port, say = (error) => error.message) {
  try {
    return await starting;
  } catch (error) {
    const taken = error.code === 'EADDRINUSE' || /address already in use|Only one usage of each socket/i.test(error.message);
    console.error(`\n${taken ? `Port ${port} is taken. Is the server already running in another window?` : say(error)}\n`);
    return stop(1);
  }
}

const rooms = await need(startRooms({ secret, host: config.host, port: config.roomsPort }), config.roomsPort);
open.push(() => rooms.close());
const { app, client, db } = await need(openApi(config, roomsAt({
  address: rooms.url, secret, shown: (request) => `http://${request.hostname}:${rooms.port}`,
})), 0, (error) => `Could not open the database. ${explain(error)}`);
open.push(() => client.close(), () => app.close());
await need(prepare(db), 0, (error) => `Could not set up the database. ${explain(error)}`);
await need(app.listen({ host: config.host, port: config.port }), config.port);
if (config.host !== '127.0.0.1') {
  const finder = answerFinders(config.port);
  open.push(() => finder.close());
  console.log('Phones in the same Wi-Fi can play too: just open the app.');
}
console.log(`Ready on port ${config.port}, live rooms on port ${rooms.port}. Google login: ${config.googleId ? 'on' : 'not set up'}.`);

if (windows && !existsSync(config.godotBin)) console.error('GODOT_BIN in .env does not point to the Godot program, so no game window can open.');
else for (let player = 1; player <= windows; player += 1) {
  const game = spawn(config.godotBin, ['--path', PROJECT, '--resolution', '960x540', '--position', `${20 + (player - 1) * 980},120`, '--', `--player=${player}`, `--api=http://127.0.0.1:${config.port}`],
    { stdio: 'inherit', env: { ...process.env, MONGODB_URI: '', GOOGLE_CLIENT_SECRET: '', ROOMS_SECRET: '' } });
  game.on('error', (error) => console.error(`Godot did not start: ${error.message}`));
  open.push(() => game.kill());
}

async function stop(code = 0) {
  if (closing) return;
  closing = true;
  for (const close of open.reverse()) {
    try {
      await close();
    } catch { /* It had already stopped. */ }
  }
  process.exit(code);
}
process.on('SIGINT', () => stop());
process.on('SIGTERM', () => stop());
