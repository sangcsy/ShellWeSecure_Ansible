import { useNavigate } from "react-router-dom";
import { useCallback, useEffect, useState } from "react";
import { ScanHomePage } from "./ScanHomePage";

type ScanStatus = "완료" | "진행중" | "실패";

type Server = {
  id: string;
  name: string;
  ip: string;
  os: string;
};

type ScanHistoryItem = {
  historyId: string;
  serverId: string;
  serverName: string;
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
  { id: "server-01", name: "Rocky9-01", ip: "192.168.1.101", os: "Rocky9" },
  { id: "server-02", name: "Rocky9-02", ip: "192.168.1.102", os: "Rocky9" },
  { id: "server-03", name: "Rocky10-01", ip: "192.168.1.201", os: "Rocky10" },
  { id: "server-04", name: "Rocky10-02", ip: "192.168.1.202", os: "Rocky10" },
  { id: "server-05", name: "Ubuntu24-01", ip: "192.168.1.301", os: "Ubuntu24" },
  { id: "server-06", name: "Ubuntu24-02", ip: "192.168.1.302", os: "Ubuntu24" },
];

export default function ScanHomeContainer() {
  const [histories, setHistories] = useState<ScanHistoryItem[]>([]);
  const navigate = useNavigate();
  const onOpenHistory = useCallback((historyId: string) => {
    navigate(`/dashboard/report/${historyId}`);
    }, [navigate]);
  const [historyLoading, setHistoryLoading] = useState(false);
  const [historyError, setHistoryError] = useState<string | null>(null);

  const loadHome = useCallback(async () => {
    setHistoryLoading(true);
    setHistoryError(null);

    const res = await fetch("/api/v1/home", {
      method: "GET",
      headers: { accept: "application/json" },
    });

    if (!res.ok) throw new Error(`GET /api/v1/home 실패: ${res.status}`);

    const data: ScanHistoryItem[] = await res.json();
    setHistories(data ?? []);
  }, []);

  useEffect(() => {
    loadHome().catch((e: any) => {
      setHistoryError(e?.message ?? "홈 이력 조회 실패");
      setHistories([]);
    }).finally(() => {
      setHistoryLoading(false);
    });
  }, [loadHome]);

  const runDiagnosis = useCallback(async (serverName: string) => {
    const res = await fetch("/api/v1/diagnostics/run", {
      method: "POST",
      headers: {
        accept: "application/json",
        "Content-Type": "application/json",
      },
      body: JSON.stringify({ serverName }),
    });

    if (!res.ok) {
      const text = await res.text();
      throw new Error(`POST /api/v1/diagnostics/run 실패: ${res.status} ${text}`);
    }

    return res.json();
  }, []);

  const onScanServer = useCallback(
    async (serverId: string) => {
      const server = SERVERS.find((s) => s.id === serverId);
      if (!server) throw new Error("서버를 찾을 수 없습니다.");

      await runDiagnosis(server.name);
      await loadHome(); // 실행 후 홈 이력 갱신
    },
    [runDiagnosis, loadHome]
  );


  const onScanAll = useCallback(async () => {
  const res = await fetch("/api/v1/diagnostics/run/all", {
    method: "POST",
    headers: { accept: "application/json" },
  });

  if (!res.ok) {
    const text = await res.text().catch(() => "");
    throw new Error(`POST /api/v1/diagnostics/run/all 실패: ${res.status} ${text}`);
  }

  // 필요하면 응답 로그 확인
  // const data = await res.json();
  // console.log(data);

  await loadHome(); // 실행 후 홈 이력 갱신
}, [loadHome]);



  return (
    <ScanHomePage
      servers={SERVERS}
      histories={histories}
      historyLoading={historyLoading}
      historyError={historyError}
      onScanServer={onScanServer}
      onScanAll={onScanAll}
      onOpenHistory={onOpenHistory}
    />
  );
}
