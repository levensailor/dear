# Dear bill bridge

One HTTPS app that ChatGPT calls to store last month’s utility amounts, and that Dear reads the next time Accounts is opened. The bridge does not write private CloudKit, and it does not talk to a bank. ChatGPT Finances already has the bank links. Dear copies the amounts onto the Accounts notes, and iCloud syncs those notes.

```
ChatGPT Finances → OAuth tool call → this app → Dear on open → private CloudKit → Accounts tiles
```

If Dear is never opened, the tiles do not change.

## What the app serves

| Path | Who | Auth |
| --- | --- | --- |
| `POST /mcp` | ChatGPT, or Cursor/Claude when a dev bearer is set | OAuth access token, or `MCP_BEARER_TOKEN` |
| `GET /v1/bills` | Mac, iPhone, and the web app | `DEAR_READ_TOKEN` only |
| `GET /.well-known/oauth-protected-resource` | ChatGPT discovery | none |
| `GET /.well-known/oauth-authorization-server` | ChatGPT discovery | none |
| `GET/POST /oauth/authorize` | Owner consent | `BRIDGE_OWNER_SECRET` |
| `POST /oauth/token` | Code and refresh exchange | PKCE S256 |
| `POST /oauth/register` | ChatGPT dynamic client registration | redirect limited to ChatGPT |

`upsert_monthly_bill` requires scope `bills:write`. `get_monthly_bills` requires `bills:read`. A granted token’s subject is `owner`. The read feed rejects OAuth tokens. Leave `MCP_BEARER_TOKEN` unset on the production project so ChatGPT is the only writer.

Upserts are one row per owner, category, and month. A second call for the same month replaces the amount.

Categories and the tile titles Dear matches:

| Category | Tile |
| --- | --- |
| `power` | Power |
| `water` | Water |
| `internet` | Internet |
| `cell_phone` | Cell Phone |
| `gas` | Natural Gas, or an existing tile titled Gas |
| `mortgage` | Mortgage/Rent |
| `daycare` | Daycare |
| `insurance` | Insurance |
| `support` | Child Support |
| `trash` | Trash |
| `other` | Other |

Gym stays a hand-entered tile. Dear will not replace a newer `bill_period` with an older month, and it will not replace a provider you already typed.

## Deploy on Vercel

Create a separate Vercel project from this `dear_mcp_bridge` directory. Do not add it as a route on dearnotes.app.

1. Attach Vercel Postgres or Neon and copy its connection string into `DATABASE_URL`.
2. Set `PUBLIC_ISSUER_URL` to the project’s public `https` origin, with no trailing slash. This value is the OAuth issuer and the token audience.
3. Set `BRIDGE_OWNER_SECRET` to a password of at least 16 characters. You type it on the consent page. ChatGPT does not receive it.
4. Set `DEAR_READ_TOKEN` to a different random value of at least 32 characters. This is what Mac, iPhone, and the web app send to `GET /v1/bills`.
5. Leave `MCP_BEARER_TOKEN` unset.
6. Deploy. The entry is `api/index.py`, which serves `bridge.app`.

Do not commit these values. `.env.example` lists the names only.

Local check, still one process:

```bash
python3 -m venv .venv
source .venv/bin/activate
pip install -r requirements.txt
export PUBLIC_ISSUER_URL=http://127.0.0.1:8000
export BRIDGE_OWNER_SECRET="$(python3 -c 'import secrets;print(secrets.token_urlsafe(24))')"
export DEAR_READ_TOKEN="$(python3 -c 'import secrets;print(secrets.token_urlsafe(48))')"
python -m bridge.app
```

```bash
curl -H "Authorization: Bearer $DEAR_READ_TOKEN" http://127.0.0.1:8000/v1/bills
```

## Connect ChatGPT

In ChatGPT, add a remote MCP connector whose URL is `https://<your-project>/mcp`. ChatGPT discovers the authorization server, registers itself, and opens the consent page. Sign in with `BRIDGE_OWNER_SECRET`.

Redirects are accepted only for `https://chatgpt.com/connector_platform_oauth_redirect` and `https://chatgpt.com/connector/oauth/`.

Create the monthly task yourself, for example on the 3rd, and point it at last month’s completed `YYYY-MM`. The bridge does not create that task and does not assume a scheduled task can call Finances and this connector together. It only stores an authenticated call.

Example tool arguments:

```json
{
  "period": "2026-11",
  "category": "power",
  "amount": "321.45",
  "provider": "Duke Energy",
  "quality": "observed",
  "source": "bank_transaction"
}
```

That amount is an example. The bridge stores the monthly amount, provider, and provenance. It does not store transactions, bank logins, or CloudKit credentials.

## Dear

On Mac and iPhone, open Accounts and choose **Configure bill sync**. Enter the bridge origin, such as `https://<your-project>`, and the read token. The token stays in the Keychain. **Sync bills** runs immediately, and Accounts pulls again at most once a day when you open it. Saving the note is the existing path, so CloudKit syncs the tile.

On the web, the same buttons store the address and read token in this browser. A signed-in Accounts view pulls `/v1/bills` and saves the note. The billed month appears next to Last month when `bill_period` is present.

## Tests

```bash
python -m unittest discover -s tests -v
```

The tests use SQLite. They cover discovery, PKCE exchange, refresh rotation, a rejected scope, the owner subject, the optional dev bearer, a read feed that refuses an OAuth token, and a second upsert that replaces the amount. Request logs are not written for tokens or amounts.
