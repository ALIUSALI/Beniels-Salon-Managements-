import { Sidebar } from "@/components/sidebar";
import { isSupabaseConfigured } from "@/lib/supabase/config";
import { createClient } from "@/lib/supabase/server";
import { recordPayment } from "@/app/actions";
import { relatedValue } from "@/lib/supabase/relations";

export default async function PaymentsPage() {
  if (!isSupabaseConfigured()) return <Setup />;
  const supabase = await createClient();
  const [outstanding, payments] = await Promise.all([
    supabase.from("service_transactions").select("id, transaction_reference, outstanding_balance, employees(full_name)").gt("outstanding_balance", 0).order("transaction_date", { ascending: false }),
    supabase.from("payments").select("id, payment_reference, amount, payment_method, payment_date, notes, service_transactions(transaction_reference)").order("payment_date", { ascending: false }).limit(100)
  ]);

  return (
    <div className="app-shell"><Sidebar /><main className="main-content">
      <header className="page-header"><div><p className="eyebrow">COLLECTIONS</p><h1>Payments</h1></div></header>
      <section className="content-panel" style={{ marginBottom: 16 }}>
        <form action={recordPayment} className="form-grid">
          <label>Outstanding transaction<select name="transaction_id" required defaultValue=""><option value="" disabled>Select transaction</option>{(outstanding.data ?? []).map((transaction) => <option key={transaction.id} value={transaction.id}>{transaction.transaction_reference} — KES {Number(transaction.outstanding_balance).toFixed(2)}</option>)}</select></label>
          <label>Amount (KES)<input name="amount" type="number" min="0.01" step="0.01" required /></label>
          <label>Payment method<select name="payment_method"><option>Cash</option><option>M-Pesa</option><option>Bank transfer</option><option>Other</option></select></label>
          <label>Notes<input name="notes" /></label>
          <div className="form-actions"><button className="primary-button" type="submit">Record payment</button></div>
        </form>
      </section>
      <section className="content-panel">
        {payments.data?.length ? (
          <table className="data-table"><thead><tr><th>Reference</th><th>Transaction</th><th>Amount</th><th>Method</th><th>Date</th></tr></thead><tbody>
            {payments.data.map((payment) => (
              <tr key={payment.id}><td><strong>{payment.payment_reference}</strong></td><td>{relatedValue(payment.service_transactions, "transaction_reference")}</td><td>KES {Number(payment.amount).toFixed(2)}</td><td>{payment.payment_method}</td><td>{new Date(payment.payment_date).toLocaleDateString("en-KE")}</td></tr>
            ))}
          </tbody></table>
        ) : <div className="empty-state"><p>No payments recorded</p><span>Payments allocated to service transactions will appear here.</span></div>}
      </section>
    </main></div>
  );
}

function Setup() { return <div className="app-shell"><Sidebar /><main className="main-content"><header className="page-header"><div><p className="eyebrow">SETUP REQUIRED</p><h1>Payments</h1></div></header><section className="setup-banner"><strong>Connect Supabase to use this module.</strong></section></main></div>; }
