import { describe, expect, it } from "vitest";
import { calculateOutstanding, calculatePercentageCommission, calculateSalonShare, decimalToCents } from "../../lib/finance/money";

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
});
