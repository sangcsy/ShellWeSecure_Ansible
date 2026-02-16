import { useNavigate } from "react-router-dom";
import { useCallback, useEffect, useRef, useState } from "react";
import { toast } from "sonner";
import { ScanHomePage } from "./ScanHomePage";
import { apiJson, clearAuthToken } from "./lib/api-client";
import { useServerCatalog } from "./hooks/use-server-catalog";
import {
  executionModeLabel,
  getExecutionMode,
  setExecutionMode,
  toggleExecutionMode,
  type ExecutionMode,
} from "./lib/execution-mode";

type ScanStatus = "완료" | "진행중" | "실패";

type ScanHistoryItem = {
  historyId: string;
  serverId?: string;        // ✅ home API에는 없음
  serverName: string;
  displayName?: string;
  jobType?: string;         // ✅ home API에 있음(SCAN)
  startedAt: string;
  durationSec?: number;
  status: ScanStatus;
  summary?: {
    total: number;
    vulnerable: number;
    critical: number;
  };
};

export default function ScanHomeContainer() {
  const { servers } = useServerCatalog();
  const [histories, setHistories] = useState<ScanHistoryItem[]>([]);
  const [executionMode, setExecutionModeState] = useState<ExecutionMode>(() => getExecutionMode());
  const navigate = useNavigate();
  const onLogout = useCallback(() => {
    clearAuthToken();
    navigate("/login", { replace: true });
  }, [navigate]);
  const onOpenHistory = useCallback((historyId: string) => {
    navigate(`/dashboard/report/${encodeURIComponent(historyId)}`);
  }, [navigate]);

  const [historyLoading, setHistoryLoading] = useState(false);
  const [historyError, setHistoryError] = useState<string | null>(null);
  const hasLoadedHomeRef = useRef(false);

  const loadHome = useCallback(async (opts?: { foreground?: boolean; silent?: boolean }) => {
    const foreground = !!opts?.foreground || !hasLoadedHomeRef.current;
    const silent = !!opts?.silent;
    if (foreground) {
      setHistoryLoading(true);
      setHistoryError(null);
    }

    const data = await apiJson<ScanHistoryItem[]>("/api/v1/home");
    setHistories(data ?? []);
    hasLoadedHomeRef.current = true;
    if (!silent) setHistoryError(null);
    if (foreground) setHistoryLoading(false);
  }, []);

  // ✅ 새로고침(첫 렌더) 시 이력 불러오기
  useEffect(() => {
    loadHome({ foreground: true }).catch((e: any) => {
      const msg = e?.message ?? "홈 이력 조회 실패";
      if (!hasLoadedHomeRef.current) setHistories([]);
      setHistoryError(msg);
      toast.error("이력 조회 실패", { description: msg });
      setHistoryLoading(false);
    });
  }, [loadHome]);


  useEffect(() => {
    const hasRunning = histories.some(h => h.status === "진행중");
    if (!hasRunning) return;

    const startedAt = Date.now();
    const id = setInterval(() => {
      if (Date.now() - startedAt > 60_000) { // 60초
        clearInterval(id);
        return;
      }
      loadHome({ silent: true }).catch(() => {});
    }, 1500);

    return () => clearInterval(id);
  }, [histories, loadHome]);



  const runDiagnosis = useCallback(async (serverName: string) => {
    const url = `/api/v1/diagnostics/run?server_name=${encodeURIComponent(serverName)}&execution_mode=${encodeURIComponent(executionMode)}`;

    return apiJson<{ status: string; historyId: string; serverName: string }>(url, {
      method: "POST",
    });
  }, [executionMode]);


  const onScanServer = useCallback(
    async (serverIdOrName: string) => {
      const server =
        servers.find((s) => s.id === serverIdOrName) ||
        servers.find((s) => s.name === serverIdOrName) ||
        servers.find((s) => s.id === `server-${serverIdOrName}`);
      const resolvedServerName = server?.name ?? serverIdOrName;

      await runDiagnosis(resolvedServerName);
      toast.success(`진단 시작: ${resolvedServerName}`, { description: `실행 모드: ${executionModeLabel(executionMode)}` });
      await loadHome({ silent: true });
    },
    [servers, runDiagnosis, loadHome, executionMode]
  );



  const onScanAll = useCallback(async () => {
    await apiJson(`/api/v1/diagnostics/run/all?execution_mode=${encodeURIComponent(executionMode)}`, { method: "POST" });

    toast.success("전체 서버 진단 시작", { description: `실행 모드: ${executionModeLabel(executionMode)}` });
    await loadHome({ silent: true }); // 시작된 이력들 바로 보이게 1번만
  }, [loadHome, executionMode]);

  const onToggleExecutionMode = useCallback(() => {
    setExecutionModeState((prev) => {
      const next = toggleExecutionMode(prev);
      setExecutionMode(next);
      toast.info(`실행 모드 변경: ${executionModeLabel(next)}`);
      return next;
    });
  }, []);






  return (
    <ScanHomePage
      servers={servers}
      histories={histories}
      historyLoading={historyLoading}
      historyError={historyError}
      onLogout={onLogout}
      onScanServer={onScanServer}
      onScanAll={onScanAll}
      onOpenHistory={onOpenHistory}
      executionMode={executionMode}
      onToggleExecutionMode={onToggleExecutionMode}
    />
  );
}
