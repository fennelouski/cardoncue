import assert from 'node:assert/strict';
import test from 'node:test';
import { createArtworkWorker, validatePlaceholders } from '../../lib/attractions/artwork.mjs';

const place = { id: '08examplevenue1234', name: 'Example Gardens', country: 'US',
  group: 'theme_parks', category: 'amusement_park', locality: 'Denver', website: 'https://www.example.com' };
const placeholder = index => ({ id: 'placeholder-' + index, description: 'Amusement park illustration ' + index,
  categories: ['theme_parks'], sourceURL: `https://media.example.com/${index}.png` });

test('Decisions chooses an approved placeholder from a catalog with 255 entries', async () => {
  const catalog = Array.from({ length: 255 }, (_, index) => placeholder(index));
  const worker = createArtworkWorker({ apiKey: 'stub', fetcher: async (url, init) => {
    assert.equal(url, 'https://api.openai.com/v1/decisions');
    const body = JSON.parse(init.body);
    assert.equal(body.model, 'gpt-6-luna');
    assert.equal(body.questions[0].choices.length, 255);
    assert.equal(body.questions[0].choices[254].value, 'placeholder-254');
    return Response.json({ answers: [{ name: 'placeholder', type: 'choice', choice: 'placeholder-254' }] });
  } });
  assert.deepEqual(await worker.choose(place, catalog), { image: catalog[254], method: 'decisions' });
});

test('rejects too many, duplicate, or invalid placeholders and unknown decision IDs', async () => {
  assert.throws(() => validatePlaceholders(Array.from({ length: 256 }, (_, i) => placeholder(i))));
  assert.throws(() => validatePlaceholders([placeholder(1), placeholder(1)]));
  assert.throws(() => validatePlaceholders([{ ...placeholder(1), sourceURL: 'file:///tmp/logo.png' }]));
  const worker = createArtworkWorker({ apiKey: 'stub', fetcher: async () =>
    Response.json({ answers: [{ name: 'placeholder', type: 'choice', choice: 'unknown' }] }) });
  await assert.rejects(worker.choose(place, [placeholder(1), placeholder(2)]), /unknown placeholder/);
  const offline = createArtworkWorker({ fetcher: () => assert.fail('Unexpected network request') });
  assert.deepEqual(await offline.choose(place, [placeholder(1)]), { image: placeholder(1), method: 'category' });
});

test('uses search provenance and Wikimedia metadata without approving a photo', async () => {
  const file = 'https://commons.wikimedia.org/wiki/File:Example_Gardens.jpg';
  const official = 'https://example.com/gallery';
  const imageURL = 'https://upload.wikimedia.org/example/640px-Example_Gardens.jpg';
  const worker = createArtworkWorker({ apiKey: 'stub', searchModel: 'fixture-model', fetcher: async (url, init) => {
    if (url === 'https://api.openai.com/v1/responses') {
      const body = JSON.parse(init.body);
      assert.deepEqual(body.tools[0].filters.allowed_domains, ['commons.wikimedia.org', 'example.com']);
      assert.equal(body.store, false);
      return Response.json({ status: 'completed', output: [
        { type: 'web_search_call', status: 'completed', action: { sources: [
          { url: file }, { url: official }, { url: 'https://example.com.attacker.invalid/other' },
          { url: 'https://commons.wikimedia.org/wiki/Category:Other' },
        ] } },
        { type: 'message', content: [{ type: 'output_text',
          annotations: [{ type: 'url_citation', url: file }] }] },
      ] });
    }
    const endpoint = new URL(url);
    assert.equal(endpoint.hostname, 'commons.wikimedia.org');
    assert.equal(endpoint.searchParams.get('titles'), 'File:Example Gardens.jpg');
    return Response.json({ query: { pages: [{ title: 'File:Example Gardens.jpg', imageinfo: [{
      mime: 'image/jpeg', thumburl: imageURL,
      extmetadata: { LicenseUrl: { value: 'https://creativecommons.org/licenses/by/4.0/' } },
    }] }] } });
  } });
  const [photo, operator] = await worker.search(place);
  assert.equal(photo.imageURL, imageURL);
  assert.equal(photo.reviewStatus, 'candidate');
  assert.deepEqual(operator, { sourceURL: official, source: 'venue_website', reviewStatus: 'candidate' });
});
