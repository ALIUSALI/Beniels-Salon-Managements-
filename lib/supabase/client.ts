import { createBrowserClient } from "@supabase/ssr";
import { getSupabaseConfig } from "@/lib/supabase/config";

export function createClient() {
  const { url, key } = getSupabaseConfig();

  if (!url || !key) {
    throw new Error("Missing Supabase environment variables. Check .env.local.");
  }

  return createBrowserClient(url, key);
}
