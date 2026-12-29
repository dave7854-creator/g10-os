# Fort Peck Auto hosted checkout — gated draft

Existing repository code includes Square and PayPal, and prior Square sales summaries establish an existing merchant relationship. The new Operations project's specific merchant account, location, token and permissions are **not verified**. Do not reuse insecure legacy endpoints or expose credentials.

## Supported
- Server calculates exact positive saved current Operations invoice balance in USD, after existing recorded payments; no browser-provided amount. Unverified imported historical balances are excluded.
- One-time Square-hosted quick-pay link, explicit staff confirmation and copy. No automatic message or card capture by our app.
- Live still off by default. A private reservation serializes invoice/alternate payment mutations, keeps one pending link per order and reuses its idempotency key on retry. A lost provider response remains reserved and is retried, not silently released.
- Staff checks Square payment explicitly: retrieve provider order and payment, verify order ID, location, exact currency and amount, completed status, no refund/tip, and a single tender. Post verified payment once using unique provider payment ID; store the full provider payment creation instant and verified Square location timezone, deriving the ledger date in that timezone. No mark-paid from browser redirect.
- API Quick Pay links are single-use and are not listed in the Square Dashboard Payment Links list. Use Operations’ Check Square payment or find the actual Square transaction/order. Do not create a separate Dashboard invoice while an Operations link is pending.
- Cancel only through provider link DELETE and confirmed canceled unpaid order. Ambiguity locks the invoice for review. Provider payments cannot be voided as manual entries. After a successful hosted receipt, additional online collection on that same order is deliberately blocked pending expanded reconciliation.
- No refund automation: if a refund, mismatched amount or multiple tenders are found during verification, stop collection and mark Review. Staff must use Square's dashboard and obtain reconciliation support; do not falsely alter verified receipt. Provider refunds performed outside this app cannot be detected until a staff check. For unattended production use, implement signed payment/refund webhook reconciliation rather than relying on staff to check. This is an explicit live rollout review item.

## Configuration
Separate isolated sandbox: `OPERATIONS_SQUARE_SANDBOX_TOKEN`, `OPERATIONS_SQUARE_SANDBOX_LOCATION_ID`, `OPERATIONS_SQUARE_SANDBOX_LINKS_ENABLED=true` after approval. Sandbox only returns sandbox.square.link test URLs. Do not send these to customers.

Production: owner confirms Square merchant/location, fees and access permissions `ORDERS_READ`, `ORDERS_WRITE`, `PAYMENTS_READ`, `PAYMENTS_WRITE`, `MERCHANT_PROFILE_READ`. Authorized project operator sets `OPERATIONS_SQUARE_LIVE_TOKEN`, `OPERATIONS_SQUARE_LIVE_LOCATION_ID`, and only after verification `OPERATIONS_SQUARE_LIVE_LINKS_ENABLED=true` as server-side Edge Function secrets. No token in Git, browser, logs or chat. Keep default JWT verification enabled and explicit Auth user/staff validation; service role used only for restricted provider-state RPCs. Apply quote and lifecycle migrations on the new owner-controlled Operations DB, then deploy the separate Edge Function. No old project changes.

## Testing before enabling live
- Run both rollback synthetic verification scripts; no real order or provider link generated. Confirm anon/nonstaff deny, no direct state access, exact cents, one reservation, lock on pending edits/payments, duplicate event/verification idempotency, provider receipt cannot be voided by manual ledger. Verify the synthetic December 29 00:15 UTC fixture posts December 28 in America/Denver and retains its provider timestamp.
- Test sandbox checkout actual provider behavior and strict amount/order/location/currency checking; verify canceled links and failed/canceled/pending tenders, stale and retry scenarios, and refund/mismatch review. The draft's sandbox path creates test checkout only and does not simulate live ledger mutation. Use isolated test orders and fake card, never a customer invoice.
- Verify production provider account/location without taking payment; obtain owner's explicit live enable approval. Explain staff must click Check Square payment and review refunds before alternate processing; if unattended behavior required, implement signed webhook HMAC and refund reconciliation first.
- No live provider calls or deployment made during development.

Official references:
- https://developer.squareup.com/reference/square/checkout-api/create-payment-link
- https://developer.squareup.com/docs/checkout-api/quick-pay-checkout
- https://developer.squareup.com/reference/square/checkout-api/delete-payment-link
- https://developer.squareup.com/reference/square/orders-api/retrieve-order
- https://developer.squareup.com/reference/square/payments-api/get-payment
- https://developer.squareup.com/docs/webhooks/step3validate
- https://developer.squareup.com/reference/square/locations-api/retrieve-location
- https://developer.squareup.com/docs/checkout-api/common-pitfalls
