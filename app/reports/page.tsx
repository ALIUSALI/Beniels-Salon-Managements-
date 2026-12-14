import { Sidebar } from "@/components/sidebar";
import { isSupabaseConfigured } from "@/lib/supabase/config";
import { createClient } from "@/lib/supabase/server";
import { relatedValue } from "@/lib/supabase/relations";

export default async function ReportsPage() {
  if (!isSupabaseConfigured()) return <Setup />;
  const supabase = await createClient();
  const [transactions, attendance, employees, services] = await Promise.all([
    supabase.from("service_transactions").select("amount_charged, amount_paid, outstanding_balance, commission_amount, salon_share, employee_id, employees(full_name)").order("transaction_date", { ascending: false }).limit(1000),
    supabase.from("attendance").select("id"),
    supabase.from("employees").select("id, full_name"),
    supabase.from("transaction_items").select("service_name, amount_charged")
  ]);

  const rows = transactions.data ?? [];
  const charged = rows.reduce((sum, row) => sum + Number(row.amount_charged), 0);
  const collected = rows.reduce((sum, row) => sum + Number(row.amount_paid), 0);
  const outstanding = rows.reduce((sum, row) => sum + Number(row.outstanding_balance), 0);
  const commissions = rows.reduce((sum, row) => sum + Number(row.commission_amount), 0);
  const salonShare = rows.reduce((sum, row) => sum + Number(row.salon_share), 0);

  const employeeTotals = new Map<string, { name: string; charged: number; commission: number; count: number }>();
  rows.forEach((row) => {
    const name = relatedValue(row.employees, "full_name");
    const current = employeeTotals.get(name) ?? { name, charged: 0, commission: 0, count: 0 };
    current.charged += Number(row.amount_charged);
    current.commission += Number(row.commission_amount);
    current.count += 1;
    employeeTotals.set(name, current);
  });

  const serviceTotals = new Map<string, { revenue: number; count: number }>();
  (services.data ?? []).forEach((item) => {
    const current = serviceTotals.get(item.service_name) ?? { revenue: 0, count: 0 };
    current.revenue += Number(item.amount_charged);
    current.count += 1;
    serviceTotals.set(item.service_name, current);
  });

  return (
    <div className="app-shell"><Sidebar /><main className="main-content">
      <header className="page-header"><div><p className="eyebrow">ANALYTICS</p><h1>Reports</h1></div></header>
      <section className="metric-grid">
        <Metric label="Total charged" value={money(charged)} />
        <Metric label="Amount collected" value={money(collected)} />
        <Metric label="Outstanding" value={money(outstanding)} />
        <Metric label="Commissions" value={money(commissions)} />
      </section>
      <section className="dashboard-grid">
        <article className="panel">
          <div className="panel-header"><div><p className="eyebrow">EMPLOYEE PERFORMANCE</p><h2>Generated charges</h2></div></div>
          {employeeTotals.size ? (
            <table className="data-table"><thead><tr><th>Employee</th><th>Transactions</th><th>Charged</th><th>Commission</th></tr></thead><tbody>
              {[...employeeTotals.values()].sort((a, b) => b.charged - a.charged).map((row) => (
                <tr key={row.name}><td><strong>{row.name}</strong></td><td>{row.count}</td><td>{money(row.charged)}</td><td>{money(row.commission)}</td></tr>
              ))}
            </tbody></table>
          ) : <div className="empty-state"><p>No employee performance data</p></div>}
        </article>
        <article className="panel">
          <div className="panel-header"><div><p className="eyebrow">SERVICE PERFORMANCE</p><h2>Popularity</h2></div></div>
          {serviceTotals.size ? (
            <table className="data-table"><thead><tr><th>Service</th><th>Count</th><th>Revenue</th></tr></thead><tbody>
              {[...serviceTotals.entries()].sort((a, b) => b[1].count - a[1].count).map(([name, row]) => (
                <tr key={name}><td><strong>{name}</strong></td><td>{row.count}</td><td>{money(row.revenue)}</td></tr>
              ))}
            </tbody></table>
          ) : <div className="empty-state"><p>No service performance data</p></div>}
        </article>
      </section>
      <section className="content-panel" style={{ marginTop: 16 }}>
        <p className="eyebrow">SALON EARNINGS</p>
        <h2 style={{ marginTop: 4 }}>KES {salonShare.toLocaleString("en-KE", { minimumFractionDigits: 2, maximumFractionDigits: 2 })}</h2>
        <p style={{ color: "#817681", fontSize: 12, marginTop: 6 }}>{employees.data?.length ?? 0} employees · {attendance.data?.length ?? 0} attendance records</p>
      </section>
    </main></div>
  );
}

function Metric({ label, value }: { label: string; value: string }) {
  return <article className="metric-card"><p>{label}</p><strong>{value}</strong></article>;
}

function money(value: number) {
  return `KES ${value.toLocaleString("en-KE", { minimumFractionDigits: 2, maximumFractionDigits: 2 })}`;
}

function Setup() { return <div className="app-shell"><Sidebar /><main className="main-content"><header className="page-header"><div><p className="eyebrow">SETUP REQUIRED</p><h1>Reports</h1></div></header><section className="setup-banner"><strong>Connect Supabase to use this module.</strong></section></main></div>; }
