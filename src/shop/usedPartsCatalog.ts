import { calculatePartPrice } from './partsPricing';

export interface SupplierUsedOffer {
  supplierId: string;
  sku: string;
  title: string;
  condition: 'used' | 'new' | 'unknown' | 'remanufactured';
  costCents: number;
  shippingCents: number;
  available: boolean;
  checkedAt: string;
  fitmentVerified: boolean;
}

export function priceUsedOffer(offer: SupplierUsedOffer, now = Date.now()) {
  const checked = Date.parse(offer.checkedAt);
  if (offer.condition !== 'used' || !offer.available || !offer.fitmentVerified ||
      !Number.isFinite(checked) || checked > now || now - checked > 15 * 60 * 1000 ||
      !offer.supplierId.trim() || !offer.sku.trim()) return null;
  const price = calculatePartPrice(offer.costCents, 5000, offer.shippingCents);
  return { supplierId: offer.supplierId, sku: offer.sku, title: offer.title, ...price };
}
