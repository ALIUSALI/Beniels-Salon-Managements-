"use client";

import Link from "next/link";
import { usePathname } from "next/navigation";
import { BarChart3, CalendarDays, CreditCard, LayoutDashboard, Package, ReceiptText, Settings, Users } from "lucide-react";

const links = [
  { href: "/", label: "Dashboard", icon: LayoutDashboard },
  { href: "/employees", label: "Employees", icon: Users },
  { href: "/attendance", label: "Attendance", icon: CalendarDays },
  { href: "/services", label: "Services", icon: Package },
  { href: "/transactions", label: "Transactions", icon: ReceiptText },
  { href: "/payments", label: "Payments", icon: CreditCard },
  { href: "/reports", label: "Reports", icon: BarChart3 },
  { href: "/settings", label: "Settings", icon: Settings }
];

export function Sidebar() {
  const pathname = usePathname();
  return (
    <aside className="sidebar">
      <Link href="/" className="brand"><span>S</span><strong>SalonFlow</strong></Link>
      <nav className="sidebar-nav" aria-label="Main navigation">
        {links.map(({ href, label, icon: Icon }) => (
          <Link key={href} href={href} className={pathname === href || (href !== "/" && pathname.startsWith(href)) ? "nav-item active" : "nav-item"}>
            <Icon size={18} aria-hidden="true" /><span>{label}</span>
          </Link>
        ))}
      </nav>
    </aside>
  );
}
