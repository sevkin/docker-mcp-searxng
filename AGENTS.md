# Repository guidelines

## README translations

Keep `README.md` (English) and `README.ru.md` (Russian) in sync. Update both in the same change whenever the documented behavior, configuration, commands, or examples change. Keep the language links at the top of both files.

## Testing with Docker Compose

Before starting the stack for testing, check whether the published host ports (`28080` and `28088` by default) are already in use. If a port is occupied, choose a free loopback port and replace its mapping in a temporary Compose override. Leave the existing listeners and the base `docker-compose.yml` untouched. Change only the host port; keep the container port and internal service URLs as configured.

Use `ports: !override` so Compose replaces the occupied mapping instead of keeping it alongside the new one. For example, if both default ports are busy and `29080` and `29088` are free:

```yaml
services:
  searxng:
    ports: !override
      - "127.0.0.1:29080:8080"
  mcp-searxng:
    ports: !override
      - "127.0.0.1:29088:28088"
```

Keep the override outside the repository and pass it after `docker-compose.yml` with `-f` when starting or managing the test stack. Run host-side checks against the temporary ports.
