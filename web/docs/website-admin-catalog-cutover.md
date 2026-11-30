# CardOnCue catalog on Nathan's website

Current state, November 30: iOS + macOS use `https://cardoncue.nathanfennel.com/api`; its public catalog origin already uses that host. The domain is not an admin integration. CardOnCue's legacy admin uses Clerk. The main website's `/admin` checks its own NextAuth server session and exact `admin` role (not photo moderators). These sessions are not interchangeable.

## Before enabling the new entry point

- Put brand management under the website's existing admin, behind its exact server-side role check on every read and mutation. Keep the browser session on the main website; the native app must never get an admin token, database URL, or private brand fields.
- Keep the existing CardOnCue registry and IDs. Give the website backend narrowly scoped access to public brand identity/appearance management on that registry, not app data or other website tables. Don't copy the database or remove the legacy admin gate before the new path passes a real access test. Don't broaden either service's login or share NextAuth cookies across the domain.
- Preview both seed files against existing canonical names, known aliases, website host **and issuer location**. Many government sites serve more than one organization; hostname alone is not a unique ID. Preserve existing canonical IDs, logos, assets, and disputed aliases. Preserve the separation between a library-card issuer and a branch or reciprocal borrowing partner. Only create or update rows from the vetted allowlist; return exact per-row results.
- Use the canonical ID crosswalk to publish reviewed styles. The checked-in Netherlands manifest remains unchanged; a US manifest may be added after it has real IDs. The native catalog client stays read-only. Original gift/pass values, barcodes and holder names never enter either seed or the admin import.

## Acceptance before claiming the cutover

1. A signed-out browser and a signed-in non-admin cannot list, preview, or write records. A website administrator can preview using the existing website login, without a second Clerk sign-in.
2. Apply the same dry-run/import twice and verify no second insert, canonical IDs preserved, and previous assets unchanged. Read exact private admin and public projection results separately.
3. Fetch immutable US catalog bytes from the CardOnCue hostname and verify manifest digest, region-qualified alias handling and independent Netherlands behavior. The same typography remains available offline after a good catalog fetch; a corrupt or unreachable feed does not replace trusted data.
4. Verify physical-device rendering with both a known qualified Colorado issuer and an unqualified, ambiguous Louisville title. Do not replace an actual saved card or treat residence as proof of issuer.

Current code and tests prepare only the researched data and public projection rules. No admin authorization changes, secret configuration, publishing or live schema/data changes are part of the seed.
