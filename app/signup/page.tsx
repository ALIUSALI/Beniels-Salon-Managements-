"use client";

import Link from "next/link";
import { FormEvent, useState } from "react";
import { useRouter } from "next/navigation";
import { createClient } from "@/lib/supabase/client";

export default function SignupPage() {
  const router = useRouter();
  const [error, setError] = useState("");
  const [message, setMessage] = useState("");

  async function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    setError("");
    setMessage("");
    try {
      const form = new FormData(event.currentTarget);
      const origin = window.location.origin;
      const { data, error: signupError } = await createClient().auth.signUp({
        email: String(form.get("email")),
        password: String(form.get("password")),
        options: {
          data: { full_name: String(form.get("full_name")).trim() },
          emailRedirectTo: `${origin}/auth/callback?next=/onboarding`
        }
      });
      if (signupError) throw signupError;
      if (data.session) {
        router.replace("/onboarding");
        router.refresh();
      } else {
        setMessage("Check your email to confirm your account, then sign in to register your salon.");
      }
    } catch (caught) {
      setError(caught instanceof Error ? caught.message : "Unable to create your account.");
    }
  }

  return (
    <main style={{ minHeight: "100vh", display: "grid", placeItems: "center", padding: 24 }}>
      <form onSubmit={submit} style={{ width: "min(420px, 100%)", border: "1px solid #eadfe5", borderRadius: 18, background: "#fff", padding: 28 }}>
        <p className="eyebrow">BENIELS SALON</p><h1 style={{ color: "#542344" }}>Create account</h1>
        <label>Full name<input name="full_name" autoComplete="name" required /></label>
        <label>Email<input name="email" type="email" autoComplete="email" required /></label>
        <label>Password<input name="password" type="password" autoComplete="new-password" minLength={8} required /></label>
        {error && <p role="alert" style={{ color: "#9a4d62" }}>{error}</p>}
        {message && <p role="status">{message}</p>}
        <button className="primary-button" type="submit">Create account</button>
        <p>Already registered? <Link href="/login">Sign in</Link></p>
      </form>
    </main>
  );
}
