import { NextResponse, type NextRequest } from "next/server";
import { createClient } from "@/lib/supabase/server";

export async function GET(request: NextRequest) {
  const code = request.nextUrl.searchParams.get("code");
  const nextPath = request.nextUrl.searchParams.get("next");
  const destination = new URL("/", request.url);
  if (nextPath) {
    const candidate = new URL(nextPath, request.url);
    if (candidate.origin === request.nextUrl.origin) {
      destination.pathname = candidate.pathname;
      destination.search = candidate.search;
      destination.hash = candidate.hash;
    }
  }

  if (!code) {
    return NextResponse.redirect(new URL("/login?error=confirmation", request.url));
  }

  const supabase = await createClient();
  const { error } = await supabase.auth.exchangeCodeForSession(code);
  if (error) {
    return NextResponse.redirect(new URL("/login?error=confirmation", request.url));
  }
  return NextResponse.redirect(destination);
}
