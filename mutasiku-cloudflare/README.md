# KreditKu Mutasiku Cloudflare Pages

This directory is a separate website and webhook relay for the Mutasiku Payment Gateway review. It does not modify the existing KreditKu app, DOKU integration, or Supabase DOKU webhook.

## Cloudflare Pages setup

- Connect GitHub repository: `1boutt/KreditKu-Android`
- Production branch: `mutasiku-cloudflare`
- Root directory: `mutasiku-cloudflare`
- Framework preset: `None`
- Build command: leave empty
- Build output directory: `/` (the root directory; if the UI rejects this, use `.`)

The static company profile is `index.html`. Pages Functions are discovered from `functions/`.

## Required Pages environment variables

Set these under Pages > Settings > Variables and Secrets (use encrypted secrets):

- `MUTASIKU_WEBHOOK_SECRET`: the Payment Gateway webhook secret shown in Mutasiku after approval.
- `MUTASIKU_FORWARD_URL`: the dedicated Supabase Edge Function URL for Mutasiku webhook processing.
- `MUTASIKU_FORWARD_SECRET`: a separate random shared secret, also configured in that Supabase function.

Do not use the DOKU webhook URL or DOKU secrets here.

## Endpoint

- Health check: `GET /api/mutasiku/webhook`
- Mutasiku notification: `POST /api/mutasiku/webhook`

POST verifies `X-Webhook-Signature` as HMAC-SHA256 of `JSON.stringify(payload.data)`, then forwards the original JSON to the dedicated Supabase endpoint. Until all three secrets/URLs are configured, POST intentionally returns 503 and does not acknowledge events.

## Important

The Mutasiku Payment Gateway webhook URL is tied to the website URL submitted for merchant review. Use the final deployed `pages.dev` domain for both website and webhook URL in the application. Confirm Mutasiku accepts the Pages domain before submitting the merchant review.
