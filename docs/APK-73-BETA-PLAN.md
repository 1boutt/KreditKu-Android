# KreditKu APK 73 Beta — Implementation Plan

## Release isolation
- Base: stable tag v1.0.0+72.
- Development branch: beta-v1.0.0-73.
- Do not publish beta builds as the latest stable release.
- Keep stable APK 72 and its signing/release channel unchanged.

## Customer experience
1. Pengajuan page: show Ajukan and PayLater limit summary.
2. Existing customers whose previous application status is approved receive a one-time migration grant of Rp5,000,000 without reapplying.
3. New customer limits are assigned/approved only by Admin.
4. Product tab becomes Mitra: Erafone, Erablue, Topsell, Sentraponsel, Xiaomi Online Store.
5. Each merchant has an in-app storefront: demo catalog, product details, shipping address, order history and demo tracking.
6. Clearly label catalog, stock, price, shipping and tracking as demo/unverified until merchant-authorized feeds or APIs are available.

## Credit calculation
- DP: 25% of listed product price, paid through Tipzy.
- PayLater principal: product price minus DP.
- Flat interest: 3.5% of PayLater principal per month.
- Suggested tenors: 3, 6, 9, 12 months (Admin configurable).
- Monthly installment = principal / tenor + (principal * 0.035).
- Deduct available limit only after the DP payment is verified and order is accepted; prevent duplicate deduction with an idempotent order/payment reference.
- Example: Rp10,000,000 product; DP Rp2,500,000; principal Rp7,500,000; monthly interest Rp262,500. 6-month installment Rp1,512,500.

## Admin
- Admin alone can approve/reject applications, set limits and tenors, freeze/release limits, and review orders/payments.
- Audit log all limit grants, changes, deductions, repayments, cancellations and reversals.
- The Rp5,000,000 legacy grant must be idempotent and applied only to previously approved customers, once per customer.

## Tipzy integration security
- Tipzy API key and callback secret must remain server-side (Supabase Edge Function secrets); never embed them in the APK.
- Create DP payment transaction server-side and store Tipzy transaction ID against a unique order.
- Verify callback signature and independently confirm transaction status before marking DP paid.
- Do not accept a client-side "paid" flag as proof of payment.
- Integration remains in sandbox/demo/manual state until merchant credentials and callback configuration are provided and tested.

## Merchant access limitations
- No merchant API/partner credentials have been provided.
- Initial storefronts are independent demo experiences with sample data; do not scrape private apps, bypass access controls, impersonate merchant checkout, or represent demo stock/prices as live.
- Real order placement, inventory reservation, merchant fulfillment and carrier tracking require authorized merchant integration or an agreed manual fulfillment workflow.

## Beta acceptance checks
- Existing approved customer gets exactly one Rp5,000,000 grant.
- Non-approved customer gets no automatic grant.
- Admin-only limit management is enforced by database policies/RPC, not just hidden UI.
- DP calculation, principal, interest, installment and remaining limit match server-side calculations.
- Duplicate callbacks/order submissions cannot double-credit or double-debit.
- Demo storefront and tracking are visibly marked demo.
- Stable APK 72 remains installable and unchanged.
