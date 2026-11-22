# Bug: `time_range` makes `searxng_web_search` return zero results

**Status:** fixed — root cause: SearXNG/engine/config (no enabled general engine supports time filtering)
**Reported:** 2026-11-23
**Component:** `mcp-searxng` (`isokoliuk/mcp-searxng:latest`) → `searxng-json:2026.5.31-7159b8aed`
**Severity:** medium — silent wrong answer (empty result set presented as "no matches")

---

## 1. Symptom

Any call to the `searxng_web_search` MCP tool that includes a `time_range`
argument (`day` / `week` / `month` / `year`) returns:

```
🔍 No results found for "<query>". Try different search terms or check if
SearXNG search engines are working.
```

The identical query **without** `time_range` returns a normal result set.
`isError` is not set — the failure is presented as a legitimately empty search,
which is what makes it dangerous for callers.

Per `MCP_TOOLS.md`, `time_range` is a documented, supported parameter, so this is
a regression/bug, not misuse.

## 2. Evidence (A/B, single variable changed)

All calls made through the MCP endpoint `http://localhost:28088/mcp`
(`tools/call` → `searxng_web_search`), same session, short window.

| Query | `time_range` | Outcome |
|---|---|---|
| `ESPHome changelog` | — | 17 results |
| `ESPHome changelog` | `year` | **0** — "No results found" |
| `ESPHome binary size reduce flash space` | — | 16 results |
| `ESPHome binary size` | — | 16 results |
| `ESPHome binary size` | `year` | **0** |
| `how to reduce ESPHome binary size flash space ESP32-C3` | `year` | **0** |
| `ESPHome 2026.11.0 breaking changes changelog` | `month` | **0** |

Conclusion: the only variable that changes the outcome is `time_range`.

### Step 1 A/B recorded (pre-fix)

Direct SearXNG (`/search`, default engine set; `unresponsive_engines` empty in
both directions):

| Query | time_range | Results | unresponsive_engines |
|---|---|---|---|
| `ESPHome binary size` | — | 33 | [] |
| `ESPHome binary size` | `year` | 0 | [] |
| `ESPHome changelog` | — | 17 | [] |
| `ESPHome changelog` | `year` | 0 | [] |

Per-engine A/B (`/search?q=ESPHome+binary+size&engines=<name>`), all with
`unresponsive_engines = []`:

| Engine | no filter | `time_range=year` | `time_range_support` (live) |
|---|---|---|---|
| bing | 10 | 0 | false |
| mwmbl | 14 | 0 | false |
| seznam | 10 | 0 | false |
| wikipedia | 0 | 0 | false |
| currency / dictzone / lingva / mymemory translated / wikidata | 0 | 0 | false/absent |

`/config`: enabled general engines are `bing, currency, dictzone, lingva,
mwmbl, mymemory translated, seznam, wiby, wikidata, wikipedia` — **none of
them reports `time_range_support: true`**.

Root cause: the time filter excludes every enabled general engine (see §3).

### Hypotheses eliminated

- **"Query too long / too specific" — refuted.** `ESPHome binary size` (short,
  broad) returns 16 results without the filter and 0 with it. The earlier
  suspicion that long queries were the problem was wrong.
- **"Backend down" — refuted.** Filterless queries return live results and
  `searxng_instance_info` reports `instancesReachable: ["http://searxng:8080"]`
  with 31 categories available.

### Corroborating signal (weak)

`searxng_search_suggestions` with `{"query": "ESPHome binary size", "language":
"en"}` returned `{"suggestions": []}`. Serving-suggestions is a separate SearXNG
code path, so this is a hint of a broader upstream-parameter issue rather than
proof. Not yet investigated.

### Caveat on evidence quality

Some filterless calls were answered from the MCP server's cache (output ended
with `_Cached result_`). The strongest evidence rows are the uncached ones
(`ESPHome binary size` ± filter, `ESPHome changelog` + `year`), which show the
same contrast.

## 3. Where the fault could be

Two candidates existed, then were distinguished:

1. **The MCP wrapper** (`mcp-searxng`) mangles the parameter when building the
   upstream request — e.g. sends `time_range` under a wrong key, as an
   unsupported type, or appends it incorrectly to the `/search` query string.
2. **The SearXNG instance** (`searxng-json`, pinned `2026.5.31-7159b8aed`)
   rejects or mis-handles `time_range` for the enabled engines, returning an
   empty result set. Relevant because the image is a **custom build**
   (`Dockerfile` in this repo) with a hand-picked engine set — an engine that
   does not support time filtering, or a config change, could be the trigger.

**Distinguished: fault is #2 — SearXNG/engine/config.**

- Step 1: filterless non-empty, filtered empty, no unresponsive engines
  (records in §2) → fault is in SearXNG (Step 3), not the wrapper.
- Step 2 (wrapper inspection): not needed — nothing in the wrapper can produce
  "filtered empty while unfiltered non-empty"; the direct calls to SearXNG
  reproduce the symptom, and the MCP wrapper (`mcp-searxng:latest`, unmodified)
  behaves identically (returns 0 for filtered queries, per the bug report and
  the A/B in §2).
