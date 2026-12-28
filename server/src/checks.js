// Tries the parts of the server out. Every check says in plain words what is wrong, or nothing at all.
import { readFileSync, writeFileSync } from 'node:fs';
import { connect, explain, prepare } from './db.js';
import { signPass } from './pass.js';
import { CALLER } from './rooms.js';

const RULES = new URL('../../data/online_rules.json', import.meta.url);
const API_URL = /(?<="api_url":\s*")[^"]*/;

/** Where the game looks for the API. */
export const apiAddress = () => readFileSync(RULES, 'utf8').match(API_URL)[0];
export const setApiAddress = (address) => writeFileSync(RULES, readFileSync(RULES, 'utf8').replace(API_URL, () => address));

/** Connects, and makes the indexes that a new database still needs. */
export async function databaseProblem({ mongoUri, mongoDb }) {
  let client;
  try {
    const database = await connect(mongoUri, mongoDb);
    client = database.client;
    await prepare(database.db);
    return '';
  } catch (error) {
    return explain(error);
  } finally {
    await client?.close();
  }
}

/** Walks into a live room the way a phone does. */
export async function roomProblem(address, secret) {
  const pass = await signPass({ role: 'owner', room: 'check', name: 'check', level: 1, session: 'check' }, secret);
  const socket = new WebSocket(`${address.replace(/^http/, 'ws')}/room`, { headers: { ...CALLER, authorization: `Bearer ${pass}` } });
  const { event } = await new Promise((heard) => {
    socket.onmessage = ({ data }) => heard(JSON.parse(data));
    socket.onerror = () => heard({});
    setTimeout(heard, 15_000, {}).unref();
  });
  socket.close();
  if (event === 'hello') return '';
  return event ? 'They do not accept ROOMS_SECRET from .env. "npm run deploy" puts that right.' : 'They do not answer.';
}

/** The API answers only when it can open the database, and then it also tries the live rooms. */
export async function apiProblem(address) {
  let answer;
  try {
    answer = await fetch(`${address}/health`, { signal: AbortSignal.timeout(20_000) });
    const health = await answer.json();
    if (!health.ok) return 'It cannot open the database. Atlas > Network Access must list 0.0.0.0/0, so that Netlify may connect too.';
    return health.rooms ? '' : 'It cannot reach the live rooms.';
  } catch {
    return answer ? `Netlify answers with an error page (${answer.status}).` : 'It does not answer.';
  }
}
