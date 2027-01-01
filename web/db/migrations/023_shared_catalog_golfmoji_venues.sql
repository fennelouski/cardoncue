-- Extend the EXISTING shared place directory (022), not a parallel venue registry.
-- Legacy attraction release published_at remains the sole legacy activation flag. Golfmoji
-- uses profile_published_at so even old attraction publishers cannot displace their own view.
ALTER TABLE cardoncue_research.attraction_releases
  ADD COLUMN IF NOT EXISTS profile text NOT NULL DEFAULT 'attractions',
  ADD COLUMN IF NOT EXISTS profile_published_at timestamptz;
ALTER TABLE cardoncue_research.attractions
  ADD COLUMN IF NOT EXISTS source_app text NOT NULL DEFAULT 'attractions',
  ADD COLUMN IF NOT EXISTS source_course_id text,
  ADD COLUMN IF NOT EXISTS venue_id uuid,
  ADD COLUMN IF NOT EXISTS country_label text,
  ADD COLUMN IF NOT EXISTS city text,
  ADD COLUMN IF NOT EXISTS region text,
  ADD COLUMN IF NOT EXISTS source_evidence jsonb,
  ADD COLUMN IF NOT EXISTS location_evidence jsonb;
-- Golf sources may lack exact coordinates or an unambiguous ISO country. Do not invent them.
ALTER TABLE cardoncue_research.attractions ALTER COLUMN country DROP NOT NULL;
ALTER TABLE cardoncue_research.attractions ALTER COLUMN latitude DROP NOT NULL;
ALTER TABLE cardoncue_research.attractions ALTER COLUMN longitude DROP NOT NULL;
ALTER TABLE cardoncue_research.attractions DROP CONSTRAINT IF EXISTS legacy_required_location;
ALTER TABLE cardoncue_research.attractions ADD CONSTRAINT legacy_required_location CHECK (
  source_app='golfmoji' OR (country IS NOT NULL AND latitude IS NOT NULL AND longitude IS NOT NULL));
ALTER TABLE cardoncue_research.attractions DROP CONSTRAINT IF EXISTS golfmoji_place_crosswalk_required;
ALTER TABLE cardoncue_research.attractions ADD CONSTRAINT golfmoji_place_crosswalk_required CHECK (
  source_app<>'golfmoji' OR (source_course_id IS NOT NULL AND venue_id IS NOT NULL AND source_evidence IS NOT NULL));
-- Immutable app IDs crosswalk only; descriptive venue facts live in the existing attractions table.
CREATE TABLE IF NOT EXISTS cardoncue_research.venue_crosswalk (
  source_app text NOT NULL,
  source_venue_id text NOT NULL,
  venue_id uuid UNIQUE NOT NULL,
  canonical_place_id text, -- Existing attraction ID only after explicit exact identity review; no name-only merge.
  PRIMARY KEY(source_app,source_venue_id)
);
CREATE UNIQUE INDEX IF NOT EXISTS golfmoji_release_course_id ON cardoncue_research.attractions(release_id,source_course_id) WHERE source_app='golfmoji';
CREATE TABLE IF NOT EXISTS cardoncue_research.venue_official_facts (
  release_id bigint NOT NULL REFERENCES cardoncue_research.attraction_releases(release_id),
  venue_id uuid NOT NULL REFERENCES cardoncue_research.venue_crosswalk(venue_id),
  website jsonb, contact jsonb, graphic_evidence jsonb,
  PRIMARY KEY(release_id,venue_id),
  CHECK(website IS NOT NULL OR contact IS NOT NULL OR graphic_evidence IS NOT NULL)
);
CREATE TABLE IF NOT EXISTS cardoncue_research.venue_graphic_candidates (
  venue_id uuid NOT NULL REFERENCES cardoncue_research.venue_crosswalk(venue_id),
  image_url text NOT NULL,
  evidence jsonb NOT NULL,
  rights_status text NOT NULL DEFAULT 'unconfirmed' CHECK(rights_status IN ('unconfirmed','held','approved','revoked')),
  updated_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY(venue_id,image_url)
);
CREATE TABLE IF NOT EXISTS cardoncue_research.venue_brand_links (
  venue_id uuid PRIMARY KEY REFERENCES cardoncue_research.venue_crosswalk(venue_id),
  brand_id uuid NOT NULL REFERENCES public.brands(id),
  source_url text NOT NULL,
  reviewed_on date NOT NULL
);
CREATE TABLE IF NOT EXISTS cardoncue_research.venue_asset_approvals (
  venue_id uuid PRIMARY KEY REFERENCES cardoncue_research.venue_crosswalk(venue_id),
  approved_asset jsonb NOT NULL,
  reviewed_on date NOT NULL,
  expires_on date NOT NULL CHECK(expires_on > reviewed_on)
);
CREATE INDEX IF NOT EXISTS venue_brand_link_lookup ON cardoncue_research.venue_brand_links(brand_id);
CREATE OR REPLACE VIEW cardoncue_research.current_golfmoji_venues AS
    SELECT r.revision, a.place_id,a.source_course_id,a.venue_id,a.name,a.venue_group,a.country,a.country_label,a.city,a.region,a.latitude,a.longitude,a.source_evidence,a.location_evidence
    FROM cardoncue_research.attractions AS a
    JOIN (
        SELECT release_id,revision FROM cardoncue_research.attraction_releases
        WHERE profile='golfmoji' AND profile_published_at IS NOT NULL
        ORDER BY profile_published_at DESC,release_id DESC LIMIT 1
    ) AS r USING(release_id) WHERE a.source_app='golfmoji';
-- Do not modify previous schema permissions, existing views, releases or brand rows.
REVOKE ALL ON cardoncue_research.venue_crosswalk, cardoncue_research.venue_official_facts,
  cardoncue_research.venue_graphic_candidates, cardoncue_research.venue_brand_links,
  cardoncue_research.venue_asset_approvals,cardoncue_research.current_golfmoji_venues FROM PUBLIC;
