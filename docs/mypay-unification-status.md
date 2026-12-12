# MyPay Unification — Migration Record

## Authoritative app baseline
- User-supplied APK: `app-release-8.apk`
- Verified Android label: `MyPay`
- Verified package ID: `id.freshingadget.kreditku`
- Verified version: `1.0.0-beta`, versionCode `95`
- SHA-256: `174b4bdbc5021ef96f3905a3c4df1f21ae574fadbc049aa212d4530e3060c06e`
- The APK's embedded Supabase host is the existing MyPay target project.
- Keep package ID and signing identity stable for in-place Android updates.

## Source code baseline
- Beta source branch: `beta-v1.0.0-83`
- Build commit associated with Beta 95 workflow: `8c85d927bcadc434b2a7aabfc22cfe766a93171f`
- Work branch created from that commit: `mypay-unification`
- The repository default branch and the Beta 95 source branch are not currently synchronized.
- The checked-in Dart source still declares the legacy Supabase host, while the inspected Beta 95 APK embeds the MyPay target host. Do not rebuild or switch production traffic until this discrepancy is reconciled.

## Database inventory
### Legacy project
- 29 public tables.
- 134 Auth users and 134 profiles.
- 549 installment rows.
- 204 customer notifications.
- 262 Storage objects across private and public buckets.
- 18 active Edge Functions.
- Existing customer documents must remain private and retain per-user access rules.

### MyPay target project
- Project is active and healthy.
- 8 public tables, currently empty.
- 0 Auth users and 0 profiles.
- No Storage buckets.
- No Edge Functions.
- Existing schema covers marketplace, merchants, orders, PayLater limit requests, installment plans/payments, and payment submissions, but it does not yet cover all legacy workflows.

## TopSell
- 97 catalog products in `data/products.json`.
- CMS includes product fields (SKU, title, category, price, compare-at price, stock, image, description, active state) and store settings.
- The 97-product JSON snapshot and store settings have been copied into `migration/topsell/` on this work branch; the original TopSell repository remains unchanged.
- Migrate the catalog and admin management capability into MyPay; preserve product identity and deduplicate by SKU/original ID.
- Copy images into MyPay Storage only after storage and permissions are ready.

## Non-negotiable safety gates
1. Do not delete, pause, or alter the legacy project until end-to-end migration is verified.
2. Do not switch the APK's production backend until target schema, data, Auth, Storage, Edge Functions, RLS, and workflows are tested.
3. Do not copy Auth users as profile rows only. The target currently has no Auth users; preserving existing password access requires a supported Auth migration route that retains user IDs and password hashes. No such import action is available in the current connected tools.
4. Do not move private KTP, salary, or payment files into public storage.
5. Rebuild payment webhooks and push functions only after required provider/Firebase secrets are configured securely.
6. Keep package ID and signing certificate compatible with Beta 95.

## Current status
Audit and work branch creation are complete. TopSell's 97-product catalog and store settings are preserved in the MyPay work branch. No production database rows, Auth users, Storage objects, or Edge Functions have been migrated. No production database has been modified.
