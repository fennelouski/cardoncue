CREATE SCHEMA IF NOT EXISTS cardoncue_research;

CREATE TABLE IF NOT EXISTS cardoncue_research.us_theme_park_releases (
  revision TEXT PRIMARY KEY CHECK (revision ~ '^[a-f0-9]{64}$'),
  source_date DATE NOT NULL,
  manifest JSONB NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  published_at TIMESTAMPTZ,
  manifest_version TEXT
);

CREATE TABLE IF NOT EXISTS cardoncue_research.us_theme_parks (
  revision TEXT NOT NULL REFERENCES cardoncue_research.us_theme_park_releases(revision),
  park_id TEXT NOT NULL,
  name TEXT NOT NULL CHECK (name <> ''),
  state TEXT NOT NULL CHECK (state IN (
    'AK','AL','AR','AS','AZ','CA','CO','CT','DC','DE','FL','GA','GU','HI','IA','ID','IL','IN','KS','KY',
    'LA','MA','MD','ME','MI','MN','MO','MP','MS','MT','NC','ND','NE','NH','NJ','NM','NV','NY','OH','OK',
    'OR','PA','PR','RI','SC','SD','TN','TX','UT','VA','VI','VT','WA','WI','WV','WY'
  )),
  city TEXT,
  street_address TEXT,
  postal_code TEXT,
  latitude DOUBLE PRECISION NOT NULL CHECK (latitude BETWEEN -90 AND 90),
  longitude DOUBLE PRECISION NOT NULL CHECK (longitude BETWEEN -180 AND 180),
  website TEXT,
  operating_status TEXT NOT NULL CHECK (operating_status IN ('open', 'seasonal', 'unconfirmed')),
  related_issuer_id TEXT CHECK (related_issuer_id ~ '^US-[0-9]{4}$'),
  sources JSONB NOT NULL CHECK (jsonb_typeof(sources) = 'array' AND jsonb_array_length(sources) > 0),
  PRIMARY KEY (revision, park_id)
);

CREATE INDEX IF NOT EXISTS us_theme_parks_state_idx
  ON cardoncue_research.us_theme_parks(revision, state, name);

CREATE OR REPLACE VIEW cardoncue_research.current_us_theme_parks AS
  SELECT park.*
  FROM cardoncue_research.us_theme_parks park
  JOIN (
    SELECT revision FROM cardoncue_research.us_theme_park_releases
    WHERE published_at IS NOT NULL
    ORDER BY published_at DESC, revision DESC
    LIMIT 1
  ) active USING (revision);
