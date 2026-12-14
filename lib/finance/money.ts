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

export function calculateOutstanding(chargedCents: number, paidCents: number): number {
  return Math.max(0, chargedCents - paidCents);
}

export function getPaymentStatus(chargedCents: number, paidCents: number):
  "unpaid" | "partially_paid" | "paid" {
  if (paidCents <= 0) return "unpaid";
  if (paidCents >= chargedCents) return "paid";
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
