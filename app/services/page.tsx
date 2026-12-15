import { Sidebar } from "@/components/sidebar";
import { isSupabaseConfigured } from "@/lib/supabase/config";
import { createClient } from "@/lib/supabase/server";
import { createService } from "@/app/actions";

export default async function ServicesPage() {
  if (!isSupabaseConfigured()) return <Setup title="Services" />;
  const supabase = await createClient();
  const { data: { user } } = await supabase.auth.getUser();
  if (!user) return <Setup title="Services" />;
  const [profile, servicesResult] = await Promise.all([
    supabase.from("profiles").select("role").eq("id", user.id).maybeSingle(),
    supabase.from("services").select("id, name, description, catalogue_price, is_active").order("name")
  ]);
  if (profile.error || servicesResult.error) throw new Error(profile.error?.message ?? servicesResult.error?.message);
  const services = servicesResult.data;
  const canManageServices = profile.data?.role === "owner" || profile.data?.role === "admin";

  return (
    <div className="app-shell"><Sidebar /><main className="main-content">
      <header className="page-header"><div><p className="eyebrow">CATALOGUE</p><h1>Services</h1></div></header>
      {canManageServices && <section className="content-panel" style={{ marginBottom: 16 }}>
        <form action={createService} className="form-grid">
          <label>Service name<input name="name" required /></label>
          <label>Catalogue price (KES)<input name="catalogue_price" type="number" min="0" step="0.01" /></label>
          <label className="full-width">Description<textarea name="description" rows={2} /></label>
          <input type="hidden" name="is_active" value="true" />
          <div className="form-actions"><button className="primary-button" type="submit">Add service</button></div>
        </form>
      </section>}
      <section className="content-panel">
        {services?.length ? (
          <table className="data-table"><thead><tr><th>Service</th><th>Catalogue price</th><th>Status</th></tr></thead><tbody>
            {services.map((service) => (
              <tr key={service.id}><td><strong>{service.name}</strong><br /><span style={{ color: "#817681" }}>{service.description ?? ""}</span></td><td>{service.catalogue_price ? `KES ${Number(service.catalogue_price).toFixed(2)}` : "-"}</td><td><span className={`status-badge ${service.is_active ? "active" : "inactive"}`}>{service.is_active ? "Active" : "Inactive"}</span></td></tr>
            ))}
          </tbody></table>
        ) : <div className="empty-state"><p>No services yet</p><span>Add the salon services your team performs.</span></div>}
      </section>
    </main></div>
  );
}

function Setup({ title }: { title: string }) {
  return <div className="app-shell"><Sidebar /><main className="main-content"><header className="page-header"><div><p className="eyebrow">SETUP REQUIRED</p><h1>{title}</h1></div></header><section className="setup-banner"><strong>Connect Supabase to use this module.</strong></section></main></div>;
}
