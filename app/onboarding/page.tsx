import { redirect } from "next/navigation";
import { registerSalon } from "@/app/actions";
import { isSupabaseConfigured } from "@/lib/supabase/config";
import { createClient } from "@/lib/supabase/server";

export default async function OnboardingPage() {
  if (!isSupabaseConfigured()) {
    return <main style={{ maxWidth: 520, margin: "10vh auto", padding: 24 }}><h1>Supabase setup required</h1><p>Configure the Supabase project before registering a salon.</p></main>;
  }

  const supabase = await createClient();
  const { data: { user } } = await supabase.auth.getUser();
  if (!user) redirect("/login");
  const { data: profile, error } = await supabase
    .from("profiles")
    .select("salon_id")
    .eq("id", user.id)
    .maybeSingle();
  if (error) throw new Error(error.message);
  if (profile?.salon_id) redirect("/");

  return (
    <main style={{ minHeight: "100vh", display: "grid", placeItems: "center", padding: 24 }}>
      <section className="content-panel" style={{ width: "min(520px, 100%)" }}>
        <p className="eyebrow">FIRST-TIME SETUP</p>
        <h1>Register your salon</h1>
        <p>Registering a salon assigns your verified account as its owner.</p>
        <form action={registerSalon} className="form-grid">
          <label className="full-width">Salon name<input name="name" minLength={2} maxLength={120} required /></label>
          <div className="form-actions"><button className="primary-button" type="submit">Create salon</button></div>
        </form>
      </section>
    </main>
  );
}
