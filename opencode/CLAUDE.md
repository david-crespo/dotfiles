# opencode config notes

## OpenRouter provider routing (privacy)

When configuring OpenRouter models in `opencode.json`, pin each model to a
`provider.only` allowlist of **privacy-preserving providers**: US-based
providers that do not train on request data — e.g. `deepinfra`, `novita`,
`fireworks`. (They don't offer true Zero Data Retention; they retain briefly for
abuse scanning and legal compliance, but they don't train.) Verify a provider's
stance before adding it; OpenRouter's `/api/v1/providers` endpoint exposes
HQ/datacenter but not the train flag, so check the provider's own policy or a
tracker like Opper.

Example (`~/.config/opencode/opencode.json`):

```json
{
  "$schema": "https://opencode.ai/config.json",
  "providers": {
    "openrouter": {
      "models": {
        "moonshotai/kimi-k2.7-code": {
          "settings": {
            "provider": {
              "only": ["novita", "fireworks"],
              "allow_fallbacks": true
            }
          }
        }
      }
    }
  }
}
```

The rule: restrict to good providers (`allow_fallbacks: true` when multiple
providers in the allowlist host the model so fallback stays within the trusted
set); if none host the model, fail closed. Providers that have not met the bar
in the past: **Z.AI** (Singapore HQ, consumer policy permits training) and **Io
Net** (US HQ but decentralized; prompts run on third-party GPU nodes).

## iOS app over Tailscale

Pair the OpenCode iOS app through `tailscale serve` instead of `opencode pair --remote`, which turns on OpenTunnel and exposes the server to the internet. OpenCode's background service already listens only on `127.0.0.1:49374` (the macOS/Linux default port).

One-time setup per machine (`tailscaled` persists `--bg` routes across reboots; port `49374` mirrors the local port and leaves `:443` free):

```sh
tailscale serve --bg --https=49374 http://127.0.0.1:49374
```

To pair a device, or to re-pair when a 30-day session expires:

```sh
host=$(tailscale status --json | jq -r '.Self.DNSName | rtrimstr(".")')
opencode pair --url "https://$host:49374"
```

All normal `opencode` runs share the background service, so sessions appear in the iOS app automatically. Only `opencode --standalone` runs a private server.
