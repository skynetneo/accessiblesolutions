"use client";

import { createClient } from "@/lib/supabase/client";

export function learnerBackendUrl() {
    return (process.env.NEXT_PUBLIC_BACKEND_URL ?? "http://localhost:8223").replace(/\/+$/, "");
}

export async function learnerFetch(path: string, init: RequestInit = {}) {
    const { data, error } = await createClient().auth.getSession();
    if (error || !data.session?.access_token) {
        throw new Error("Please sign in again to continue.");
    }
    const headers = new Headers(init.headers);
    headers.set("Authorization", `Bearer ${data.session.access_token}`);
    return fetch(`${learnerBackendUrl()}${path}`, { ...init, headers });
}