- Step 3 (engine-level): mechanism confirmed in the pinned SearXNG source. In
  `searx/search/processors/abstract.py` the processor skips every engine
  without time support when a time range is requested:
  `if search_query.time_range and not self.engine.time_range_support: return
  None`. All enabled general engines lack support (per `/config` in §2, and
  per-engine A/B), so a filtered search excludes everything → 0 results, no
  errors.
- Step 4 (config/build regression): confirmed — the custom engine set from
  commit `ae318df` ("Pin SearXNG image, pick working engines, move MCP to
  28088") enabled `bing/seznam/mwmbl/wiby`, none of which supports time
  filtering, while the disabled set (`google`, `brave`, `duckduckgo`,
  `startpage`) contains engines that do.

## 4. Investigation plan

Work bottom-up, cheapest and most decisive first. Capture results in this file.

### Step 1 — Hit SearXNG directly, bypassing the MCP wrapper

**Done** — recorded in §2: filterless non-empty, filtered empty with no
errors → fault is in SearXNG (Step 3).

### Step 2 — Inspect what the wrapper actually sends

**Not needed** — the fault is not in the wrapper (see §3); the direct calls
reproduce the symptom and the MCP wrapper behaves identically.

### Step 3 — Test engine-level support for time filtering

**Done** — enabled general engines per `/config`: bing, currency, dictzone,
lingva, mwmbl, mymemory translated, seznam, wiby, wikidata, wikipedia — none
reports `time_range_support: true`; per-engine A/B in §2.

### Step 4 — Rule out config/build regression

**Confirmed** — the custom engine set from commit `ae318df` enabled engines
without time support; see §3.

## 5. Treatment plan

Apply the first that matches the root cause found above.

- **T1 — Wrapper serialization bug:** not applicable (fault is not in the
  wrapper; Step 2 was not needed).
- **T2 — Engine support gap (applied):** re-enable at least one engine that
  reports `time_range_support: true` in the settings. Done:
  - `Dockerfile`: `enable = {"bing", "seznam", "mwmbl", "wiby", "360search"}`
    (`360search` is a general-category engine with `time_range_support: true`;
    validated working in this environment — post-fix A/B below).
  - Rebuilt the image (`docker compose build searxng`); verified the patched
    template in the new image (360search enabled, google/brave/duckduckgo/
    startpage disabled).
  - Removed the stale live `/etc/searxng/settings.yml` (+ `.new`) in the
    container so the entrypoint regenerates it from the patched template on
    restart; verified the live settings now match: 360search enabled,
    google/brave/duckduckgo/startpage disabled.
  - Post-fix A/B (direct, default engine set):

| Query | time_range | pre-fix | post-fix |
|---|---|---|---|
| `ESPHome changelog` | — | 17 | 17 |
| `ESPHome changelog` | `year` | 0 | **6** |
| `ESPHome binary size` | — | 33 | 29 |
| `ESPHome binary size` | `year` | 0 | **7** |
| `how to reduce ESPHome binary size flash space ESP32-C3` | `year` | 0 | **6** |
| `ESPHome 2026.11.0 breaking changes changelog` | `month` | 0 | **7** |

  - End-to-end through the MCP endpoint (`http://localhost:28088/mcp`):
    `searxng_web_search("ESPHome changelog", time_range="year")` → 5 results.

- **T3 — Upstream SearXNG bug:** not applicable (the pinned SearXNG behaves
  correctly given this engine set; the SearXNG version is fine).
- **T4 — Unfixable / out of scope:** not applicable — the symptom is gone.

The failure was previously presented as "No results found" with no error —
`isError` was not set. That is a separate, pre-existing ergonomics issue in the
MCP wrapper, worth revisiting later if it is in scope; it is not the cause of
this bug.

## 6. Interim workaround (no longer needed)

The bug is fixed (see §5). Historically, until fixed: **do not pass
`time_range`** to `searxng_web_search`. Send a short, broad query and filter
by date manually from the returned snippets/URLs. Avoid `language` filters as
well until Step 3 says whether they share the fault.

Callers: Reasonix (user-level `~/.reasonix/config.toml`, `[[plugins]] name =
"search"`) and opencode (`~/.config/opencode/opencode.jsonc`,
`mcp.servers.search`). Both point at the same instance, so both were affected.

## 7. Definition of done

- The Step 1 A/B is recorded here with both result counts and
  `unresponsive_engines` — see the table in §2 (pre-fix: 33/0, 17/0,
  `unresponsive_engines` = [] in both directions).
- Root cause is named as `SearXNG/engine/config` — see §3.
- After the fix, `ESPHome changelog` + `time_range=year` returns 6 results
  (> 0) — verified directly against SearXNG and end-to-end through the MCP
  endpoint (5 results via `searxng_web_search` on `http://localhost:28088/mcp`).
- A regression check exists and passes: `scripts/time_range_ab.sh` runs the
  same Step 1 A/B against the live stack (`ESPHome changelog`: no filter = 23
  results, `time_range=year` = 6 results, `OK`).
