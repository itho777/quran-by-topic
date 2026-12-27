/**
 * DEPLOYED ARTIFACT — not hand-written source.
 *
 * This is the exact script Cloudflare runs for the `tafsir-web-search` Worker,
 * pulled from the API and committed as-is so the live code has a home:
 *
 *   account   north-america (CLOUDFLARE_ACCOUNT_ID in G:/tafseer_split/cf.env)
 *   service   tafsir-web-search
 *   version   7   (ID a1639a24-54d4-4183-8250-0b39c5e80862)
 *   deployed  2026-12-26T09:36:27Z, 100% of traffic
 *   etag      c6c499970b6c19a044cbaab985b49f6c2d729541d61f045589e63cc235464e68
 *   bytes     13376 (esbuild bundle of hybrid-search-worker.js)
 *
 * Version 6 (6cef4cbe-d772-4e0a-af58-6df4ac81d6b5, uploaded 09:31:18Z) carries
 * the same etag: it is the same script re-uploaded. Version 5 and earlier
 * (etag 3088e274607fcbde…) are older code and do not contain the keyword-first
 * ladder or the gibberish guard.
 *
 * The original authoring source was never committed and is not on this machine.
 * Treat this file as the reference copy, not as the place to edit: a clean
 * rewrite would be better than patching a bundle. If you edit it, note that
 * `wrangler deploy` from here would replace the deployed version — verify with
 * scripts/test_worker_ladder.mjs against the running script before deploying.
 *
 * Bindings needed (from the deployed service's settings):
 *   AI              [ai] binding — @cf/baai/bge-m3
 *   MEILI_KEY       secret_text
 *   MEILI_URL       secret_text
 *   MEILI_INDEX     (env var, optional)
 *   SUPABASE_URL    plain_text  https://zgeygoclduqotqveperx.supabase.co
 *   SUPABASE_ANON_KEY plain_text (see repo secrets / G:/tafseer_split)
 *   ALGOLIA_APP_ID / ALGOLIA_INDEX / ALGOLIA_SEARCH_KEY (bindings, may be unset)
 * compatibility_date 2024-08-01, compatibility_flags []
 */
var __defProp = Object.defineProperty;
var __name = (target, value) => __defProp(target, "name", { value, configurable: true });

