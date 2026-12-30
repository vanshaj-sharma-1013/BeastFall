// Tries the parts of the server out. Every check says in plain words what is wrong, or nothing at all.
import { readFileSync, writeFileSync } from 'node:fs';
import { connect, explain, prepare } from './db.js';
import { googleLogin } from './google.js';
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

/** Why the API on Netlify does not start, while this PC can open the database. */
const FROM_NETLIFY = {
  settings: 'Netlify does not have your settings. "npm run deploy" sends them.',
  password: 'It reaches the database, but Atlas turns down the user name or password that Netlify has. "npm run deploy" sends the ones from .env again.',
  address: 'It does not find the address of the database that Netlify has. "npm run deploy" sends the one from .env again.',
  network: 'Atlas does not let Netlify in. Atlas > Network Access must list 0.0.0.0/0, and not only for some hours.',
  unknown: 'It cannot start, and the version that is online cannot say why. "npm run deploy" publishes one that can.',
};

/** Whether Google knows the game, the address it sends players back to, and the client secret. Asks the way the API does. */
export async function googleProblem(settings, fetchFn = fetch) {
  const google = googleLogin(settings, fetchFn);
  let to;
  try {
    const answer = await fetchFn(google.url('check', 'check'), { redirect: 'manual', signal: AbortSignal.timeout(10_000) });
    to = new URL(answer.headers.get('location') ?? '', 'https://accounts.google.com');
  } catch {
    return 'Google does not answer.';
  }
  const said = Buffer.from(to.searchParams.get('authError') ?? '', 'base64url').toString('latin1').match(/[a-z]+_[a-z_]+/)?.[0];
  if (said === 'redirect_uri_mismatch') return `Google does not know the address of the game. Google Cloud Console > Google Auth Platform > Clients > your client > "Authorised redirect URIs": add ${settings.redirectUri}`;
  if (said) return said === 'invalid_client' ? 'Google does not know GOOGLE_CLIENT_ID from .env.' : `Google says: ${said}.`;
  // This login is made up, so Google always turns it down. But it looks at the client secret first.
  const no = await google.identify('check', 'check').catch(({ message }) => message);
  if (no.includes('invalid_client')) return 'Google does not accept GOOGLE_CLIENT_SECRET from .env. Make a new one under Google Cloud Console > Google Auth Platform > Clients > your client, paste it into .env, and run "npm run deploy".';
  return no.startsWith('Google refused') ? '' : 'Google does not answer.';
}

/** The API answers only when it can open the database, and then it also tries the live rooms. */
export async function apiProblem(address, fetchFn = fetch) {
  let answer;
  try {
    answer = await fetchFn(`${address}/health`, { signal: AbortSignal.timeout(20_000) });
    const health = await answer.json();
    if (!health.ok) return FROM_NETLIFY[health.why] ?? (health.why ? `It cannot start (${health.why}). Netlify > Logs > Functions > api tells more.` : FROM_NETLIFY.unknown);
    return health.rooms ? '' : 'It cannot reach the live rooms.';
  } catch {
    return answer ? `Netlify answers with an error page (${answer.status}).` : 'It does not answer.';
  }
}
