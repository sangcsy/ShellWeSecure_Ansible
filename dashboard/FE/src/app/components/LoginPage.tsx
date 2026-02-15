import { FormEvent, useMemo, useState } from "react";
import { Navigate, useLocation, useNavigate } from "react-router-dom";
import { Shield, Lock, User } from "lucide-react";
import { toast } from "sonner";

import { apiJson, isAuthenticated, setAuthToken } from "./lib/api-client";

type LoginResponse = {
  access_token: string;
  token_type: string;
};

export function LoginPage() {
  const navigate = useNavigate();
  const location = useLocation();
  const [username, setUsername] = useState("");
  const [password, setPassword] = useState("");
  const [loading, setLoading] = useState(false);

  const from = useMemo(() => {
    const q = new URLSearchParams(location.search).get("from");
    return q && q.startsWith("/") ? q : "/";
  }, [location.search]);

  if (isAuthenticated()) {
    return <Navigate to={from} replace />;
  }

  const onSubmit = async (e: FormEvent) => {
    e.preventDefault();
    if (!username.trim() || !password.trim() || loading) return;

    setLoading(true);
    try {
      const data = await apiJson<LoginResponse>("/api/v1/auth/login", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ username, password }),
      });
      setAuthToken(data.access_token);
      toast.success("로그인 성공");
      navigate(from, { replace: true });
    } catch (err: any) {
      toast.error("로그인 실패", { description: err?.message ?? "아이디/비밀번호를 확인하세요." });
    } finally {
      setLoading(false);
    }
  };

  return (
    <div className="min-h-screen bg-zinc-100 text-zinc-900 dark:bg-zinc-950 dark:text-zinc-100 flex items-center justify-center p-4">
      <div className="w-full max-w-md border border-zinc-300 dark:border-zinc-800 bg-white dark:bg-zinc-900 p-6 shadow-sm">
        <div className="flex items-center gap-2 mb-6">
          <Shield className="size-5 text-orange-500" />
          <div>
            <div className="text-sm font-semibold">보안 취약점 진단 시스템</div>
            <div className="text-xs text-zinc-500 dark:text-zinc-400">로그인이 필요합니다</div>
          </div>
        </div>

        <form onSubmit={onSubmit} className="space-y-3">
          <label className="block">
            <span className="text-xs text-zinc-500 dark:text-zinc-400">아이디</span>
            <div className="mt-1 flex items-center gap-2 border border-zinc-300 dark:border-zinc-700 px-3 py-2 bg-zinc-50 dark:bg-zinc-800">
              <User className="size-4 text-zinc-500" />
              <input
                type="text"
                value={username}
                onChange={(e) => setUsername(e.target.value)}
                className="w-full bg-transparent outline-none text-sm"
                autoComplete="username"
              />
            </div>
          </label>

          <label className="block">
            <span className="text-xs text-zinc-500 dark:text-zinc-400">비밀번호</span>
            <div className="mt-1 flex items-center gap-2 border border-zinc-300 dark:border-zinc-700 px-3 py-2 bg-zinc-50 dark:bg-zinc-800">
              <Lock className="size-4 text-zinc-500" />
              <input
                type="password"
                value={password}
                onChange={(e) => setPassword(e.target.value)}
                className="w-full bg-transparent outline-none text-sm"
                autoComplete="current-password"
              />
            </div>
          </label>

          <button
            type="submit"
            disabled={loading || !username.trim() || !password.trim()}
            className="w-full border border-orange-500 bg-orange-500/10 text-orange-600 dark:text-orange-300 py-2 text-sm disabled:opacity-50"
          >
            {loading ? "로그인 중..." : "로그인"}
          </button>
        </form>
      </div>
    </div>
  );
}

