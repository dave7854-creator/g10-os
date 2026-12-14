import { calculatePartPrice } from './partsPricing';

export type Supplier = 'ebay' | 'amazon' | 'car-part' | 'walmart' | 'recycler' | 'wholesale' | 'napa' | 'carquest';
export type PartCondition = 'new' | 'used';
export interface CatalogOffer {
  supplier: Supplier;
  supplierItemId: string;
  title: string;
  condition: PartCondition;
  manufacturer: string;
  partNumber: string;
  costCents: number;
  shippingCents: number;
  currency: 'USD';
  available: boolean;
  checkedAt: number;
  fitmentVerified: boolean;
  resaleAuthorized: boolean;
  fulfillmentAuthorized: boolean;
  imageReuseAuthorized: boolean;
  imageUrls: string[];
  requiredAttribution?: string;
}
export interface MarkupSettings { newBps: number; usedBps: number }
export const DEFAULT_MARKUPS: MarkupSettings = { newBps: 2500, usedBps: 5000 };
export function prepareCatalogOffer(offer: CatalogOffer, settings = DEFAULT_MARKUPS, now = Date.now()) {
  if (!offer.available || !offer.fitmentVerified || !offer.resaleAuthorized || !offer.fulfillmentAuthorized || offer.currency !== 'USD' || !offer.supplierItemId.trim() || !['new','used'].includes(offer.condition) || !Number.isFinite(offer.checkedAt) || offer.checkedAt > now || now - offer.checkedAt > 900000) return null;
  const pricing = calculatePartPrice(offer.costCents, offer.condition === 'new' ? settings.newBps : settings.usedBps, offer.shippingCents);
  return {
    internal: { supplier: offer.supplier, supplierItemId: offer.supplierItemId, ...pricing, checkedAt: offer.checkedAt },
    customer: { title: offer.title, condition: offer.condition, manufacturer: offer.manufacturer, partNumber: offer.partNumber, retailCents: pricing.retailCents, currency: 'USD' as const, imageUrls: offer.imageReuseAuthorized ? [...offer.imageUrls] : [], requiredAttribution: offer.requiredAttribution }
  };
}
