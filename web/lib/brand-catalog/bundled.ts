import bundled from '../../data/brand-catalog/cardoncue-nl.json';
import { makePublication } from './publication.mjs';

export const currentPublication = makePublication(bundled);
// Future releases must retain prior published artifacts by adding them here or moving to static storage.
export const publishedSnapshots = [currentPublication];
