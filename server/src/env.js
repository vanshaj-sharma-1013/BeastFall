// The .env file on this PC. The API on Netlify never loads this file, so .env cannot end up there.
import { existsSync, readFileSync, writeFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { configFrom } from './config.js';

const ENV_FILE = fileURLToPath(new URL('../.env', import.meta.url));

/** Reads .env, or stops and says what is missing. */
export function readConfig() {
  if (existsSync(ENV_FILE)) process.loadEnvFile(ENV_FILE);
  try {
    return configFrom(process.env);
  } catch (error) {
    console.error(`\n${error.message}\n`);
    process.exit(1);
  }
}

/** The text of a .env file with one setting changed or added, and everything else as it was. */
export function withSetting(text, key, value) {
  const line = new RegExp(`^${key}=.*$`, 'm');
  return line.test(text) ? text.replace(line, () => `${key}=${value}`) : `${text.trimEnd()}\n${key}=${value}\n`;
}

export function saveSettings(settings) {
  const before = readFileSync(ENV_FILE, 'utf8');
  writeFileSync(ENV_FILE, Object.entries(settings).reduce((text, [key, value]) => withSetting(text, key, value), before));
}
