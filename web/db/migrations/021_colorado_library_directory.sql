CREATE SCHEMA IF NOT EXISTS cardoncue_research;

CREATE TABLE IF NOT EXISTS cardoncue_research.colorado_library_releases (
  revision TEXT PRIMARY KEY CHECK (revision ~ '^[a-f0-9]{64}$'),
  source_date DATE NOT NULL,
  manifest JSONB NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  published_at TIMESTAMPTZ,
  manifest_version TEXT
);

CREATE TABLE IF NOT EXISTS cardoncue_research.colorado_libraries (
  revision TEXT NOT NULL REFERENCES cardoncue_research.colorado_library_releases(revision),
  library_id TEXT NOT NULL,
  library JSONB NOT NULL CHECK (jsonb_typeof(library) = 'object'),
  PRIMARY KEY (revision, library_id),
  CHECK (library->>'id' = library_id),
  CHECK (library->>'state' = 'CO'),
  CHECK (library->>'type' IN ('public', 'academic', 'school', 'special'))
);

CREATE INDEX IF NOT EXISTS colorado_libraries_city_idx
  ON cardoncue_research.colorado_libraries (revision, (library->>'city'));

CREATE OR REPLACE VIEW cardoncue_research.current_colorado_libraries AS
  SELECT entry.*
  FROM cardoncue_research.colorado_libraries entry
  JOIN (
    SELECT revision FROM cardoncue_research.colorado_library_releases
    WHERE published_at IS NOT NULL
    ORDER BY published_at DESC, revision DESC
    LIMIT 1
  ) active USING (revision);

CREATE UNIQUE INDEX IF NOT EXISTS colorado_library_brand_locations_place_idx
  ON public.brand_locations (place_id)
  WHERE place_id LIKE 'cardoncue:colorado-library:%';
