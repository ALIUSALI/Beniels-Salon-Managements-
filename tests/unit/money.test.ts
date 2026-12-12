import { describe, expect, it } from "vitest";

function outstandingBalance(amountCharged: number, amountPaid: number): number {
  return Math.max(0, amountCharged - amountPaid);
}

describe("outstanding balance", () => {
  it("subtracts payments from the amount charged", () => {
    expect(outstandingBalance(1500, 500)).toBe(1000);
  });

  it("returns zero when the service is fully paid", () => {
    expect(outstandingBalance(1500, 1500)).toBe(0);
  });

  it("does not return a negative balance for overpayment", () => {
    expect(outstandingBalance(1500, 1700)).toBe(0);
  });
});
