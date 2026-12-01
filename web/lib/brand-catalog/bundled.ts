import bundled from '../../data/brand-catalog/cardoncue-nl.json';
import shared from '../../data/brand-catalog/cardoncue-global.json';
import { makePublication } from './publication.mjs';

export const currentPublication = makePublication(bundled);
// Future releases must retain prior published artifacts by adding them here or moving to static storage.
export const publishedSnapshots = [currentPublication];

// One current catalog for all clients. The prior NL artifact stays readable for old app builds.
export const sharedPublication = makePublication(shared);
export const sharedSnapshots = [sharedPublication];
