import type { Metadata } from "next";
import "./globals.css";

export const metadata: Metadata = {
  title: "SalonFlow | Salon Management",
  description: "Manage your salon team, services, attendance, commissions and payments."
};

export default function RootLayout({
  children
}: Readonly<{
  children: React.ReactNode;
}>) {
  return (
    <html lang="en">
      <body>{children}</body>
    </html>
  );
}
