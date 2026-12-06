import { makePublication } from './publication.mjs';

const categoryGlyphs = {
  gym: 'fitness',
  loyalty: 'shopping-bag',
  membership: 'membership',
};

const specializedGlyphs = {
  costco: 'grocery-cart',
  safeway: 'grocery-basket',
  starbucks: 'coffee',
  dunkin: 'coffee',
  peetscoffee: 'coffee',
  thecoffeebeantealeaf: 'coffee',
  cariboucoffee: 'coffee',
  amctheatres: 'ticket',
  regalcinemas: 'ticket',
  cinemark: 'ticket',
  alamodrafthouse: 'ticket',
};

const programLabels = {
  costco: ['Costco Wholesale'], // https://www.costco.com/f/-/join-costco
  safeway: ['Safeway Club', 'Safeway Club Card', 'Safeway for U'], // https://www.safeway.com/faq/foru.html
  starbucks: ['Starbucks Rewards', 'Starbucks Card'], // https://www.starbucks.com/terms/rewards
  rei: ['REI Co-op', 'REI Co-op Membership'], // https://www.rei.com/membership
  amctheatres: ['AMC Stubs'], // https://www.amctheatres.com/faqs/amc-stubs
};

const issuerStyleIDs = {
  chuckecheese: 'chuck-e-cheese',
  elitchgardens: 'elitch-gardens',
};

const aliases = labels => labels.map(label => ({ label, market: null }));

// Styles for public labels only. These IDs are app-specific and do not identify registry records.
function cardOnCueAppearanceProfiles(legacy, issuerSeed) {
  const registryStyles = legacy.brands
    .filter(entry => /^[a-z0-9]+$/.test(entry.name) && /\p{L}/u.test(entry.displayName))
    .map(entry => ({
      id: entry.name,
      displayName: entry.displayName,
      aliases: aliases(programLabels[entry.name] ?? []),
      appearance: { glyphRole: specializedGlyphs[entry.name] ?? categoryGlyphs[entry.category] ?? 'membership' },
    }));

  const issuerStyles = issuerSeed.issuers
    .filter(issuer => issuer.status === 'ready_for_canonical_upsert')
    .map(issuer => ({
      id: issuerStyleIDs[issuer.canonicalName] ?? issuer.canonicalName,
      displayName: issuer.displayName,
      aliases: aliases(issuer.aliases),
      appearance: issuer.appearance,
    }));

  return [
    {
      id: 'albert-heijn',
      displayName: 'Albert Heijn',
      aliases: aliases(['Albert Heijn Bonuskaart', 'AH Bonuskaart', 'Albert Heijn Bonus', 'AH Bonus', 'Albert Heijn to Go', 'AH to Go']),
      appearance: { accent: { background: '#0079B5', foreground: '#FFFFFF' }, glyphRole: 'grocery-cart', typographyToken: 'system-rounded' },
    },
    {
      id: 'lidl',
      displayName: 'Lidl',
      aliases: aliases(['Lidl Plus', 'Lidl Plus Card', 'Lidl Plus Kaart']),
      appearance: { accent: { background: '#0055A4', foreground: '#FFFFFF' }, glyphRole: 'grocery-basket' },
    },
    ...issuerStyles,
    ...registryStyles,
  ];
}

export function currentCardOnCuePublication(baseline, legacy, issuerSeed) {
  return makePublication({
    ...baseline,
    manifestRevision: 2,
    reviewedOn: '2026-12-02',
    appearanceProfiles: cardOnCueAppearanceProfiles(legacy, issuerSeed),
  });
}
