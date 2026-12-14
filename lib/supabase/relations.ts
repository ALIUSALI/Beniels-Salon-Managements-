export function relatedValue(
  value: unknown,
  key: "full_name" | "transaction_reference"
): string {
  if (Array.isArray(value)) {
    const first = value[0] as Record<string, unknown> | undefined;
    return typeof first?.[key] === "string" ? String(first[key]) : "-";
  }
  if (value && typeof value === "object") {
    const record = value as Record<string, unknown>;
    return typeof record[key] === "string" ? String(record[key]) : "-";
  }
  return "-";
}
