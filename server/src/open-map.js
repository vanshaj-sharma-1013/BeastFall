// "npm run open-map -- <hunter name>": opens every region for one player, so testers can meet.
import { connect, explain } from './db.js';
import { readConfig } from './env.js';

const REGIONS = ['jungle', 'mountains', 'snow', 'lava_ash', 'desert'];
const name = process.argv.slice(2).join(' ').trim();
if (!name) {
  console.log('Say who: npm run open-map -- <hunter name>');
  process.exit(1);
}
const config = readConfig();
try {
  const { client, db } = await connect(config.mongoUri, config.mongoDb);
  const found = await db.collection('profiles').find({ 'profile.display_name': name }).limit(2).toArray();
  if (found.length === 1) {
    await db.collection('profiles').updateOne({ _id: found[0]._id },
      { $set: { 'profile.unlocked_regions': REGIONS, writer: 'open-map' }, $inc: { revision: 1 } });
    console.log(`All regions are open for ${name}. They see it the next time they log in.`);
  } else {
    console.log(found.length ? `More than one hunter is called ${name}.` : `Nobody is called ${name}. Capital letters count.`);
    process.exitCode = 1;
  }
  await client.close();
} catch (error) {
  console.error(explain(error));
  process.exitCode = 1;
}
