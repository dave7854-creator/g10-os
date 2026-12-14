import { calculatePartPrice } from './partsPricing';

export interface EbayUsedSource {
  itemId: string;
  condition: 'used';
  costCents: number;
  shippingCents: number;
  currency: 'USD';
  title: string;
  imageUrls: string[];
  imageReuseAuthorized: boolean;
  checkedAt: number;
  available: boolean;
  fitmentVerified: boolean;
}

export function createUsedPartsQuote(source: EbayUsedSource, now = Date.now()) {
  if (source.condition !== 'used' || source.currency !== 'USD' || !source.itemId.trim() || !source.available || !source.fitmentVerified || !Number.isFinite(source.checkedAt) || source.checkedAt > now || now - source.checkedAt > 15 * 60 * 1000) throw new Error('Source requires verification');
  const price = calculatePartPrice(source.costCents, 5000, source.shippingCents);
  return {
    internal: { source: 'ebay' as const, itemId: source.itemId, ...price, checkedAt: source.checkedAt },
    customer: { title: source.title, condition: 'Used' as const, retailCents: price.retailCents, currency: 'USD' as const, imageUrls: source.imageReuseAuthorized ? [...source.imageUrls] : [] }
  };
}

export interface UsedPartsOrder {
  id: string;
  status: 'paid' | 'sourcing' | 'ordered' | 'shipped' | 'delivered' | 'cancelled' | 'refunded';
  sourceItemId: string;
  retailCents: number;
  landedCostCents: number;
  tracking?: { carrier: string; number: string; updatedAt: string };
}

export function addShipmentTracking(order: UsedPartsOrder, carrier: string, number: string): UsedPartsOrder {
  if (!['ordered', 'shipped'].includes(order.status)) throw new Error('Order must be ordered before shipment');
  if (!carrier.trim() || !number.trim() || carrier.length > 80 || number.length > 150) throw new Error('Valid carrier and tracking number required');
  return { ...order, status: 'shipped', tracking: { carrier: carrier.trim(), number: number.trim(), updatedAt: new Date().toISOString() } };
}
