// Offline, read-only source import. Outputs candidate artifacts; never touches AWS or the DB.
import { readFile, mkdir, writeFile } from 'node:fs/promises';
import { resolve, join } from 'node:path';
import { createHash } from 'node:crypto';
import { loadPinnedGolfmoji, importGolfmojiVenues, makeGolfmojiPublication, validateGolfmojiArtifacts } from '../lib/brand-catalog/golfmoji.mjs';
const [repo,commit,outDir,revisionText,reviewedOn,...args]=process.argv.slice(2);
if(!repo||!commit||!outDir||!revisionText||!reviewedOn)throw new Error('usage: node prepare-golfmoji-catalog.mjs <Golfmoji repo> <full SHA> <empty output directory> <revision> <YYYY-MM-DD> [--sidecar FILE] [--brand-links FILE] [--reviewed-assets FILE --asset-directory DIR]');
const options={};while(args.length){const [key,value]=args.splice(0,2);if(!['--sidecar','--brand-links','--reviewed-assets','--asset-directory'].includes(key)||!value||options[key])throw new Error('unknown/duplicate option');options[key]=value;}
const pinned=await loadPinnedGolfmoji(repo,commit);let {sidecar,sidecarSHA256}=pinned;
if(options['--sidecar']){const raw=await readFile(options['--sidecar'],'utf8');sidecar=JSON.parse(raw);sidecarSHA256=createHash('sha256').update(raw).digest('hex');}
const optional=async key=>options[key]?JSON.parse(await readFile(options[key],'utf8')):[];
const imported=importGolfmojiVenues(pinned.courses,sidecar,{brandLinks:await optional('--brand-links')});
const publication=await makeGolfmojiPublication(imported,{sourceCommit:commit,sidecarSHA256,revision:Number(revisionText),reviewedOn,reviewedAssets:await optional('--reviewed-assets'),assetDirectory:options['--asset-directory']});
const byPath=new Map(publication.files.map(x=>[x.descriptor.artifactPath,x.body]));validateGolfmojiArtifacts(publication.manifest,p=>byPath.get(p));
const out=resolve(outDir);await mkdir(out);const publicDir=join(out,'public/api/catalog/v1/golfmoji');await mkdir(join(publicDir,'snapshots'),{recursive:true});for(const {body,descriptor} of publication.files)await writeFile(join(out,'public',descriptor.artifactPath),body,{flag:'wx'});await mkdir(join(publicDir,'venue-details'),{recursive:true});await mkdir(join(out,'public/api/catalog/v1/profiles/golfmoji'),{recursive:true});for(const path of [publication.manifest.venueDetails.artifactPath,publication.manifest.venueDetails.stablePath])await writeFile(join(out,'public',path),publication.detailBody,{flag:'wx'});await writeFile(join(publicDir,'manifest.json'),publication.manifestBody,{flag:'wx'});
// Raw image candidates are evidence for owner review only. Never copy into public artifacts.
await writeFile(join(out,'owner-import.json'),JSON.stringify({schemaVersion:1,sourceCommit:commit,sidecarSHA256,venues:imported.venues,locations:imported.locations,releaseManifest:publication.manifest,facts:imported.facts,graphicCandidates:imported.sourceCandidates})+'\n',{flag:'wx'});
console.log(JSON.stringify({counts:publication.manifest.counts,artifacts:publication.files.length,maxArtifactBytes:Math.max(...publication.manifest.artifacts.map(x=>x.size)),maxArtifactRows:Math.max(...publication.manifest.artifacts.map(x=>x.rows)),sourceCommit:commit,sidecarSHA256,output:out}));
