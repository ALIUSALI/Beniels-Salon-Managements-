"use client";

import { FormEvent, useEffect, useState } from "react";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { createClient } from "@/lib/supabase/client";

export default function LoginPage() {
  const router = useRouter();
  const [error, setError] = useState("");
  useEffect(() => {
    if (new URLSearchParams(window.location.search).get("error") === "confirmation") {
      setError("Email confirmation failed. Request a new confirmation email and try again.");
    }
  }, []);
  async function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    setError("");
    try {
      const form = new FormData(event.currentTarget);
      const supabase = createClient();
      const { error: signInError } = await supabase.auth.signInWithPassword({
        email: String(form.get("email")), password: String(form.get("password"))
      });
      if (signInError) throw signInError;
      router.replace("/");
      router.refresh();
    } catch (caught) {
      setError(caught instanceof Error ? caught.message : "Unable to sign in.");
    }
  }
  return (
    <main style={{ minHeight: "100vh", display: "grid", placeItems: "center", padding: 24 }}>
      <form onSubmit={submit} style={{ width: "min(420px, 100%)", border: "1px solid #eadfe5", borderRadius: 18, background: "#fff", padding: 28 }}>
        <p className="eyebrow">BENIELS SALON</p><h1 style={{ color: "#542344" }}>SalonFlow</h1>
        <label>Email<input name="email" type="email" required /></label>
        <label>Password<input name="password" type="password" required /></label>
        {error && <p role="alert" style={{ color: "#9a4d62" }}>{error}</p>}
        <button className="primary-button" type="submit">Sign in</button>
        <p>New to SalonFlow? <Link href="/signup">Create an account</Link></p>
      </form>
    </main>
  );
}