// hybrid-search-worker.js
var SUPABASE_TIMEOUT_MS = 8e3;
var MEILI_TIMEOUT_MS = 3500;
var ALGOLIA_TIMEOUT_MS = 3e3;
var PROVIDER = {
  semantic: "Cloudflare Workers AI bge-m3 + Supabase pgvector",
  meilisearch: "Meilisearch",
  algolia: "Algolia",
  basic_keyword: "Supabase keyword match"
};
var LABEL = {
  semantic: "Semantic",
  meilisearch: "Keyword (Meilisearch)",
  algolia: "Keyword (Algolia)",
  basic_keyword: "Basic keyword"
};
var KIND_BY_OPTION = {
  quran: "quran",
  trans: "translations",
  tafsir: "tafsirs",
  nuzul: "asbabun_nuzul",
  translit: "transliterations"
};
function corsHeaders() {
  return {
    "Access-Control-Allow-Origin": "*",
    "Access-Control-Allow-Methods": "POST, OPTIONS",
    "Access-Control-Allow-Headers": "Content-Type",
    "Access-Control-Max-Age": "86400"
  };
}
__name(corsHeaders, "corsHeaders");
function jsonResponse(payload, status = 200) {
  return new Response(JSON.stringify(payload), {
    status,
    headers: {
      "Content-Type": "application/json",
      "Cache-Control": "public, max-age=60, s-maxage=300",
      ...corsHeaders()
    }
  });
}
__name(jsonResponse, "jsonResponse");
async function withTimeout(fn, timeoutMs) {
  const ctrl = new AbortController();
  const tid = setTimeout(() => ctrl.abort(), timeoutMs);
  try {
    return await fn(ctrl.signal);
  } finally {
    clearTimeout(tid);
  }
}
__name(withTimeout, "withTimeout");
async function supabaseRpc(env, fn, params, timeoutMs = SUPABASE_TIMEOUT_MS) {
  return withTimeout(async (signal) => {
    const res = await fetch(`${env.SUPABASE_URL}/rest/v1/rpc/${fn}`, {
      method: "POST",
      headers: {
        apikey: env.SUPABASE_ANON_KEY,
        Authorization: `Bearer ${env.SUPABASE_ANON_KEY}`,
        "Content-Type": "application/json"
      },
      body: JSON.stringify(params),
      signal
    });
    if (!res.ok) {
      throw new Error(`RPC ${fn} HTTP ${res.status}: ${(await res.text()).slice(0, 200)}`);
    }
    return res.json();
  }, timeoutMs);
}
__name(supabaseRpc, "supabaseRpc");
function normalizeHybridRows(rows, lang) {
  if (!Array.isArray(rows)) return [];
  return rows.map((r) => ({
    verse_key: r.verse_key,
    text_ar: r.text_ar || "",
    translation_text: r.translation_text || "",
    source_id: r.source_id || "",
    kind: "verse",
    lang: lang || "",
    score: typeof r.score === "number" ? r.score : 0,
    snippets: []
  }));
}
__name(normalizeHybridRows, "normalizeHybridRows");
async function trySemantic(env, ctx) {
  const vec = await ctx.ensureVector();
  if (!vec) {
    return { status: "skipped", reason: ctx.aiError || "embedding_unavailable" };
  }
  const rows = await supabaseRpc(env, "match_hybrid_search", {
    p_query_text: ctx.queryText,
    p_query_embedding: vec,
    p_target_lang: ctx.lang,
    p_match_count: ctx.limit,
    p_full_text_weight: 0,
    p_semantic_weight: 1
  });
  const results = normalizeHybridRows(rows, ctx.lang);
  return { status: results.length ? "ok" : "empty", results };
}
__name(trySemantic, "trySemantic");
function meiliFilter(options) {
  const opts = options || {};
  const lang = opts.lang === "id" || opts.lang === "en" ? opts.lang : null;
  const clauses = [];
  for (const key of Object.keys(KIND_BY_OPTION)) {
    if (!opts[key]) continue;
    const kind = KIND_BY_OPTION[key];
    if (kind === "quran" || kind === "transliterations") {
      clauses.push(`(kind = "${kind}")`);
      continue;
    }
    clauses.push(lang ? `(kind = "${kind}" AND lang = "${lang}")` : `(kind = "${kind}")`);
  }
  return clauses.join(" OR ");
}
__name(meiliFilter, "meiliFilter");
async function meiliQuery(env, ctx, matchingStrategy) {
  const index = env.MEILI_INDEX || "verses";
  const body = {
    q: ctx.queryText,
    limit: Math.min(ctx.limit * 4, 100),
    matchingStrategy,
    attributesToHighlight: ["text"],
    attributesToCrop: ["text"],
    cropLength: 40
  };
  const filter = meiliFilter(ctx.options);
  if (filter) body.filter = filter;
  const payload = await withTimeout(async (signal) => {
    const res = await fetch(`${env.MEILI_URL.replace(/\/$/, "")}/indexes/${index}/search`, {
      method: "POST",
      headers: {
        Authorization: `Bearer ${env.MEILI_KEY}`,
        "Content-Type": "application/json"
      },
      body: JSON.stringify(body),
      signal
    });
    if (!res.ok) throw new Error(`Meilisearch HTTP ${res.status}`);
    return res.json();
  }, MEILI_TIMEOUT_MS);
  return Array.isArray(payload?.hits) ? payload.hits : [];
}
__name(meiliQuery, "meiliQuery");
function stripTags(html) {
  return String(html || "").replace(/<mark[^>]*>/gi, "").replace(/<\/mark>/gi, "").replace(/<[^>]+>/g, "");
}
__name(stripTags, "stripTags");
function collapseMeiliHits(hits, limit) {
  const order = [];
  const byVerse = /* @__PURE__ */ new Map();
  for (const h of hits) {
    const verse = typeof h?.verse === "string" ? h.verse : "";
    if (!verse.includes(":")) continue;
    let row = byVerse.get(verse);
    if (!row) {
      if (order.length >= limit) continue;
      row = {
        verse_key: verse,
        text_ar: "",
        translation_text: "",
        source_id: "",
        kind: "",
        lang: "",
        score: 1 / (60 + order.length + 1),
        snippets: []
      };
      byVerse.set(verse, row);
      order.push(row);
    }
    const kind = h.kind || "";
    const text = stripTags(h._formatted?.text || h.text || "");
    if (kind === "quran" && !row.text_ar) row.text_ar = text;
    if (!row.kind) row.kind = kind;
    if (!row.lang) row.lang = h.lang || "";
    if (!row.source_id && h.source) row.source_id = h.source;
    if (!row.translation_text && kind !== "quran" && text) row.translation_text = text;
    if (row.snippets.length < 3 && text && kind !== "quran") {
      row.snippets.push({ text, kind, source: h.source || "", lang: h.lang || "" });
    }
  }
  return order;
}
__name(collapseMeiliHits, "collapseMeiliHits");
async function tryMeilisearch(env, ctx) {
  if (!env.MEILI_URL || !env.MEILI_KEY) {
    return { status: "skipped", reason: "meilisearch_not_configured" };
  }
  let strategy = "all";
  let hits = await meiliQuery(env, ctx, strategy);
  const hasArabic = /[\u0600-\u06ff]/.test(ctx.queryText);
  if (!hits.length && !hasArabic && ctx.queryText.split(/\s+/).length > 1) {
    strategy = "frequency";
    hits = await meiliQuery(env, ctx, strategy);
  }
  const results = collapseMeiliHits(hits, ctx.limit);
  return {
    status: results.length ? "ok" : "empty",
    results,
    reason: results.length ? null : `meilisearch_no_hits:${strategy}`
  };
}
__name(tryMeilisearch, "tryMeilisearch");
async function tryAlgolia(env, ctx) {
  if (!env.ALGOLIA_APP_ID || !env.ALGOLIA_SEARCH_KEY || !env.ALGOLIA_INDEX) {
    return { status: "skipped", reason: "algolia_not_configured" };
  }
  const payload = await withTimeout(async (signal) => {
    const res = await fetch(
      `https://${env.ALGOLIA_APP_ID}-dsn.algolia.net/1/indexes/${env.ALGOLIA_INDEX}/query`,
      {
        method: "POST",
        headers: {
          "X-Algolia-Application-Id": env.ALGOLIA_APP_ID,
          "X-Algolia-API-Key": env.ALGOLIA_SEARCH_KEY,
          "Content-Type": "application/json"
        },
        body: JSON.stringify({ query: ctx.queryText, hitsPerPage: ctx.limit }),
        signal
      }
    );
    if (!res.ok) throw new Error(`Algolia HTTP ${res.status}`);
    return res.json();
  }, ALGOLIA_TIMEOUT_MS);
  const hits = Array.isArray(payload?.hits) ? payload.hits : [];
  const results = hits.map((h, i) => ({
    verse_key: h.verse_key || h.verseKey || h.objectID,
    text_ar: h.text_ar || h.textAr || "",
    translation_text: h.translation_text || h.translation || h.text || "",
    source_id: h.source_id || h.sourceId || "algolia",
    kind: h.kind || "verse",
    lang: h.lang || ctx.lang,
    score: typeof h._score === "number" ? h._score : 1 / (60 + i + 1),
    snippets: []
  }));
  return { status: results.length ? "ok" : "empty", results };
}
__name(tryAlgolia, "tryAlgolia");
async function tryBasicKeyword(env, ctx) {
  const rows = await supabaseRpc(env, "search_verses", {
    p_query: ctx.queryText,
    p_lang_code: ctx.lang,
    p_result_limit: ctx.limit,
    p_offset_val: 0
  });
  const results = Array.isArray(rows) ? rows.map((r, i) => ({
    verse_key: r.verse_key,
    text_ar: r.text_ar || "",
    translation_text: r.translation_text || r.text_trans || "",
    source_id: r.match_note || "translation",
    kind: "verse",
    lang: ctx.lang,
    score: 1 / (60 + i + 1),
    snippets: []
  })) : [];
  return { status: results.length ? "ok" : "empty", results };
}
__name(tryBasicKeyword, "tryBasicKeyword");
var RUNGS = {
  semantic: trySemantic,
  meilisearch: tryMeilisearch,
  algolia: tryAlgolia,
  basic_keyword: tryBasicKeyword
};
var LADDERS = {
  semantic: ["semantic", "meilisearch", "algolia", "basic_keyword"],
  keyword: ["meilisearch", "algolia", "basic_keyword"]
};
function ladderFor(mode) {
  return LADDERS[mode === "keyword" ? "keyword" : "semantic"];
}
__name(ladderFor, "ladderFor");
var hybrid_search_worker_default = {
  async fetch(request, env) {
    if (request.method === "OPTIONS") {
      return new Response(null, { status: 204, headers: corsHeaders() });
    }
    if (request.method !== "POST") {
      return jsonResponse({ error: "Method not allowed" }, 405);
    }
    try {
      const body = await request.json();
      const queryText = (body.query || "").trim();
      const targetLang = body.lang || "id";
      const limit = Math.min(body.limit || 20, 50);
      const requestedMode = body.mode === "keyword" ? "keyword" : "semantic";
      const options = body.options && typeof body.options === "object" ? body.options : null;
      if (!queryText) {
        return jsonResponse({ error: "query is required" }, 400);
      }
      const ctx = {
        queryText,
        lang: targetLang,
        limit,
        options,
        queryVector: null,
        aiError: null,
        aiMs: 0,
        _vectorTried: false,
        // Lazy: a Meilisearch answer must not spend a Workers AI neuron.
        ensureVector: /* @__PURE__ */ __name(async function() {
          if (this.queryVector || this._vectorTried) return this.queryVector;
          this._vectorTried = true;
          if (!env.AI) {
            this.aiError = "workers_ai_binding_missing";
            return null;
          }
          const startedAt = Date.now();
          try {
            const out = await env.AI.run("@cf/baai/bge-m3", { text: [this.queryText] });
            const vec = out?.data?.[0] ?? null;
            if (Array.isArray(vec) && vec.length === 1024) {
              this.queryVector = vec;
              this.aiError = null;
            } else {
              this.aiError = "embedding_dimension_mismatch";
            }
          } catch (err) {
            this.aiError = `embedding_failed: ${err.message}`;
          } finally {
            this.aiMs = Date.now() - startedAt;
          }
          return this.queryVector;
        }, "ensureVector")
      };
      const attempts = [];
      let results = [];
      let method = null;
      for (const rung of ladderFor(requestedMode)) {
        const started = Date.now();
        let outcome;
        try {
          outcome = await RUNGS[rung](env, ctx);
        } catch (err) {
          outcome = { status: "error", reason: err.message };
        }
        const ms = Date.now() - started;
        attempts.push({
          method: rung,
          provider: PROVIDER[rung],
          status: outcome.status,
          reason: outcome.reason || null,
          ms,
          rows: outcome.results ? outcome.results.length : 0
        });
        if (outcome.status === "ok") {
          results = outcome.results;
          method = rung;
          break;
        }
      }
      const failedBefore = attempts.filter((a) => a.method !== method && a.status !== "ok");
      const notice = method ? failedBefore.length ? `${LABEL[method]} results \u2014 ${failedBefore.map((a) => `${LABEL[a.method]} unavailable (${a.reason || a.status})`).join(", ")}` : null : "No results from any search method";
      return jsonResponse({
        success: true,
        query: queryText,
        lang: targetLang,
        requestedMode,
        searchMode: method,
        searchMethod: method,
        searchLabel: method ? LABEL[method] : null,
        searchProvider: method ? PROVIDER[method] : null,
        fellBack: method !== null && method !== requestedMode && LABEL[method] !== "Keyword (Meilisearch)",
        vectorGenerated: ctx.queryVector !== null,
        aiError: ctx.aiError,
        aiMs: ctx.aiMs,
        attempts,
        notice,
        total: results.length,
        results
      });
    } catch (err) {
      return jsonResponse({ error: "Internal error", message: err.message }, 500);
    }
  }
};
export {
  hybrid_search_worker_default as default
};
//# sourceMappingURL=hybrid-search-worker.js.map
