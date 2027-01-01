// Run only with independently authorized owner DB connection/migration, never in CI or on public requests.
import {readFile} from 'node:fs/promises';
import {readFileSync} from 'node:fs';
import {dirname,join} from 'node:path';
import {createHash} from 'node:crypto';
import {Client} from 'pg';
import {importGolfmojiOwner} from '../lib/brand-catalog/golfmoji-owner-store.mjs';
import {validateGolfmojiArtifacts} from '../lib/brand-catalog/golfmoji.mjs';
const [path,confirmation,...extra]=process.argv.slice(2);
if(!path||confirmation!=='--apply-reviewed-import'||extra.length||!process.env.CATALOG_OWNER_DATABASE_URL)throw new Error('Requires owner-reviewed import path, --apply-reviewed-import and explicitly scoped CATALOG_OWNER_DATABASE_URL');
const input=JSON.parse(await readFile(path,'utf8'));const read=p=>readFileSync(join(dirname(path),'public',p),'utf8');const manifest=read('/api/catalog/v1/golfmoji/manifest.json');
if(JSON.stringify(input.releaseManifest)+'\n'!==manifest)throw new Error('Owner release differs from candidate manifest');
const projected=validateGolfmojiArtifacts(input.releaseManifest,read);const ordered=rows=>[...rows].sort((a,b)=>a.courseID<b.courseID?-1:a.courseID>b.courseID?1:0);
const exact=(a,b)=>JSON.stringify(ordered(a))===JSON.stringify(ordered(b));
if(!exact(projected.venues,input.venues)||!exact(projected.locations,input.locations)||!exact(projected.facts.map(({asset,...f})=>f),input.facts))throw new Error('Owner import rows differ from verified immutable projection');
const d=input.releaseManifest.venueDetails;if(!/^[a-f0-9]{64}$/.test(d.sha256)||d.artifactPath!==`/api/catalog/v1/golfmoji/venue-details/${d.sha256}.json`)throw new Error('Invalid venue details path');const detail=read(d.artifactPath);if(Buffer.byteLength(detail)!==d.size||createHash('sha256').update(detail).digest('hex')!==d.sha256)throw new Error('Venue details integrity check failed');
const previewMap=new Map(projected.facts.filter(f=>f.graphicEvidence?.publisherPreview).map(f=>[f.courseID,f]));if(input.graphicCandidates.length!==previewMap.size||!input.graphicCandidates.every(c=>{const x=previewMap.get(c.courseID);return x?.graphicEvidence.publisherPreview.imageURL===c.imageURL&&x.graphicEvidence.sourceURL===c.sourceURL&&x.graphicEvidence.observedDate===c.observedDate&&c.rightsStatus==='unconfirmed';}))throw new Error('Owner candidate evidence mismatch');
const client=new Client({connectionString:process.env.CATALOG_OWNER_DATABASE_URL});await client.connect();try{console.log(JSON.stringify(await importGolfmojiOwner(client,input)));}finally{await client.end();}
