import bundled from '../../data/brand-catalog/cardoncue-nl.json';
import appearanceProfiles from '../../data/brand-catalog/cardoncue-nl-appearance-profiles.json';
import reviewedArtwork from '../../data/brand-catalog/reviewed-issuer-artwork.json';
import { publicationWithIssuerArtwork } from './appearance-profiles.mjs';
import { makePublication } from './publication.mjs';

const baseline = makePublication(bundled);
const stylesOnly = makePublication({
  ...bundled,
  reviewedOn: '2026-12-02',
  manifestRevision: 2,
  appearanceProfiles,
});
export const currentPublication = publicationWithIssuerArtwork(bundled, appearanceProfiles, reviewedArtwork);
export const publishedSnapshots = [currentPublication, stylesOnly, baseline];
