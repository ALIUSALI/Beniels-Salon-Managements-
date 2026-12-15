import { BarChart3, CalendarDays, CreditCard, Users } from "lucide-react";
import { Sidebar } from "@/components/sidebar";
import { createClient } from "@/lib/supabase/server";
import { isSupabaseConfigured } from "@/lib/supabase/config";
import { redirect } from "next/navigation";

export default async function Home() {
  const configured = isSupabaseConfigured();
  let charged = 0;
  let collected = 0;
  let refunded = 0;
  let outstanding = 0;
  let commissions = 0;

  if (configured) {
    const supabase = await createClient();
    const { data: { user } } = await supabase.auth.getUser();
    if (!user) redirect("/login");
    const [profile, transactions, reversals] = await Promise.all([
      supabase.from("profiles").select("salon_id").eq("id", user.id).maybeSingle(),
      supabase
      .from("service_transactions")
      .select("id,amount_charged,amount_refunded,amount_paid,outstanding_balance,commission_amount"),
      supabase.from("commission_reversals").select("transaction_id, amount")
    ]);
    if (profile.error || transactions.error || reversals.error) {
      throw new Error(profile.error?.message ?? transactions.error?.message ?? reversals.error?.message);
    }
    if (!profile.data?.salon_id) redirect("/onboarding");
    const reversedByTransaction = new Map<string, number>();
    (reversals.data ?? []).forEach((row) => {
      reversedByTransaction.set(row.transaction_id, (reversedByTransaction.get(row.transaction_id) ?? 0) + Number(row.amount));
    });
    (transactions.data ?? []).forEach((row) => {
      charged += Number(row.amount_charged) - Number(row.amount_refunded);
      collected += Number(row.amount_paid);
      refunded += Number(row.amount_refunded);
      outstanding += Number(row.outstanding_balance);
      commissions += Number(row.commission_amount) - (reversedByTransaction.get(row.id) ?? 0);
    });
  }

  const metrics = [
    { label: "Net service charges", value: money(charged), icon: BarChart3 },
    { label: "Refunded", value: money(refunded), icon: CreditCard },
    { label: "Amount collected", value: money(collected), icon: CreditCard },
    { label: "Outstanding", value: money(outstanding), icon: BarChart3 },
    { label: "Employee commissions", value: money(commissions), icon: Users }
  ];

  return (
    <div className="app-shell">
      <Sidebar />
      <main className="main-content">
        <header className="page-header">
          <div><p className="eyebrow">TODAY</p><h1>Good morning</h1></div>
          <span className="status-chip">{configured ? "Supabase connected" : "Setup required"}</span>
        </header>
        {!configured && (
          <section className="setup-banner" role="status">
            <strong>Connect your Supabase project</strong>
            <p>Copy <code>.env.example</code> to <code>.env.local</code>, add your project URL and publishable key, then apply the Supabase migrations in order.</p>
          </section>
        )}
        <section className="metric-grid" aria-label="Business summary">
          {metrics.map(({ label, value, icon: Icon }) => (
            <article className="metric-card" key={label}>
              <div className="metric-icon"><Icon size={19} aria-hidden="true" /></div>
              <p>{label}</p><strong>{value}</strong>
            </article>
          ))}
        </section>
        <section className="dashboard-grid" style={{ marginTop: 16 }}>
          <article className="panel">
            <div className="toolbar"><h2>Today&apos;s activity</h2></div>
            <div className="empty-state"><CalendarDays size={28} /><p>{configured ? "View operational records in Transactions and Attendance" : "No data available until Supabase is connected"}</p></div>
          </article>
          <article className="panel">
            <div className="toolbar"><h2>Quick access</h2></div>
            <nav className="sidebar-nav">
              <a className="nav-item" href="/transactions">Record a service</a>
              <a className="nav-item" href="/attendance">Mark attendance</a>
              <a className="nav-item" href="/payments">Record payment</a>
            </nav>
          </article>
        </section>
      </main>
    </div>
  );
}

function money(value: number) {
  return `KES ${value.toLocaleString("en-KE", { minimumFractionDigits: 2, maximumFractionDigits: 2 })}`;
}
