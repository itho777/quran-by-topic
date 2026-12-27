# tafsir-web-search — deployed worker v7

The Cloudflare Worker behind `https://tafsir-web-search.wandering-flower-6702.workers.dev/api/search`
(the search endpoint tafseer.id calls).

`hybrid-search-worker.js` in this directory is the **exact deployed artifact**,
pulled from the Cloudflare API and committed unmodified apart from a header
comment. It is an esbuild bundle (`__defProp`, `__name` helpers), not the
original authoring source — that source was never committed and is not on the
build machine.

## Version history on Cloudflare

| # | version id | uploaded (UTC) | etag | notes |
|---|---|---|---|---|
| 7 | `a1639a24-54d4-4183-8250-0b39c5e80862` | 2026-12-26T09:36:26Z | `c6c49997…` | **live, 100%** — this file |
| 6 | `6cef4cbe-d772-4e0a-af58-6df4ac81d6b5` | 2026-12-26T09:31:18Z | `c6c49997…` | same script, re-uploaded |
| 5 | `b3f802c1-c93b-4388-a504-22cc8df7b5ef` | 2026-11-25T14:20:10Z | `3088e274…` | older code, no keyword-first ladder |
| 4 | `6b991f43-260a-439e-993d-abb0094e84c2` | — | — | secret change, not a code deploy |
| 3 | `ed3be32c-2a12-42be-bab4-fddb4a4546fa` | — | — | secret change, not a code deploy |
| 2 | `af113518-baac-4ad7-b619-01ed3544fec9` | — | — | |
| 1 | `fefaaddf-c0da-42bc-ab6f-89c9602e03e4` | — | — | |

Version 7 is the one answering traffic. Versions 6 and 7 are byte-identical
(`etag c6c499970b6c19a044cbaab985b49f6c2d729541d61f045589e63cc235464e68`), so the
live behaviour is the one described below.

## What v7 does

The search ladder in `POST /api/search`, recorded here so the code can be read
without reverse-engineering the bundle:

1. `semantic` — Workers AI `@cf/baai/bge-m3` embedding → Supabase pgvector
   `match_hybrid_search`. Skipped when keyword mode was requested: a keyword
   answer never falls back sideways into semantic.
2. `meilisearch` — the `verses`/`hadiths` index via `MEILI_URL`. `keyword` mode
   starts here.
3. `algolia` — optional; reports `algolia_not_configured` when unset.
4. `basic_keyword` — last-resort Supabase scan.

Every rung that could not run is reported in `attempts[]` with a reason, and
`searchMode` is `null` when nothing answered — zero rows are never dressed up
as a result. Keyword mode with no lexical candidates returns 0 rows and does not
try semantic.

Matches `scripts/test_worker_ladder.mjs` in `itho777/hadeeth_id` (that harness
tests *this* worker; it currently lives in the other repo).

## Regenerating / verifying

Pull the live script again at any time:

```bash
source G:/tafseer_split/cf.env
curl -s -H "Authorization: Bearer $CLOUDFLARE_API_TOKEN" \
  "https://api.cloudflare.com/client/v4/accounts/$CLOUDFLARE_ACCOUNT_ID/workers/scripts/tafsir-web-search" \
  -o out.bin
# the response is a multipart wrapper: strip the leading headers and trailing boundary
```

Then run the ladder test against the pulled file before deploying anything.

## Deploying

```bash
source G:/tafseer_split/cf.env
cd workers/tafsir-web-search
npx wrangler deploy
```

Bindings on the live service: `AI` (Workers AI), `MEILI_KEY` + `MEILI_URL`
(secrets), `MEILI_INDEX` (env), `SUPABASE_URL` + `SUPABASE_ANON_KEY`
(plain text), `ALGOLIA_*` (may be unset).
