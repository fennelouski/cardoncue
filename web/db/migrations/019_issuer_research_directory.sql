-- The US research directory has its own release boundary. Canonical brands
-- remain in public.brands and merchant locations remain in the AWS snapshot.
CREATE SCHEMA IF NOT EXISTS cardoncue_research;

CREATE TABLE IF NOT EXISTS cardoncue_research.issuer_releases (
  revision TEXT PRIMARY KEY CHECK (revision ~ '^[a-f0-9]{64}$'),
  source_date DATE NOT NULL,
  manifest JSONB NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  published_at TIMESTAMPTZ
);

CREATE TABLE IF NOT EXISTS cardoncue_research.issuers (
  revision TEXT NOT NULL REFERENCES cardoncue_research.issuer_releases(revision),
  research_id TEXT NOT NULL CHECK (research_id ~ '^US-[0-9]{4}$'),
  canonical_brand_id UUID REFERENCES public.brands(id) ON DELETE SET NULL,
  status TEXT NOT NULL CHECK (status IN ('program-documented', 'issuer-research', 'operator-research')),
  issuer JSONB NOT NULL,
  review_evidence JSONB NOT NULL,
  PRIMARY KEY (revision, research_id)
);

CREATE INDEX IF NOT EXISTS issuer_research_canonical_idx
  ON cardoncue_research.issuers(canonical_brand_id)
  WHERE canonical_brand_id IS NOT NULL;
