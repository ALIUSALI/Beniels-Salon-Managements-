import { Sidebar } from "@/components/sidebar";
import { isSupabaseConfigured } from "@/lib/supabase/config";
import { createClient } from "@/lib/supabase/server";
import { saveCommission } from "@/app/actions";
import { relatedValue } from "@/lib/supabase/relations";

export default async function SettingsPage() {
  if (!isSupabaseConfigured()) return <Setup />;
  const supabase = await createClient();
  const [employees, commissions] = await Promise.all([
    supabase.from("employees").select("id, full_name").eq("employment_status", "active").order("full_name"),
    supabase.from("commission_settings").select("id, type, basis, percentage_basis_points, fixed_amount, effective_from, effective_to, employees(full_name)").order("effective_from", { ascending: false }).limit(100)
  ]);

  return (
    <div className="app-shell"><Sidebar /><main className="main-content">
      <header className="page-header"><div><p className="eyebrow">CONFIGURATION</p><h1>Settings</h1></div></header>
      <section className="content-panel" style={{ marginBottom: 16 }}>
        <div className="toolbar"><div><p className="eyebrow">COMMISSIONS</p><h2>Add commission arrangement</h2></div></div>
        <form action={saveCommission} className="form-grid">
          <label>Employee<select name="employee_id" required defaultValue=""><option value="" disabled>Select employee</option>{(employees.data ?? []).map((employee) => <option key={employee.id} value={employee.id}>{employee.full_name}</option>)}</select></label>
          <label>Type<select name="type"><option value="percentage">Percentage</option><option value="fixed">Fixed value</option></select></label>
          <label>Percentage (%)<input name="percentage" type="number" min="0" max="100" step="0.01" defaultValue="40" /></label>
          <label>Fixed amount (KES)<input name="fixed_amount" type="number" min="0" step="0.01" defaultValue="0" /></label>
          <label>Effective from<input name="effective_from" type="date" required defaultValue={new Date().toISOString().slice(0, 10)} /></label>
          <div className="form-actions"><button className="primary-button" type="submit">Save arrangement</button></div>
        </form>
      </section>
      <section className="content-panel">
        {commissions.data?.length ? (
          <table className="data-table"><thead><tr><th>Employee</th><th>Basis</th><th>Arrangement</th><th>Effective from</th></tr></thead><tbody>
            {commissions.data.map((commission) => (
              <tr key={commission.id}><td>{relatedValue(commission.employees, "full_name")}</td><td>Amount charged</td><td>{commission.type === "percentage" ? `${Number(commission.percentage_basis_points) / 100}%` : `KES ${Number(commission.fixed_amount).toFixed(2)} fixed`}</td><td>{commission.effective_from}</td></tr>
            ))}
          </tbody></table>
        ) : <div className="empty-state"><p>No commission arrangements</p><span>Without an arrangement, a transaction has no employee commission.</span></div>}
      </section>
    </main></div>
  );
}

function Setup() { return <div className="app-shell"><Sidebar /><main className="main-content"><header className="page-header"><div><p className="eyebrow">SETUP REQUIRED</p><h1>Settings</h1></div></header><section className="setup-banner"><strong>Connect Supabase to use this module.</strong></section></main></div>; }
