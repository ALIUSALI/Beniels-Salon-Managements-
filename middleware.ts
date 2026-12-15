import { NextResponse, type NextRequest } from "next/server";
import { createServerClient } from "@supabase/ssr";
import { getSupabaseConfig } from "@/lib/supabase/config";

function redirectWithCookies(url: URL, response: NextResponse) {
  const redirectResponse = NextResponse.redirect(url);
  response.cookies.getAll().forEach((cookie) => redirectResponse.cookies.set(cookie));
  return redirectResponse;
}

export async function middleware(request: NextRequest) {
  const { url, key } = getSupabaseConfig();
  if (!url || !key) return NextResponse.next();

  const response = NextResponse.next({ request });
  const supabase = createServerClient(url, key, {
    cookies: {
      getAll: () => request.cookies.getAll(),
      setAll: (cookiesToSet) => cookiesToSet.forEach(({ name, value, options }) => response.cookies.set(name, value, options))
    }
  });
  const { data: { user } } = await supabase.auth.getUser();
  const path = request.nextUrl.pathname;
  const isPublicRoute = path === "/login" || path === "/signup" || path === "/auth/callback";
  if (!user && !isPublicRoute) {
    const login = request.nextUrl.clone();
    login.pathname = "/login";
    return redirectWithCookies(login, response);
  }
  if (user && (path === "/login" || path === "/signup")) {
    const dashboard = request.nextUrl.clone();
    dashboard.pathname = "/";
    return redirectWithCookies(dashboard, response);
  }
  if (user && path !== "/auth/callback") {
    const { data: profile, error } = await supabase
      .from("profiles")
      .select("salon_id")
      .eq("id", user.id)
      .maybeSingle();
    if (error) throw new Error(error.message);
    if (!profile?.salon_id && path !== "/onboarding") {
      const onboarding = request.nextUrl.clone();
      onboarding.pathname = "/onboarding";
      return redirectWithCookies(onboarding, response);
    }
    if (profile?.salon_id && path === "/onboarding") {
      const dashboard = request.nextUrl.clone();
      dashboard.pathname = "/";
      return redirectWithCookies(dashboard, response);
    }
  }
  return response;
}

export const config = {
  matcher: ["/((?!_next/static|_next/image|favicon.ico|.*\\.(?:svg|png|jpg|jpeg|gif|webp)$).*)"]
};
