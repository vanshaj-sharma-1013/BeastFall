// "npm run check": tells what works, what does not, and what is not set up yet.
import { existsSync } from 'node:fs';
import { apiAddress, apiProblem, databaseProblem, roomProblem } from './checks.js';
import { readConfig } from './env.js';

const config = readConfig();
const address = apiAddress();
const isPublished = address.startsWith('https');
const NOT_YET = 'not published yet. "npm run deploy" does that.';

const say = (what, problem) => {
  console.log(`${what}: ${problem ? `PROBLEM. ${problem}` : 'OK'}`);
  if (problem) process.exitCode = 1;
};
const [database, rooms, api] = await Promise.all([
  databaseProblem(config),
  config.roomsUrl ? roomProblem(config.roomsUrl, config.roomsSecret) : '',
  isPublished ? apiProblem(address) : '',
]);
say('Database', database);
if (config.roomsUrl) say('Live rooms', rooms);
else console.log(`Live rooms: ${NOT_YET}`);
if (isPublished) say(`API at ${address}`, api);
else console.log(`API: ${NOT_YET}`);
console.log(`Google login: ${config.googleId.endsWith('.apps.googleusercontent.com') && config.googleSecret ? 'filled in' : 'not set up yet (guests can still play)'}`);
console.log(`Godot: ${existsSync(config.godotBin) ? 'OK' : 'GODOT_BIN in .env does not point to the Godot program. Only "npm run play2" needs it.'}`);
