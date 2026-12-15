import { Sidebar } from "@/components/sidebar";
import { isSupabaseConfigured } from "@/lib/supabase/config";
import { createClient } from "@/lib/supabase/server";
import { assignSalonMember, changeSalonMemberRole, saveCommission } from "@/app/actions";
import { relatedValue } from "@/lib/supabase/relations";

export default async function SettingsPage() {
  if (!isSupabaseConfigured()) return <Setup />;
  const supabase = await createClient();
  const { data: { user } } = await supabase.auth.getUser();
  if (!user) return <Setup />;
  const [profileResult, employees, commissions, members] = await Promise.all([
    supabase.from("profiles").select("role").eq("id", user.id).maybeSingle(),
    supabase.from("employees").select("id, full_name").eq("employment_status", "active").order("full_name"),
    supabase.from("commission_settings").select("id, type, basis, percentage_basis_points, fixed_amount, effective_from, effective_to, employees(full_name)").order("effective_from", { ascending: false }).limit(100),
    supabase.from("profiles").select("id, full_name, role, employee_id").order("full_name")
  ]);
  if (profileResult.error || employees.error || commissions.error || members.error) {
    throw new Error(profileResult.error?.message ?? employees.error?.message ?? commissions.error?.message ?? members.error?.message);
  }
  const role = profileResult.data?.role;
  const canManageAccess = role === "owner" || role === "admin";

  return (
    <div className="app-shell"><Sidebar /><main className="main-content">
      <header className="page-header"><div><p className="eyebrow">CONFIGURATION</p><h1>Settings</h1></div></header>
      <section className="content-panel" style={{ marginBottom: 16 }}>
        <div className="toolbar"><div><p className="eyebrow">COMMISSIONS</p><h2>Add commission arrangement</h2></div></div>
        {canManageAccess && <form action={saveCommission} className="form-grid">
          <label>Employee<select name="employee_id" required defaultValue=""><option value="" disabled>Select employee</option>{(employees.data ?? []).map((employee) => <option key={employee.id} value={employee.id}>{employee.full_name}</option>)}</select></label>
          <label>Type<select name="type"><option value="percentage">Percentage</option><option value="fixed">Fixed value</option></select></label>
          <label>Percentage (%)<input name="percentage" type="number" min="0" max="100" step="0.01" defaultValue="40" /></label>
          <label>Fixed amount (KES)<input name="fixed_amount" type="number" min="0" step="0.01" defaultValue="0" /></label>
          <label>Effective from<input name="effective_from" type="date" required defaultValue={new Date().toISOString().slice(0, 10)} /></label>
          <div className="form-actions"><button className="primary-button" type="submit">Save arrangement</button></div>
        </form>}
      </section>
      {canManageAccess && (
        <section className="content-panel" style={{ marginBottom: 16 }}>
          <div className="toolbar"><div><p className="eyebrow">ACCESS CONTROL</p><h2>Assign a salon member</h2></div></div>
          <p>Invite the person through Supabase Auth first. Only verified accounts can be assigned here.</p>
          <form action={assignSalonMember} className="form-grid">
            <label>Email<input name="email" type="email" required /></label>
            <label>Role<select name="role" defaultValue="employee">
              <option value="employee">Employee</option><option value="manager">Manager</option>
              {role === "owner" && <option value="admin">Administrator</option>}
            </select></label>
            <label>Employee record<select name="employee_id" required defaultValue="">
              <option value="" disabled>Select employee</option>
              {(employees.data ?? []).map((employee) => <option key={employee.id} value={employee.id}>{employee.full_name}</option>)}
            </select></label>
            <div className="form-actions"><button className="primary-button" type="submit">Assign member</button></div>
          </form>
          <h3 style={{ marginTop: 24 }}>Current members</h3>
          {(members.data ?? []).map((member) => (
            member.id === user.id || (role === "admin" && ["owner", "admin"].includes(member.role))
              ? <p key={member.id}>{member.full_name ?? member.id} · {member.role}{member.id === user.id ? " (your account)" : ""}</p> :
            <form key={member.id} action={changeSalonMemberRole} className="form-grid" style={{ marginTop: 12 }}>
              <input type="hidden" name="user_id" value={member.id} />
              <label>Member<input value={member.full_name ?? member.id} readOnly /></label>
              <label>Role<select name="role" defaultValue={member.role}>
                {role === "owner" && <><option value="owner">Owner</option><option value="admin">Administrator</option></>}
                <option value="manager">Manager</option><option value="employee">Employee</option>
              </select></label>
              <label>Employee record<select name="employee_id" defaultValue={member.employee_id ?? ""}>
                <option value="">Not linked</option>
                {(employees.data ?? []).map((employee) => <option key={employee.id} value={employee.id}>{employee.full_name}</option>)}
              </select></label>
              <div className="form-actions"><button className="primary-button" type="submit">Update role</button></div>
            </form>
          ))}
        </section>
      )}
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
