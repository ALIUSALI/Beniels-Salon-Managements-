import { CalendarDays, ChartNoAxesCombined, ClipboardList, CreditCard, Users } from "lucide-react";

const modules = [
  { label: "Employees", detail: "Team profiles and commission settings", icon: Users },
  { label: "Attendance", detail: "Daily attendance and punctuality", icon: CalendarDays },
  { label: "Services", detail: "Services performed and actual charges", icon: ClipboardList },
  { label: "Payments", detail: "Collections and outstanding balances", icon: CreditCard },
  { label: "Reports", detail: "Salon performance and earnings", icon: ChartNoAxesCombined }
];

export default function Home() {
  return (
    <main className="min-h-screen px-5 py-10 sm:px-8">
      <div className="mx-auto max-w-6xl">
        <header className="flex flex-col gap-5 border-b border-[#eadfe5] pb-8 sm:flex-row sm:items-center sm:justify-between">
          <div>
            <p className="text-xs font-semibold uppercase tracking-[0.24em] text-[#9b7183]">Salon operations</p>
            <h1 className="mt-2 text-3xl font-semibold tracking-tight text-[#542344] sm:text-4xl">SalonFlow</h1>
            <p className="mt-2 max-w-xl text-sm text-[#716873]">A clearer way to manage your team, services and salon finances.</p>
          </div>
          <span className="w-fit rounded-full border border-[#e7d9e0] bg-white px-4 py-2 text-xs font-medium text-[#765467]">Workspace preview</span>
        </header>

        <section className="py-10">
          <p className="text-sm font-medium text-[#8b7884]">WELCOME BACK</p>
          <h2 className="mt-2 text-2xl font-semibold text-[#25212a]">Your salon, in one place.</h2>
          <p className="mt-2 text-sm text-[#716873]">The foundation is ready. Connect your Supabase project to begin building live salon workflows.</p>
        </section>

        <section className="grid gap-4 sm:grid-cols-2 lg:grid-cols-3">
          {modules.map(({ label, detail, icon: Icon }) => (
            <article key={label} className="rounded-2xl border border-[#eee5e9] bg-white p-6 shadow-sm">
              <div className="flex size-11 items-center justify-center rounded-xl bg-[#f6edf1] text-[#542344]">
                <Icon aria-hidden="true" size={21} />
              </div>
              <h3 className="mt-5 font-semibold text-[#342b35]">{label}</h3>
              <p className="mt-1 text-sm leading-6 text-[#817681]">{detail}</p>
            </article>
          ))}
        </section>

        <footer className="mt-12 border-t border-[#eadfe5] pt-5 text-xs text-[#938692]">
          SalonFlow · KES · Africa/Nairobi
        </footer>
      </div>
    </main>
  );
}
