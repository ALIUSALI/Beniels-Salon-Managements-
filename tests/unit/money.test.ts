import { describe, expect, it } from "vitest";
import {
  calculateCommissionReversal,
  calculateOutstanding,
  calculatePercentageCommission,
  calculateSalonShare,
  decimalToCents,
  getPaymentStatusAfterRefunds
} from "../../lib/finance/money";

describe("outstanding balance", () => {
  it("subtracts payments from the amount charged", () => {
    expect(calculateOutstanding(decimalToCents("1500"), decimalToCents("500"))).toBe(decimalToCents("1000"));
  });

  it("returns zero when the service is fully paid", () => {
    expect(calculateOutstanding(decimalToCents("1500"), decimalToCents("1500"))).toBe(0);
  });

  it("does not return a negative balance for overpayment", () => {
    expect(calculateOutstanding(decimalToCents("1500"), decimalToCents("1700"))).toBe(0);
  });

  it("calculates commissions and salon share", () => {
    const charged = decimalToCents("1000");
    const commission = calculatePercentageCommission(charged, 4000);
    expect(commission).toBe(decimalToCents("400"));
    expect(calculateSalonShare(charged, commission)).toBe(decimalToCents("600"));
  });

  it("reduces the balance by the refund adjustment without losing ledger precision", () => {
    expect(calculateOutstanding(100_000, 50_000, 50_000)).toBe(0);
    expect(getPaymentStatusAfterRefunds(100_000, 50_000, 50_000)).toBe("paid");
    expect(getPaymentStatusAfterRefunds(100_000, 0, 100_000)).toBe("refunded");
  });

  it("reverses commission proportionally and incrementally across partial refunds", () => {
    const originalCharge = decimalToCents("1000");
    const originalCommission = decimalToCents("400");
    const firstReversal = calculateCommissionReversal(originalCommission, decimalToCents("250"), originalCharge);
    const secondReversal = calculateCommissionReversal(
      originalCommission,
      decimalToCents("500"),
      originalCharge,
      firstReversal
    );

    expect(firstReversal).toBe(decimalToCents("100"));
    expect(secondReversal).toBe(decimalToCents("100"));
    expect(firstReversal + secondReversal).toBe(decimalToCents("200"));
  });

  it("caps cumulative commission reversals at the original commission", () => {
    expect(calculateCommissionReversal(400, 1000, 1000, 400)).toBe(0);
  });

  it("rounds cumulative proportional reversals to the nearest cent", () => {
    expect(calculateCommissionReversal(1, 1, 2)).toBe(1);
    expect(() => calculateCommissionReversal(400, 1001, 1000)).toThrow("Invalid cumulative refund");
  });
});
