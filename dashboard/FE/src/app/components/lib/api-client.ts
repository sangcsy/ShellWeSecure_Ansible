const AUTH_TOKEN_KEY = "dashboard_auth_token_v1";

export const getAuthToken = () => {
  if (typeof window === "undefined") return "";
  return localStorage.getItem(AUTH_TOKEN_KEY) ?? "";
};

export const setAuthToken = (token: string) => {
  if (typeof window === "undefined") return;
  localStorage.setItem(AUTH_TOKEN_KEY, token);
};

export const clearAuthToken = () => {
  if (typeof window === "undefined") return;
  localStorage.removeItem(AUTH_TOKEN_KEY);
};

export const isAuthenticated = () => !!getAuthToken().trim();

export async function apiJson<T>(url: string, init?: RequestInit): Promise<T> {
  const token = getAuthToken();
  const mergedHeaders: Record<string, string> = {
    accept: "application/json",
    ...(init?.headers as Record<string, string> | undefined),
  };
  if (token && !mergedHeaders.authorization) {
    mergedHeaders.authorization = `Bearer ${token}`;
  }

  const res = await fetch(url, {
    headers: mergedHeaders,
    ...init,
  });

  if (res.status === 401 && !url.includes("/api/v1/auth/login")) {
    clearAuthToken();
    if (typeof window !== "undefined" && !window.location.pathname.startsWith("/login")) {
      window.location.assign("/login");
    }
  }

  if (!res.ok) {
    const text = await res.text().catch(() => "");
    throw new Error(`${init?.method ?? "GET"} ${url} 실패: ${res.status}${text ? ` ${text}` : ""}`);
  }

  return (await res.json()) as T;
}
