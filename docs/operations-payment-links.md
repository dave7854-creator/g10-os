# Fort Peck Auto hosted checkout (draft, sandbox only)

Existing legacy repository configuration includes Square and PayPal, but the new Operations environment's merchant credentials and entitlement have **not** been confirmed. Do not copy the old service-role endpoints, expose tokens, or use a generic static payment URL for an invoice balance.

The draft server quote uses the existing staff allowlist, exact saved Operations invoice grand total and received-payment ledger (USD, positive balance, cents). Imported TRACS final balances remain unverified and cannot generate links. The browser never provides the payable amount. Square Sandbox is the only provider endpoint implemented; disabled by default, and the UI labels generated URL test-only. No message sent automatically.

Setup for isolated testing only: authorized Square sandbox token with Orders Read/Write and Payments Write, sandbox merchant location, stored as new project Edge Function secrets `OPERATIONS_SQUARE_SANDBOX_TOKEN`, `OPERATIONS_SQUARE_SANDBOX_LOCATION_ID`, and explicitly set `OPERATIONS_SQUARE_SANDBOX_LINKS_ENABLED=true` after review. Use an isolated test order and fake payment card; do not use customer records or production credentials. Keep Edge Function gateway JWT verification enabled in addition to its own token/User and staff quote verification. Deployment and secret configuration require separate authorization.

Before any live URL generation:
- Owner confirms actual merchant/account/location and payment processing fees, and approves production connection. Never use the old privileged unauthenticated endpoints.
- Persist hosted link ID, provider order ID, amount, currency, work-order revision and idempotency key in private storage. Enforce a single open link for the order and retire it at the provider before changing invoice or accepting an alternative payment; handle concurrent attempts and retries.
- Implement signed Square payment.created/payment.updated and refund reconciliation. Verify HMAC using raw body and exact URL, then verify provider payment status, order/location/currency/amount, record unique provider payment ID exactly once in private ledger, and reconcile refunds. Never mark paid from URL creation or browser redirect.
- Test sandbox exact amount, canceled/expired/stale links, duplicate events, mismatched merchant/amount, partial/alternative payment, and repeat attempts. Only then add a production route and explicit owner-controlled enable flag. This draft intentionally has no live endpoint.

Official references:
- https://developer.squareup.com/reference/square/checkout-api/create-payment-link
- https://developer.squareup.com/docs/checkout-api/quick-pay-checkout
- https://developer.squareup.com/reference/square/checkout-api/delete-payment-link
- https://developer.squareup.com/docs/webhooks/step3validate
