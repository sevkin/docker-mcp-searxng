#!/usr/bin/env bash
# A/B regression check for the time_range bug (see BUG-time_range.md).
#
# Runs the Step 1 A/B directly against SearXNG: `ESPHome changelog` with and
# without the `time_range=year` filter, comparing result counts and the
# unresponsive engines of the filtered query. Fails when the filtered search
# returns 0 results while the unfiltered search returns results (the original
# symptom: a filtered query masquerading as "no matches").
#
# Preconditions: the local stack is up (searxng_json container on the
# docker-mcp-searxng network) and the curlimages/curl image is available.

set -euo pipefail

QUERY="ESPHome changelog"

searxng_url() {  # $1 = extra query string appended to the /search URL
    echo "http://searxng:8080/search?q=$(printf '%s' "$QUERY" | tr ' ' '+')&format=json$1"
}

searxng_count() {  # $1 = extra query string
    docker run --rm --network docker-mcp-searxng curlimages/curl -sS \
        "$(searxng_url "$1")" \
        | python3 -c 'import json,sys; print(len(json.load(sys.stdin).get("results", [])))'
}

unresponsive_year() {
    docker run --rm --network docker-mcp-searxng curlimages/curl -sS \
        "$(searxng_url '&time_range=year')" \
        | python3 -c 'import json,sys; print(json.load(sys.stdin).get("unresponsive_engines"))'
}

n_plain="$(searxng_count '')"
n_year="$(searxng_count '&time_range=year')"
u_year="$(unresponsive_year)"

echo "query: $QUERY"
echo "  no time_range:    results=$n_plain"
echo "  time_range=year:  results=$n_year  unresponsive=$u_year"

rc=0
if [ "$n_plain" -eq 0 ]; then
    echo "FAIL: unfiltered search returned no results (is the stack up?)" >&2
    rc=1
fi
if [ "$n_plain" -gt 0 ] && [ "$n_year" -eq 0 ]; then
    echo "FAIL: filtered search returned 0 results while the unfiltered search returned $n_plain" >&2
    rc=1
fi
[ "$rc" -eq 0 ] && echo "OK"
exit "$rc"
