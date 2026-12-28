// "npm run export": copies every player and save out of the database into server/exports/<time>/.
// The files can be loaded into any other MongoDB with: mongoimport --collection users --file users.jsonl
import { createWriteStream, mkdirSync } from 'node:fs';
import { pipeline } from 'node:stream/promises';
import { fileURLToPath } from 'node:url';
import { BSON } from 'mongodb';
import { connect, explain, LASTING } from './db.js';
import { readConfig } from './env.js';

const config = readConfig();
try {
  const { client, db } = await connect(config.mongoUri, config.mongoDb);
  const folder = fileURLToPath(new URL(`../exports/${new Date().toISOString().replace(/[:.]/g, '-')}/`, import.meta.url));
  mkdirSync(folder, { recursive: true });
  for (const name of LASTING) {
    let count = 0;
    await pipeline(db.collection(name).find().stream(), async function* (documents) {
      for await (const document of documents) {
        count += 1;
        yield BSON.EJSON.stringify(document, { relaxed: false }) + '\n';
      }
    }, createWriteStream(`${folder}${name}.jsonl`));
    console.log(`${name}: ${count}`);
  }
  console.log(`Saved in ${folder}`);
  await client.close();
} catch (error) {
  console.error(explain(error));
  process.exitCode = 1;
}
