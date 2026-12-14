import { Sidebar } from "@/components/sidebar";
import { isSupabaseConfigured } from "@/lib/supabase/config";
import { createClient } from "@/lib/supabase/server";
import { recordTransaction } from "@/app/actions";
import { relatedValue } from "@/lib/supabase/relations";

export default async function TransactionsPage() {
  if (!isSupabaseConfigured()) return <Setup />;
  const supabase = await createClient();
  const [employees, services, transactions] = await Promise.all([
    supabase.from("employees").select("id, full_name").eq("employment_status", "active").order("full_name"),
    supabase.from("services").select("id, name").eq("is_active", true).order("name"),
    supabase.from("service_transactions").select("id, transaction_reference, transaction_date, amount_charged, amount_paid, outstanding_balance, payment_status, commission_amount, salon_share, employees(full_name)").order("transaction_date", { ascending: false }).limit(100)
  ]);

  return (
    <div className="app-shell"><Sidebar /><main className="main-content">
      <header className="page-header"><div><p className="eyebrow">SERVICE WORKFLOW</p><h1>Transactions</h1></div></header>
      <section className="content-panel" style={{ marginBottom: 16 }}>
        <form action={recordTransaction} className="form-grid">
          <label>Employee<select name="employee_id" required defaultValue=""><option value="" disabled>Select employee</option>{(employees.data ?? []).map((employee) => <option key={employee.id} value={employee.id}>{employee.full_name}</option>)}</select></label>
          <label>Service<select name="service_id" required defaultValue=""><option value="" disabled>Select service</option>{(services.data ?? []).map((service) => <option key={service.id} value={service.id}>{service.name}</option>)}</select></label>
          <label>Amount charged (KES)<input name="amount_charged" type="number" min="0" step="0.01" required /></label>
          <label>Discount (KES)<input name="discount" type="number" min="0" step="0.01" defaultValue="0" /></label>
          <label>Amount paid (KES)<input name="amount_paid" type="number" min="0" step="0.01" defaultValue="0" /></label>
          <div className="form-actions"><button className="primary-button" type="submit">Record service</button></div>
        </form>
      </section>
      <section className="content-panel">
        {transactions.data?.length ? (
          <table className="data-table"><thead><tr><th>Reference</th><th>Employee</th><th>Charged</th><th>Paid</th><th>Outstanding</th><th>Commission</th><th>Status</th></tr></thead><tbody>
            {transactions.data.map((transaction) => (
              <tr key={transaction.id}><td><strong>{transaction.transaction_reference}</strong></td><td>{relatedValue(transaction.employees, "full_name")}</td><td>{money(transaction.amount_charged)}</td><td>{money(transaction.amount_paid)}</td><td>{money(transaction.outstanding_balance)}</td><td>{money(transaction.commission_amount)}</td><td><span className={`status-badge ${transaction.payment_status}`}>{transaction.payment_status.replace("_", " ")}</span></td></tr>
            ))}
          </tbody></table>
        ) : <div className="empty-state"><p>No service transactions</p><span>Record the first paid or outstanding service above.</span></div>}
      </section>
    </main></div>
  );
}

function money(value: number | string) { return `KES ${Number(value).toFixed(2)}`; }
function Setup() { return <div className="app-shell"><Sidebar /><main className="main-content"><header className="page-header"><div><p className="eyebrow">SETUP REQUIRED</p><h1>Transactions</h1></div></header><section className="setup-banner"><strong>Connect Supabase to use this module.</strong></section></main></div>; }
