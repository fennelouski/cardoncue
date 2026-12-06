import bundled from '../../data/brand-catalog/cardoncue-nl.json';
import appearanceProfiles from '../../data/brand-catalog/cardoncue-nl-appearance-profiles.json';
import { makePublication } from './publication.mjs';

const baseline = makePublication(bundled);
export const currentPublication = makePublication({
  ...bundled,
  reviewedOn: '2026-12-02',
  manifestRevision: 2,
  appearanceProfiles,
});
export const publishedSnapshots = [currentPublication, baseline];
