# Beastfall server

Every player has their own world, on their own phone. This folder is what lets them log in, keep their
progress safe and visit each other.

| Part | Where it runs | What it does |
|---|---|---|
| API (`src/app.js`, `src/worlds.js`) | Netlify | Logins, saves, friends, invites. It keeps nothing itself |
| Database | MongoDB Atlas | Everything that has to be remembered |
| Live rooms (`rooms/worker.js`) | Cloudflare | Pass messages between the phones of friends who hunt together. They keep nothing either |
| The world itself (`../online/host.gd`) | The phone of whoever is being visited | Animals, fights and loot |

## First time

You need free accounts at MongoDB Atlas, Netlify and Cloudflare.

1. `npm install`
2. Copy `.env.example` to `.env` and paste your Atlas connection string behind `MONGODB_URI=`.
   The file stays on your PC: git ignores it.
3. In Atlas, under Network Access, add `0.0.0.0/0`. Netlify has no fixed address of its own.
4. `npm run check` tells whether the database works.
5. `npm run deploy` publishes everything. The first time, your browser opens twice to log in: for Cloudflare and for Netlify.
   At the end it tries everything out, and writes the address into `data/online_rules.json`.
6. Export the game from Godot and install it on the phones.

Do step 5 again after a change in this folder or in `.env`. A new export is only needed when the address has changed.

New players land in a random region, and can only visit a friend in regions they have unlocked themselves.
To let testers meet at once: `npm run open-map -- <hunter name>`, then log in again on that phone.

## Google login

1. Google Cloud Console > Google Auth Platform > Clients > Create client > **Web application**.
2. Under "Authorised redirect URIs", add the address that `npm run deploy` shows at the end. `npm run check` tells
   whether Google knows it, and your client secret. A change there can take a few minutes.
   For the server on this PC, also add `http://localhost:8080/auth/google/callback`.
3. Paste the client ID and the client secret into `.env`, and run `npm run deploy` again.

## Trying things out without publishing

`npm start` runs the API and the live rooms on this PC, with the same database.
`npm run play2` also opens two game windows, as two players.

For phones on the same Wi-Fi, `api_url` in `data/online_rules.json` has to be `http://127.0.0.1:8080`, and the game
has to be exported with **Export With Debug** on. It then finds the PC by itself. If Windows asks about Node.js,
choose **Allow** (private networks). If the router blocks the search, write the PC's own address in `api_url`,
for example `http://192.168.1.52:8080`.

## Commands (in this folder)

| Command | What it does |
|---|---|
| `npm run check` | Tells what works, what does not, and what is not set up yet |
| `npm run deploy` | Publishes the live rooms and the API |
| `npm start` | Runs both on this PC instead. Ctrl+C stops it |
| `npm run play2` | The same, with two game windows |
| `npm run open-map -- <hunter name>` | Opens every region for one player, for testing |
| `npm run export` | Copies all players and saves into `exports/`, for a backup or a move to another database |
| `npm test` | Tests the server with a throw-away database (downloads MongoDB the first time) |

## What the free plans allow

| | Free | What that means here |
|---|---|---|
| Netlify | 300 credits a month | Publishing takes 15 of them, the players use the rest. When they are gone, the API stops until the next month |
| Cloudflare | 100,000 requests a day | About 18 hours of two friends hunting together, all players added up. Playing alone takes next to nothing |
| MongoDB Atlas | 512 MB | Room for the saves of many thousands of players |

When one of them stops, everybody can still play alone, and the saves catch up later.

## Good to know

- When the API cannot start, `/health` says why in a word or two, and `npm run check` puts it into a sentence.
  The full error is on Netlify under Logs > Functions > api.
- Some packages that work on a PC do not load on Netlify (`ERR_REQUIRE_ESM`). That is why `package.json` holds
  `cookie` at version 1, and why `npm test` runs with Netlify's limits. Run it after updating packages.
- `.netlify/` in this folder remembers which site is yours. Without it, `npm run deploy` makes a new site with a
  new address, and every phone needs a new export.
- If an account is used on two devices, the newest one wins and the other goes back to the login screen.
- Everyone who helped beat an animal gets their own full loot.
- The phones do the fighting, the spending and the levelling, so somebody with a changed game could cheat.
  That has to be solved before the game goes public.
