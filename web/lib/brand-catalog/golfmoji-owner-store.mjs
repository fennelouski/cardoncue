import { createHash } from 'node:crypto';
// Parameterized owner-only transaction for the existing venue directory. Never invoked by public clients.
const requireValue=(value,message)=>{if(!value)throw new TypeError(message);};
// Exact known labels only. Unknown or malformed source labels remain intact but ISO field is NULL.
const countryCodes={Argentina:'AR',Australia:'AU',Austria:'AT',Belgium:'BE',Brazil:'BR',Bulgaria:'BG',Canada:'CA',Chile:'CL',Colombia:'CO','Costa Rica':'CR',Croatia:'HR',Cyprus:'CY',Czechia:'CZ',Denmark:'DK',Ecuador:'EC',Egypt:'EG',Estonia:'EE',Finland:'FI',France:'FR','French Guiana':'GF','French Polynesia':'PF',Germany:'DE',Greece:'GR',Guadeloupe:'GP',Hungary:'HU',India:'IN',Ireland:'IE',Italy:'IT',Japan:'JP',Kenya:'KE',Latvia:'LV',Lithuania:'LT',Luxembourg:'LU',Malta:'MT',Martinique:'MQ',Mayotte:'YT',Mexico:'MX',Morocco:'MA',Netherlands:'NL','New Caledonia':'NC','New Zealand':'NZ',Peru:'PE',Poland:'PL',Portugal:'PT',Romania:'RO','Réunion':'RE',Slovakia:'SK',Slovenia:'SI','South Africa':'ZA','South Korea':'KR',Spain:'ES',Sweden:'SE','United Kingdom':'GB','United States':'US',Uruguay:'UY','Wallis and Futuna':'WF',BE:'BE',CA:'CA',DE:'DE',GB:'GB',NL:'NL',PR:'PR',UK:'GB',US:'US',USA:'US'};
export const isoCountry=label=>Object.hasOwn(countryCodes,label)?countryCodes[label]:null;
export async function importGolfmojiOwner(client,input){
  requireValue(input?.schemaVersion===1&&/^[0-9a-f]{40}$/.test(input.sourceCommit)&&/^[0-9a-f]{64}$/.test(input.sidecarSHA256)&&Array.isArray(input.venues)&&Array.isArray(input.locations)&&Array.isArray(input.facts)&&Array.isArray(input.graphicCandidates)&&input.releaseManifest?.sourceCommit===input.sourceCommit&&input.releaseManifest?.sidecarSHA256===input.sidecarSHA256&&input.releaseManifest.counts?.venues===input.venues.length,'invalid owner import');
  const ids=new Map(input.venues.map(v=>[v.courseID,v.venueID]));requireValue(ids.size===input.venues.length&&[...input.facts,...input.graphicCandidates,...input.locations].every(f=>ids.get(f.courseID)===f.venueID),'mismatched venue crosswalk');
  const revision='golfmoji-'+createHash('sha256').update(JSON.stringify(input.releaseManifest)+'\n').digest('hex');
  const byLocation=new Map(input.locations.map(l=>[l.courseID,l.location]));const venueRows=input.venues.map(v=>({...v,countryCode:isoCountry(v.country),location:byLocation.get(v.courseID)||null}));
  await client.query('BEGIN');
  try{
    const release=await client.query(`INSERT INTO cardoncue_research.attraction_releases(revision,source_date,manifest,profile)
      VALUES ($1,$2,$3::jsonb,'golfmoji') ON CONFLICT(revision) DO UPDATE SET revision=EXCLUDED.revision
      WHERE attraction_releases.profile='golfmoji' AND attraction_releases.manifest=EXCLUDED.manifest RETURNING release_id`,[revision,input.releaseManifest.reviewedOn,JSON.stringify(input.releaseManifest)]);
    requireValue(release.rowCount===1&&release.rows[0]?.release_id,'release identity collision');const releaseID=release.rows[0].release_id;
    const crosswalk=await client.query(`INSERT INTO cardoncue_research.venue_crosswalk(source_app,source_venue_id,venue_id)
      SELECT 'golfmoji',x."courseID",x."venueID"::uuid FROM jsonb_to_recordset($1::jsonb) AS x("courseID" text,"venueID" text)
      ON CONFLICT(source_app,source_venue_id) DO UPDATE SET source_venue_id=EXCLUDED.source_venue_id WHERE venue_crosswalk.venue_id=EXCLUDED.venue_id`,[JSON.stringify(input.venues)]);
    requireValue(crosswalk.rowCount===input.venues.length,'existing immutable venue ID conflict');
    const venues=await client.query(`INSERT INTO cardoncue_research.attractions (release_id,place_id,country,venue_group,name,latitude,longitude,source_app,source_course_id,venue_id,country_label,city,region,source_evidence,location_evidence)
      SELECT $2,'golfmoji-'||x."venueID",x."countryCode",x."courseType",x."displayName",(x.location->>'lat')::double precision,(x.location->>'lon')::double precision,'golfmoji',x."courseID",x."venueID"::uuid,x.country,x.city,x.region,x.source,x.location
      FROM jsonb_to_recordset($1::jsonb) AS x("courseID" text,"venueID" text,"displayName" text,"courseType" text,city text,region text,country text,"countryCode" text,source jsonb,location jsonb)
      ON CONFLICT(release_id,place_id) DO UPDATE SET place_id=EXCLUDED.place_id WHERE attractions.venue_id=EXCLUDED.venue_id AND attractions.source_app='golfmoji' AND attractions.source_course_id=EXCLUDED.source_course_id`,[JSON.stringify(venueRows),releaseID]);
    requireValue(venues.rowCount===input.venues.length,'place row conflict');
    const factRows=input.facts.filter(f=>f.website||f.contact||f.graphicEvidence);
    const facts=await client.query(`INSERT INTO cardoncue_research.venue_official_facts (release_id,venue_id,website,contact,graphic_evidence)
      SELECT $2,x."venueID"::uuid,x.website,x.contact,x."graphicEvidence"
      FROM jsonb_to_recordset($1::jsonb) AS x("venueID" text,website jsonb,contact jsonb,"graphicEvidence" jsonb)
      ON CONFLICT(release_id,venue_id) DO UPDATE SET venue_id=EXCLUDED.venue_id
      WHERE venue_official_facts.website IS NOT DISTINCT FROM EXCLUDED.website AND venue_official_facts.contact IS NOT DISTINCT FROM EXCLUDED.contact AND venue_official_facts.graphic_evidence IS NOT DISTINCT FROM EXCLUDED.graphic_evidence`,[JSON.stringify(factRows),releaseID]);
    requireValue(facts.rowCount===factRows.length,'existing release fact mismatch');
    const candidates=await client.query(`INSERT INTO cardoncue_research.venue_graphic_candidates (venue_id,image_url,evidence)
      SELECT (x->>'venueID')::uuid,x->>'imageURL',x - 'courseID' - 'venueID' - 'rightsStatus' FROM jsonb_array_elements($1::jsonb) x
      ON CONFLICT(venue_id,image_url) DO UPDATE SET evidence=EXCLUDED.evidence,updated_at=now()
      WHERE venue_graphic_candidates.rights_status='unconfirmed' AND EXCLUDED.evidence->>'observedDate'>=venue_graphic_candidates.evidence->>'observedDate'`,[JSON.stringify(input.graphicCandidates)]);
    const links=input.facts.filter(f=>f.canonicalBrand).map(f=>({venueID:f.venueID,...f.canonicalBrand}));
    if(links.length){const linked=await client.query(`INSERT INTO cardoncue_research.venue_brand_links(venue_id,brand_id,source_url,reviewed_on)
      SELECT x."venueID"::uuid,b.id,x."sourceURL",x."reviewedOn"::date FROM jsonb_to_recordset($1::jsonb) AS x("venueID" text,"brandID" text,"sourceURL" text,"reviewedOn" text)
      JOIN public.brands b ON b.id=x."brandID"::uuid AND b.verified=true
      ON CONFLICT(venue_id) DO UPDATE SET source_url=EXCLUDED.source_url,reviewed_on=EXCLUDED.reviewed_on
      WHERE venue_brand_links.brand_id=EXCLUDED.brand_id`,[JSON.stringify(links)]);requireValue(linked.rowCount===links.length,'unverified brand or conflicting reviewed link');}
    await client.query('COMMIT');return {releaseID,revision,venues:venues.rowCount,facts:facts.rowCount,graphicCandidateUpdates:candidates.rowCount,reviewedBrandLinks:links.length};
  }catch(error){await client.query('ROLLBACK');throw error;}
}
