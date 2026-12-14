export const DEFAULT_PART_MARKUP_BPS = 5000;

/** All monetary inputs are integer cents; markup is basis points. */
export function calculatePartPrice(costCents: number, markupBps = DEFAULT_PART_MARKUP_BPS, shippingCents = 0) {
  for (const value of [costCents, markupBps, shippingCents]) {
    if (!Number.isSafeInteger(value) || value < 0) throw new RangeError('Invalid pricing input');
  }
  const landedCostCents = costCents + shippingCents;
  const numerator = landedCostCents * (10000 + markupBps);
  if (!Number.isSafeInteger(numerator)) throw new RangeError('Price exceeds supported range');
  const retailCents = Math.ceil(numerator / 10000);
  return { landedCostCents, retailCents, grossProfitCents: retailCents - landedCostCents };
}
