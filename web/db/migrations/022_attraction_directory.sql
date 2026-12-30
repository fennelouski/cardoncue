CREATE SCHEMA IF NOT EXISTS cardoncue_research;

CREATE TABLE IF NOT EXISTS cardoncue_research.attraction_releases (
    release_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    revision text NOT NULL UNIQUE,
    source_date date NOT NULL,
    manifest jsonb NOT NULL,
    manifest_version text,
    published_at timestamptz
);

CREATE TABLE IF NOT EXISTS cardoncue_research.attractions (
    release_id bigint NOT NULL REFERENCES cardoncue_research.attraction_releases(release_id),
    place_id text NOT NULL,
    country text NOT NULL CHECK (country ~ '^[A-Z]{2}$'),
    venue_group text NOT NULL,
    name text NOT NULL,
    latitude double precision NOT NULL CHECK (latitude BETWEEN -90 AND 90),
    longitude double precision NOT NULL CHECK (longitude BETWEEN -180 AND 180),
    PRIMARY KEY (release_id, place_id)
);

CREATE INDEX IF NOT EXISTS attraction_lookup
    ON cardoncue_research.attractions (release_id, country, lower(name) text_pattern_ops);

CREATE OR REPLACE VIEW cardoncue_research.current_attractions AS
    SELECT r.revision, a.place_id, a.country, a.venue_group, a.name, a.latitude, a.longitude
    FROM cardoncue_research.attractions AS a
    JOIN (
        SELECT release_id, revision FROM cardoncue_research.attraction_releases
        WHERE published_at IS NOT NULL
        ORDER BY published_at DESC, release_id DESC LIMIT 1
    ) AS r USING (release_id);
