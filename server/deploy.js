// "npm run deploy": puts the live rooms on Cloudflare and the API on Netlify, and tells the game where
// the API is. Cloudflare only gets the key that it shares with the API, and Netlify only the settings it needs.
import { spawnSync } from 'node:child_process';
import { randomBytes } from 'node:crypto';
import { existsSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { setTimeout as sleep } from 'node:timers/promises';
import { fileURLToPath } from 'node:url';
import { apiAddress, apiProblem, databaseProblem, googleProblem, roomProblem, setApiAddress } from './src/checks.js';
import { readConfig, saveSettings } from './src/env.js';

const HERE = fileURLToPath(new URL('.', import.meta.url));
const WRANGLER = join(HERE, 'node_modules/wrangler/bin/wrangler.js');
const NETLIFY = 'netlify-cli@27.33.0'; // A version that is known to work with the steps below.
const PATIENCE_MS = 4 * 60_000;

const environment = { ...process.env }; // Taken before .env is read: the programs below need none of our secrets.
const config = readConfig();
const temp = mkdtempSync(join(tmpdir(), 'beastfall-'));
process.on('exit', () => rmSync(temp, { recursive: true, force: true })); // There are secrets in it.
process.on('SIGINT', () => process.exit(1));

const step = (text) => console.log(`\n=== ${text}`);

/** Runs a program in this folder and returns what it printed, as far as `stdio` does not send that to the screen. */
function run(args, stdio, extra = {}) {
  const { status, stdout, stderr } = spawnSync(process.execPath, args, { cwd: HERE, stdio, encoding: 'utf8', env: { ...environment, ...extra } });
  return { failed: status !== 0, stdout, stderr };
}
const netlify = (args, stdio = 'inherit') => run([environment.npm_execpath, 'exec', '--yes', '--', NETLIFY, ...args], stdio, { npm_config_loglevel: 'error' });

function publishRooms(secret) {
  const [secrets, report] = [join(temp, 'rooms.json'), join(temp, 'report.ndjson')];
  writeFileSync(secrets, JSON.stringify({ ROOMS_SECRET: secret }));
  if (run([WRANGLER, 'deploy', '--secrets-file', secrets], 'inherit', { WRANGLER_OUTPUT_FILE_PATH: report, WRANGLER_HIDE_BANNER: 'true' }).failed) {
    throw new Error('The live rooms are not published. The lines above say why.');
  }
  const lines = readFileSync(report, 'utf8').trim().split('\n').map((line) => JSON.parse(line));
  const address = lines.find(({ type }) => type === 'deploy')?.targets?.find((target) => target.includes('.workers.dev'));
  if (!address) throw new Error('Cloudflare gave the live rooms no workers.dev address.');
  return address.startsWith('http') ? address : `https://${address}`;
}

function publishApi(settings) {
  if (netlify(['login']).failed) throw new Error('Not logged in to Netlify.');
  if (!existsSync(join(HERE, '.netlify/state.json'))
    && netlify(['sites:create', '--name', `beastfall-${randomBytes(3).toString('hex')}`]).failed) {
    throw new Error('Netlify made no place for the API. The lines above say why.');
  }
  console.log('\nSending the settings and the API. This takes about a minute.');
  const file = join(temp, 'api.env');
  writeFileSync(file, Object.entries(settings).map(([key, value]) => `${key}=\`${value}\`\n`).join(''));
  // This one would print the settings with their values, so nobody gets to see what it says.
  const sent = netlify(['env:import', file], ['ignore', 'pipe', 'pipe']);
  if (sent.failed) {
    const said = Object.values(settings).reduce((text, value) => text.replaceAll(value, '***'), sent.stdout + sent.stderr);
    throw new Error(`Netlify did not take the settings.\n${said.trim()}`);
  }
  const { failed, stdout } = netlify(['deploy', '--prod', '--no-build', '--json'], ['ignore', 'pipe', 'inherit']);
  if (failed) throw new Error(`The API is not published.\n${stdout.trim()}`);
  return JSON.parse(stdout.slice(stdout.indexOf('{'))).url;
}

/** A new address needs a while before it works everywhere. */
async function patiently(check) {
  const until = Date.now() + PATIENCE_MS;
  let problem = await check();
  while (problem && Date.now() < until) {
    await sleep(5000);
    problem = await check();
  }
  return problem;
}

try {
  if (!environment.npm_execpath) throw new Error('Start this with: npm run deploy');
  step('Looking at the database');
  const problem = await databaseProblem(config);
  if (problem) throw new Error(problem);

  step('Live rooms, on Cloudflare');
  console.log('The first time, your browser opens to log in. If it asks for a workers.dev subdomain, think of any name.');
  const secret = config.roomsSecret || randomBytes(32).toString('hex');
  const rooms = publishRooms(secret);
  saveSettings({ ROOMS_URL: rooms, ROOMS_SECRET: secret });

  step('API, on Netlify');
  console.log('The first time this takes a few minutes, and your browser opens to log in. If it asks for a team, press Enter.');
  const site = publishApi({
    MONGODB_URI: config.mongoUri, MONGODB_DB: config.mongoDb, ROOMS_URL: rooms, ROOMS_SECRET: secret,
    ...(config.googleId && config.googleSecret && { GOOGLE_CLIENT_ID: config.googleId, GOOGLE_CLIENT_SECRET: config.googleSecret }),
  });
  const isNew = apiAddress() !== site;
  setApiAddress(site);

  step('Trying it out');
  console.log('A new address can need a few minutes.');
  const google = `${site}/auth/google/callback`;
  const parts = [['Live rooms', () => roomProblem(rooms, secret), true], ['API', () => apiProblem(site), true]];
  if (config.googleId && config.googleSecret) parts.push(['Google login', () => googleProblem({ clientId: config.googleId, clientSecret: config.googleSecret, redirectUri: google }), false]);
  for (const [what, check, needsTime] of parts) {
    const trouble = await (needsTime ? patiently(check) : check());
    console.log(`${what}: ${trouble ? `PROBLEM. ${trouble}` : 'OK'}`);
    if (trouble) process.exitCode = 1;
  }
  console.log(process.exitCode ? '\nPublished, but not everything works yet. "npm run check" looks again.' : `\nDone. The game is online at ${site}`);
  if (isNew) console.log('This address is new, so export the game again and install it on the phones.');
  console.log(`For Google login, this is the "authorised redirect URI": ${google}`);
} catch (error) {
  console.error(`\n${error.message}\n`);
  process.exitCode = 1;
}
