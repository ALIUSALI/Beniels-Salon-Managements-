import { Sidebar } from "@/components/sidebar";
import { createEmployee } from "@/app/actions";
import { createClient } from "@/lib/supabase/server";
import { isSupabaseConfigured } from "@/lib/supabase/config";

export default async function EmployeesPage() {
  if (!isSupabaseConfigured()) return <Setup />;
  const supabase = await createClient();
  const { data: { user } } = await supabase.auth.getUser();
  if (!user) return <Setup />;
  const [profile, employeesResult] = await Promise.all([
    supabase.from("profiles").select("role").eq("id", user.id).maybeSingle(),
    supabase.from("employees")
    .select("id,full_name,phone,email,position,employment_status,date_joined")
    .order("full_name")
  ]);
  if (profile.error || employeesResult.error) throw new Error(profile.error?.message ?? employeesResult.error?.message);
  const employees = employeesResult.data;
  const canManageEmployees = profile.data?.role === "owner" || profile.data?.role === "admin";
  return (
    <div className="app-shell"><Sidebar /><main className="main-content">
      <header className="page-header"><div><p className="eyebrow">TEAM</p><h1>Employees</h1></div></header>
      {canManageEmployees && <section className="content-panel">
        <form action={createEmployee} className="form-grid">
          <label>Full name<input name="full_name" required /></label>
          <label>Position<input name="position" /></label>
          <label>Phone<input name="phone" type="tel" /></label>
          <label>Email<input name="email" type="email" /></label>
          <label>Date joined<input name="date_joined" type="date" defaultValue={new Date().toISOString().slice(0, 10)} /></label>
          <label>Status<select name="employment_status"><option value="active">Active</option><option value="inactive">Inactive</option></select></label>
          <label className="full-width">Notes<textarea name="notes" rows={3} /></label>
          <div className="form-actions"><button className="primary-button" type="submit">Add employee</button></div>
        </form>
      </section>}
      <section className="content-panel" style={{ marginTop: 16 }}>
        {employees?.length ? <table className="data-table"><thead><tr><th>Name</th><th>Position</th><th>Phone</th><th>Status</th></tr></thead><tbody>
          {employees.map((employee) => <tr key={employee.id}><td><strong>{employee.full_name}</strong></td><td>{employee.position ?? "-"}</td><td>{employee.phone ?? "-"}</td><td>{employee.employment_status}</td></tr>)}
        </tbody></table> : <div className="empty-state"><p>No employees yet</p></div>}
      </section>
    </main></div>
  );
}

function Setup() {
  return <div className="app-shell"><Sidebar /><main className="main-content"><header className="page-header"><h1>Employees</h1></header><section className="setup-banner"><strong>Connect Supabase to use this module.</strong></section></main></div>;
}
