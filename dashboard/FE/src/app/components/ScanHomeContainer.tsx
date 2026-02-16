import { useNavigate } from "react-router-dom";
import { useCallback, useEffect, useRef, useState } from "react";
import { toast } from "sonner";
import { ScanHomePage } from "./ScanHomePage";
import { apiJson, clearAuthToken } from "./lib/api-client";
import {
  executionModeLabel,
  getExecutionMode,
  setExecutionMode,
  toggleExecutionMode,
  type ExecutionMode,
} from "./lib/execution-mode";

type ScanStatus = "완료" | "진행중" | "실패";

type Server = {
  id: string;
  name: string;
  ip: string;
  os: string;
};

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


const SERVERS: Server[] = [
  { id: "rocky9-server1",  name: "rocky9-server1",  ip: "192.168.1.101", os: "Rocky9" },
  { id: "rocky9-server2",  name: "rocky9-server2",  ip: "192.168.1.102", os: "Rocky9" },
  { id: "rocky10-server1", name: "rocky10-server1", ip: "192.168.1.201", os: "Rocky10" },
  { id: "rocky10-server2", name: "rocky10-server2", ip: "192.168.1.202", os: "Rocky10" },
  { id: "ubuntu24-server1",name: "ubuntu24-server1",ip: "192.168.1.301", os: "Ubuntu24" },
  { id: "ubuntu24-server2",name: "ubuntu24-server2",ip: "192.168.1.302", os: "Ubuntu24" },
];


export default function ScanHomeContainer() {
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
        SERVERS.find((s) => s.id === serverIdOrName) ||   // 기존 server-01
        SERVERS.find((s) => s.name === serverIdOrName) || // rocky9-server1 같은 name
        SERVERS.find((s) => s.id === `server-${serverIdOrName}`); // 혹시 변형 대비(선택)

      if (!server) {
        throw new Error(`서버를 찾을 수 없습니다: ${serverIdOrName}`);
      }

      await runDiagnosis(server.name);
      toast.success(`진단 시작: ${server.name}`, { description: `실행 모드: ${executionModeLabel(executionMode)}` });
      await loadHome({ silent: true });
    },
    [runDiagnosis, loadHome, executionMode]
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
      servers={SERVERS}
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
