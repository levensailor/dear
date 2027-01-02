# Dear bill bridge

One HTTPS app that stores monthly bill amounts. ChatGPT can still write a month. Dear reads the month-by-month history after Gmail finds a statement. Link bank talks to Plaid. The bridge does not write private CloudKit.

```
ChatGPT Finances → OAuth tool call → this app
```

## What the app serves

| Path | Who | Auth |
| --- | --- | --- |
| `POST /mcp` | ChatGPT, or Cursor/Claude when a dev bearer is set | OAuth access token, or `MCP_BEARER_TOKEN` |
| `GET /v1/bills` | A client with the read token | `DEAR_READ_TOKEN` only |
| `GET /v1/bills/history` | Dear | `DEAR_READ_TOKEN` or `CRON_SECRET` |
| `POST /v1/accounts` | Dear | `DEAR_READ_TOKEN` or `CRON_SECRET` |
| `POST /v1/scan` | Dear | `DEAR_READ_TOKEN` or `CRON_SECRET` |
| `GET /v1/gmail` | Gmail connection status (no client calls it yet) | `DEAR_READ_TOKEN` or `CRON_SECRET` |
| `GET/POST /v1/gmail/scan` | Daily cron, and Sync Gmail in Dear (`?now=1` scans at once) | `CRON_SECRET` or `DEAR_READ_TOKEN` |
| `GET /gmail/start` | Dear settings | short-lived signature |
| `GET /gmail/callback` | Google OAuth redirect | one-time `state` |
| `POST /v1/plaid/link-token` | Dear | `DEAR_READ_TOKEN` and a spent `DearShare` ticket |
| `POST /v1/plaid/exchange` | Dear web after Link | `DEAR_READ_TOKEN` and a spent ticket |
| `POST /v1/plaid/complete` | Dear Mac and iPhone after Hosted Link | `DEAR_READ_TOKEN` and a spent ticket |
| `POST /v1/plaid/snapshot` | Dear | `DEAR_READ_TOKEN` and a spent ticket |
| `POST /v1/plaid/unlink` | Dear | `DEAR_READ_TOKEN` and a spent ticket |
| `POST /v1/plaid/webhook` | Plaid | `Plaid-Verification` JWT |
| `GET /v1/plaid/cron` | Daily Plaid sync | `CRON_SECRET` or `DEAR_READ_TOKEN` |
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
4. Set `DEAR_READ_TOKEN` to a different random value of at least 32 characters. `GET /v1/bills` accepts only this token.
5. Leave `MCP_BEARER_TOKEN` unset.
6. Optionally set `ALLOWED_ORIGINS` to a comma-separated list of browser origins that may call the `/v1/` routes. It defaults to `https://my.dearnotes.app`, `https://dearnotes.app`, and the local Vite dev server on port 5173.
7. Deploy. Vercel loads `app.py`, which serves `bridge.app`.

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

That amount is an example. The bridge stores the monthly amount, provider, and provenance. Gmail does not store bank logins. Plaid stores encrypted access tokens, transactions, and recurring charges per iCloud user. Bank passwords never reach this service.

## Plaid

Set `PLAID_CLIENT_ID`, `PLAID_SECRET`, `PLAID_ENV=production`, and `PLAID_WEBHOOK_URL` on this Vercel project. Also set the CloudKit server-to-server keys so a signed-in Dear app can prove which iCloud library is linking. In the Plaid Dashboard, allow `https://my.dearnotes.app/plaid/oauth` and `https://my.dearnotes.app/plaid/done`, set the webhook to `PUBLIC_ISSUER_URL` plus `/v1/plaid/webhook`, and finish Compliance center before OAuth banks will connect. Each Dear request creates a two-minute public `DearShare` ticket named `plaid-bank`. This service deletes the ticket and keys the Item by the CloudKit user who created it. Unlink on one account hides that account and keeps the Item. Unlinking the last account of an Item calls Plaid `/item/remove` and deletes that user’s rows.

## Gmail statements

A daily cron, `GET /v1/gmail/scan` at 13:00 UTC, reads Gmail when Dear has turned scanning on. Set `CRON_SECRET` to at least 16 characters so Vercel can call that route. Without it, the cron is rejected. The Google OAuth client stays in Testing, with the Gmail account added as a test user. The scope is `https://www.googleapis.com/auth/gmail.readonly`. Set `GOOGLE_CLIENT_ID`, `GOOGLE_CLIENT_SECRET`, and `TOKEN_ENCRYPTION_KEY` (at least 16 characters) on the project. The redirect URI is `PUBLIC_ISSUER_URL` plus `/gmail/callback`.

Dear settings send a short-lived signature to `GET /gmail/start`. The refresh token is encrypted in this database. It is not returned by any route and it is not written to CloudKit.

`POST /v1/accounts` replaces the tiles used for matching: note id, title, provider, and the last four digits only. `POST /v1/scan` stores the on/off switch so the cron obeys it while every Dear app is closed. `GET /v1/bills/history` returns every saved month for those tiles. `GET /v1/bills` is unchanged.

A message matches when the provider is a whole phrase in the sender, subject, or body, or the sender is that provider’s bill address. If the tile has an account number, those last four digits must appear too. The month is the statement month printed in the message, otherwise the message’s own month, including the current month. The saved amount is the one labeled amount due, bill total, amount paid, or current charges. A prior balance is ignored. A dollar sign is optional on that label. If the body has no amount, text is taken from one PDF or from a text attachment. Two labeled amounts, or two messages in that month that disagree, leave the month unchanged. The message, the PDF, and the amount are not written to the log.

## Dear

Dear reads `GET /v1/bills/history` with `DEAR_READ_TOKEN` and writes `bill_history` onto the account note. iCloud then shows the same months on the other devices. The read token and the bridge URL sync across Dear. The Gmail refresh token does not.

## Tests

```bash
pip install -r requirements.txt pytest
python -m pytest -q
```

Bridge checks runs the same command on Python 3.12 for every push that touches `dear_mcp_bridge/`; the suites are `unittest` classes, so `python -m unittest discover -s tests -v` also works. The tests use SQLite. They cover discovery, PKCE exchange, refresh rotation, a rejected scope, the owner subject, the optional dev bearer, a read feed that refuses an OAuth token, and a second upsert that replaces the amount; CORS for the web app's origins; Gmail provider, sender, and last-four matching, labeled-amount and PDF fallback rules, manual scans, and the signed, single-use connect link; Plaid ticket isolation, snapshot matching, unlink, and webhook rejection; and amount and period validation in the store. Request logs are not written for tokens or amounts.
