import { Sidebar } from "@/components/sidebar";
import { isSupabaseConfigured } from "@/lib/supabase/config";
import { createClient } from "@/lib/supabase/server";
import { randomUUID } from "node:crypto";
import { recordPayment, recordRefund } from "@/app/actions";
import { relatedValue } from "@/lib/supabase/relations";

export default async function PaymentsPage() {
  if (!isSupabaseConfigured()) return <Setup />;
  const supabase = await createClient();
  const { data: { user } } = await supabase.auth.getUser();
  if (!user) return <Setup />;
  const [profile, outstanding, payments, reversals] = await Promise.all([
    supabase.from("profiles").select("role").eq("id", user.id).maybeSingle(),
    supabase.from("service_transactions").select("id, transaction_reference, outstanding_balance, employees(full_name)").gt("outstanding_balance", 0).order("transaction_date", { ascending: false }),
    supabase.from("payments").select("id, payment_reference, transaction_id, amount, entry_type, original_payment_id, payment_method, payment_date, notes, service_transactions(transaction_reference)").order("payment_date", { ascending: false }).limit(200),
    supabase.from("commission_reversals").select("id, refund_payment_id, amount, reason, created_at").order("created_at", { ascending: false }).limit(100)
  ]);
  if (profile.error || outstanding.error || payments.error || reversals.error) {
    throw new Error(profile.error?.message ?? outstanding.error?.message ?? payments.error?.message ?? reversals.error?.message);
  }
  const role = profile.data?.role;
  const canRefund = role === "owner" || role === "admin";
  const refundedByReceipt = new Map<string, number>();
  const paymentById = new Map((payments.data ?? []).map((payment) => [payment.id, payment]));
  (payments.data ?? []).forEach((payment) => {
    if (payment.entry_type === "refund" && payment.original_payment_id) {
      refundedByReceipt.set(
        payment.original_payment_id,
        (refundedByReceipt.get(payment.original_payment_id) ?? 0) + Number(payment.amount)
      );
    }
  });

  return (
    <div className="app-shell"><Sidebar /><main className="main-content">
      <header className="page-header"><div><p className="eyebrow">COLLECTIONS</p><h1>Payments</h1></div></header>
      <section className="content-panel" style={{ marginBottom: 16 }}>
        <form action={recordPayment} className="form-grid">
          <label>Outstanding transaction<select name="transaction_id" required defaultValue=""><option value="" disabled>Select transaction</option>{(outstanding.data ?? []).map((transaction) => <option key={transaction.id} value={transaction.id}>{transaction.transaction_reference} — KES {Number(transaction.outstanding_balance).toFixed(2)}</option>)}</select></label>
          <label>Amount (KES)<input name="amount" type="number" min="0.01" step="0.01" required /></label>
          <label>Payment method<select name="payment_method"><option>Cash</option><option>M-Pesa</option><option>Bank transfer</option><option>Other</option></select></label>
          <label>Notes<input name="notes" /></label>
          <input type="hidden" name="idempotency_key" value={randomUUID()} />
          <div className="form-actions"><button className="primary-button" type="submit">Record payment</button></div>
        </form>
      </section>
      <section className="content-panel">
        {payments.data?.length ? (
          <table className="data-table"><thead><tr><th>Entry</th><th>Transaction</th><th>Amount</th><th>Method</th><th>Date</th><th>Notes / refund</th></tr></thead><tbody>
            {payments.data.map((payment) => (
              <tr key={payment.id}>
                <td><strong>{payment.payment_reference}</strong><br />{payment.entry_type}</td>
                <td>{relatedValue(payment.service_transactions, "transaction_reference")}</td>
                <td>{payment.entry_type === "refund" ? "−" : ""}KES {Number(payment.amount).toFixed(2)}</td>
                <td>{payment.payment_method}</td>
                <td>{new Date(payment.payment_date).toLocaleDateString("en-KE")}</td>
                <td>
                  {payment.notes ?? "-"}
                  {canRefund && payment.entry_type === "receipt" &&
                    Number(payment.amount) > (refundedByReceipt.get(payment.id) ?? 0) && (
                    <form action={recordRefund} className="form-grid" style={{ minWidth: 280, marginTop: 8 }}>
                      <input type="hidden" name="original_payment_id" value={payment.id} />
                      <input type="hidden" name="idempotency_key" value={randomUUID()} />
                      <label>Refund remaining: KES {(Number(payment.amount) - (refundedByReceipt.get(payment.id) ?? 0)).toFixed(2)}
                        <input name="amount" type="number" min="0.01" max={(Number(payment.amount) - (refundedByReceipt.get(payment.id) ?? 0)).toFixed(2)} step="0.01" required />
                      </label>
                      <label>Reason<input name="reason" minLength={3} maxLength={500} required /></label>
                      <button className="primary-button" type="submit">Record refund</button>
                    </form>
                  )}
                </td>
              </tr>
            ))}
          </tbody></table>
        ) : <div className="empty-state"><p>No payments recorded</p><span>Payments allocated to service transactions will appear here.</span></div>}
      </section>
      {canRefund && (reversals.data?.length ?? 0) > 0 && (
        <section className="content-panel" style={{ marginTop: 16 }}>
          <h2>Commission reversals</h2>
          <table className="data-table"><thead><tr><th>Refund</th><th>Amount reversed</th><th>Reason</th><th>Date</th></tr></thead><tbody>
            {reversals.data?.map((reversal) => {
              const refund = paymentById.get(reversal.refund_payment_id);
              return <tr key={reversal.id}><td>{refund?.payment_reference ?? "Refund"}</td><td>KES {Number(reversal.amount).toFixed(2)}</td><td>{reversal.reason}</td><td>{new Date(reversal.created_at).toLocaleDateString("en-KE")}</td></tr>;
            })}
          </tbody></table>
        </section>
      )}
    </main></div>
  );
}

function Setup() { return <div className="app-shell"><Sidebar /><main className="main-content"><header className="page-header"><div><p className="eyebrow">SETUP REQUIRED</p><h1>Payments</h1></div></header><section className="setup-banner"><strong>Connect Supabase to use this module.</strong></section></main></div>; }
