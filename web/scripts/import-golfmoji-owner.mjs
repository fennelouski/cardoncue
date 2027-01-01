// Run only with independently authorized owner DB connection/migration, never in CI or on public requests.
import {readFile} from 'node:fs/promises';
import {Client} from 'pg';
import {importGolfmojiOwner} from '../lib/brand-catalog/golfmoji-owner-store.mjs';
const [path,confirmation,...extra]=process.argv.slice(2);
if(!path||confirmation!=='--apply-reviewed-import'||extra.length||!process.env.CATALOG_OWNER_DATABASE_URL)throw new Error('Requires owner-reviewed import path, --apply-reviewed-import and explicitly scoped CATALOG_OWNER_DATABASE_URL');
const input=JSON.parse(await readFile(path,'utf8'));const client=new Client({connectionString:process.env.CATALOG_OWNER_DATABASE_URL});
await client.connect();try{console.log(JSON.stringify(await importGolfmojiOwner(client,input)));}finally{await client.end();}
