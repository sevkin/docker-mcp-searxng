# docker-mcp-searxng

**English** · [Русский](README.ru.md)

A Docker Compose setup that runs a private [SearXNG](https://github.com/searxng/searxng)
metasearch engine and exposes it to AI assistants through the
[mcp-searxng](https://github.com/ihor-sokoliuk/mcp-searxng) MCP server over HTTP.

## What it does

- **SearXNG** (`searxng_json` container) — a self-hosted metasearch engine built
  from the pinned official `searxng/searxng` image. The build patches the settings
  template used by the entrypoint, enabling JSON output and selecting the engine set,
  so results can be consumed programmatically.
- **mcp-searxng** (`mcp_searxng` container) — an MCP server that wraps the SearXNG
  instance and exposes web search as a tool over the MCP HTTP transport.

The two containers share an isolated bridge network. Both services publish ports
on loopback only: `127.0.0.1:28088` for MCP and `127.0.0.1:28080` for SearXNG.

## Components

| Service        | Image                                          | Container name   | Notes                             |
| -------------- | ---------------------------------------------- | ---------------- | --------------------------------- |
| `searxng`      | built from `Dockerfile` (`searxng/searxng:2026.5.31-7159b8aed`) | `searxng_json`   | JSON enabled, port `8080`         |
| `mcp-searxng`  | `isokoliuk/mcp-searxng:1.11.1` (pinned by digest in Compose) | `mcp_searxng`    | HTTP transport on port `28088`    |

## Files

- `Dockerfile` — builds on the pinned upstream image and patches its settings
  template before the container's first start: JSON output is enabled and the engine
  list is adjusted (`bing`, `seznam`, `mwmbl`, `wiby` enabled; `google`, `brave`,
  `duckduckgo`, `startpage` disabled because they answer this host with CAPTCHAs,
  rate limits, or empty result pages). The engine list is a snapshot of what worked
  on 2026-10-30 — availability changes, so adjust it and rebuild when needed.
  Because the template is patched rather than replaced, the entrypoint still
  generates `/etc/searxng/settings.yml` with a random `server.secret_key`.
- `docker-compose.yml` — defines both services on the `docker-mcp-searxng` network,
  with the MCP server bound to `127.0.0.1:28088`.

## Usage

Build and start the stack:

```bash
docker compose up -d --build
```

Verify the MCP server is healthy:

```bash
curl -fsS http://127.0.0.1:28088/health
```

### Connecting an agent or client

- **MCP:** Add an MCP server in your agent or client, select the Streamable HTTP
  transport, and enter `http://127.0.0.1:28088/mcp` as the server URL. Once
  connected, the client can discover the available tools, including web search.
- **Direct SearXNG:** If your agent or client supports SearXNG as a search provider,
  set its base URL to `http://127.0.0.1:28080`. For direct API calls, use
  `GET /search?q=example&format=json`.

## Updating

The base image is pinned in the `Dockerfile` and the built image is tagged in
`docker-compose.yml`. To upgrade, set both to the same newer release (tags look like
`YYYY.M.D-<hash>`), then rebuild and recreate:

```bash
docker compose build --pull
docker compose up -d --renew-anon-volumes
```

`--renew-anon-volumes` matters: `/etc/searxng` is an anonymous volume declared by the
image, and the entrypoint only generates `settings.yml` when the file is missing.
Without it, a rebuilt image can keep serving the previously generated settings.

The same applies after editing the engine lists in the `Dockerfile`. After any
change, re-check which engines are actually enabled:

```bash
curl -fsS http://127.0.0.1:28080/config \
  | python3 -c 'import json,sys; d=json.load(sys.stdin); print([e["name"] for e in d["engines"] if "general" in e.get("categories",[]) and e.get("enabled")])'
```

## Configuration

Environment variables for the `mcp-searxng` service (set in `docker-compose.yml`):

- `SEARXNG_URL` — URL of the SearXNG instance (default `http://searxng:8080`).
- `MCP_HTTP_PORT` — port the MCP HTTP server listens on (`28088`; the same port is
  published on loopback).
- `MCP_HTTP_HOST` — bind address (default `0.0.0.0`).

To move the MCP endpoint, change `MCP_HTTP_PORT` and the `ports` mapping together,
recreate the container, and update the client URL.

SearXNG serves its web UI and JSON API on `127.0.0.1:28080` on the host.

