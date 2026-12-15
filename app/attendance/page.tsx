import { Sidebar } from "@/components/sidebar";
import { isSupabaseConfigured } from "@/lib/supabase/config";
import { createClient } from "@/lib/supabase/server";
import { recordAttendance } from "@/app/actions";
import { relatedValue } from "@/lib/supabase/relations";

export default async function AttendancePage() {
  if (!isSupabaseConfigured()) return <Setup title="Attendance" />;
  const supabase = await createClient();
  const { data: { user } } = await supabase.auth.getUser();
  if (!user) return <Setup title="Attendance" />;
  const [profile, employeesResult, attendanceResult] = await Promise.all([
    supabase.from("profiles").select("role").eq("id", user.id).maybeSingle(),
    supabase.from("employees").select("id, full_name").eq("employment_status", "active").order("full_name"),
    supabase.from("attendance").select("id, attendance_date, status, check_in_time, notes, employees(full_name)").order("attendance_date", { ascending: false }).limit(100)
  ]);
  if (profile.error || employeesResult.error || attendanceResult.error) {
    throw new Error(profile.error?.message ?? employeesResult.error?.message ?? attendanceResult.error?.message);
  }
  const employees = employeesResult.data ?? [];
  const records = attendanceResult.data ?? [];
  const canManageAttendance = ["owner", "admin", "manager"].includes(profile.data?.role ?? "");

  return (
    <div className="app-shell"><Sidebar /><main className="main-content">
      <header className="page-header"><div><p className="eyebrow">DAILY RECORD</p><h1>Attendance</h1></div></header>
      {canManageAttendance && <section className="content-panel" style={{ marginBottom: 16 }}>
        <form action={recordAttendance} className="form-grid">
          <label>Employee<select name="employee_id" required defaultValue=""><option value="" disabled>Select employee</option>{employees.map((employee) => <option key={employee.id} value={employee.id}>{employee.full_name}</option>)}</select></label>
          <label>Date<input name="attendance_date" type="date" required defaultValue={new Date().toISOString().slice(0, 10)} /></label>
          <label>Status<select name="status"><option value="present">Present</option><option value="late">Late</option><option value="absent">Absent</option><option value="half_day">Half day</option><option value="approved_leave">Approved leave</option><option value="off_day">Off day</option></select></label>
          <label>Check-in time<input name="check_in_time" type="time" /></label>
          <label className="full-width">Notes<textarea name="notes" rows={2} /></label>
          <div className="form-actions"><button className="primary-button" type="submit">Save attendance</button></div>
        </form>
      </section>}
      <section className="content-panel">
        {records.length ? (
          <table className="data-table"><thead><tr><th>Date</th><th>Employee</th><th>Status</th><th>Check-in</th><th>Notes</th></tr></thead><tbody>
            {records.map((record) => (
              <tr key={record.id}><td>{record.attendance_date}</td><td>{relatedValue(record.employees, "full_name")}</td><td><span className={`status-badge ${record.status}`}>{record.status.replace("_", " ")}</span></td><td>{record.check_in_time ?? "-"}</td><td>{record.notes ?? "-"}</td></tr>
            ))}
          </tbody></table>
        ) : <div className="empty-state"><p>No attendance records</p><span>Record the first employee attendance above.</span></div>}
      </section>
    </main></div>
  );
}

function Setup({ title }: { title: string }) {
  return <div className="app-shell"><Sidebar /><main className="main-content"><header className="page-header"><div><p className="eyebrow">SETUP REQUIRED</p><h1>{title}</h1></div></header><section className="setup-banner"><strong>Connect Supabase to use this module.</strong></section></main></div>;
}
