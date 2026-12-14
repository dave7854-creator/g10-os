# G10 OS parts storefront

External sourcing is used automotive parts only; new and unknown-condition parts are excluded. Default markup: 50% of landed acquisition cost; existing owned inventory prices are not automatically changed. All prices calculated on the server in integer cents. Supplier costs and credentials are private.

## Catalog
- Search used owned inventory and approved used supplier feeds by part number, vehicle and fitment.
- Normalize supplier SKU, condition, fitment evidence, cost, shipping, availability timestamp, lead time and warranty.
- Do not expose research-only search results as purchasable stock. Unknown availability becomes a quote request.
- Candidate integrations: existing owned eBay inventory, Car-Part.com participating recyclers, LKQ used inventory and approved salvage networks. Access and resale rights must be confirmed.

## Orders
- Server revalidates stock, fitment and price before checkout. Customer sees retail price and shipping/pickup terms.
- Store immutable quote and order snapshots; use payment provider hosted checkout and verified idempotent webhooks.
- Manager-only order queue: new, awaiting sourcing, ordered, shipped, ready for pickup, completed, cancelled, refunded.
- Supplier ordering initially requires staff approval. No automated purchasing or charges until supplier contracts and payment integration are verified.
- Existing part inquiries remain separate from paid orders.

## Deployment gates
Authenticated staff roles, RLS, supplier feed access, checkout sandbox, tax/shipping rules, end-to-end tests. No production migration until verified.
