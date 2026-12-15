export function decimalToCents(value: string | number): number {
  const raw = typeof value === "number" ? value.toString() : value.trim();
  if (!/^\d+(?:\.\d{1,2})?$/.test(raw)) throw new Error("Invalid monetary amount");
  const [whole, fraction = ""] = raw.split(".");
  return Number(whole) * 100 + Number(fraction.padEnd(2, "0"));
}

export function centsToDecimal(cents: number): string {
  if (!Number.isInteger(cents) || cents < 0) throw new Error("Invalid cents amount");
  return `${Math.floor(cents / 100)}.${String(cents % 100).padStart(2, "0")}`;
}

export function calculateOutstanding(chargedCents: number, paidCents: number, refundedCents = 0): number {
  return Math.max(0, chargedCents - refundedCents - paidCents);
}

export function getPaymentStatus(chargedCents: number, paidCents: number):
  "unpaid" | "partially_paid" | "paid" | "refunded" {
  return getPaymentStatusAfterRefunds(chargedCents, paidCents, 0);
}

export function getPaymentStatusAfterRefunds(
  chargedCents: number,
  paidCents: number,
  refundedCents: number
): "unpaid" | "partially_paid" | "paid" | "refunded" {
  if (chargedCents > 0 && refundedCents === chargedCents) return "refunded";
  const adjustedCharge = chargedCents - refundedCents;
  if (paidCents <= 0) return "unpaid";
  if (paidCents >= adjustedCharge) return "paid";
  return "partially_paid";
}

export function calculatePercentageCommission(basisCents: number, basisPoints: number): number {
  if (!Number.isInteger(basisCents) || basisCents < 0) throw new Error("Invalid commission basis");
  if (!Number.isInteger(basisPoints) || basisPoints < 0) throw new Error("Invalid commission percentage");
  return Math.round((basisCents * basisPoints) / 10000);
}

export function calculateSalonShare(chargedCents: number, commissionCents: number): number {
  return Math.max(0, chargedCents - commissionCents);
}

export function calculateCommissionReversal(
  originalCommissionCents: number,
  cumulativeRefundCents: number,
  originalChargeCents: number,
  priorReversalCents = 0
): number {
  if (!Number.isInteger(originalCommissionCents) || originalCommissionCents < 0) {
    throw new Error("Invalid original commission");
  }
  if (!Number.isInteger(originalChargeCents) || originalChargeCents <= 0) {
    throw new Error("Invalid original charge");
  }
  if (originalCommissionCents > originalChargeCents) {
    throw new Error("Original commission exceeds the service charge");
  }
  if (!Number.isInteger(cumulativeRefundCents) || cumulativeRefundCents < 0 || cumulativeRefundCents > originalChargeCents) {
    throw new Error("Invalid cumulative refund");
  }
  if (!Number.isInteger(priorReversalCents) || priorReversalCents < 0 || priorReversalCents > originalCommissionCents) {
    throw new Error("Invalid prior commission reversal");
  }

  const numerator = BigInt(originalCommissionCents) * BigInt(cumulativeRefundCents);
  const denominator = BigInt(originalChargeCents);
  const roundedTarget = Number((numerator + denominator / BigInt(2)) / denominator);
  return Math.max(0, Math.min(originalCommissionCents, roundedTarget) - priorReversalCents);
}
