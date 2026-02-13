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
  { id: "rocky9-server1",  name: "rocky9-server1",  ip: "192.168.1.101", os: "Rocky9" },
  { id: "rocky9-server2",  name: "rocky9-server2",  ip: "192.168.1.102", os: "Rocky9" },
  { id: "rocky10-server1", name: "rocky10-server1", ip: "192.168.1.201", os: "Rocky10" },
  { id: "rocky10-server2", name: "rocky10-server2", ip: "192.168.1.202", os: "Rocky10" },
  { id: "ubuntu24-server1",name: "ubuntu24-server1",ip: "192.168.1.301", os: "Ubuntu24" },
  { id: "ubuntu24-server2",name: "ubuntu24-server2",ip: "192.168.1.302", os: "Ubuntu24" },
];


export default function ScanHomeContainer() {
  const [histories, setHistories] = useState<ScanHistoryItem[]>([]);
  const navigate = useNavigate();
  const onOpenHistory = useCallback((historyId: string) => {
    navigate(`/dashboard/report/${encodeURIComponent(historyId)}`);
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
    async (serverIdOrName: string) => {
      const server =
        SERVERS.find((s) => s.id === serverIdOrName) ||   // 기존 server-01
        SERVERS.find((s) => s.name === serverIdOrName) || // rocky9-server1 같은 name
        SERVERS.find((s) => s.id === `server-${serverIdOrName}`); // 혹시 변형 대비(선택)

      if (!server) {
        throw new Error(`서버를 찾을 수 없습니다: ${serverIdOrName}`);
      }

      await runDiagnosis(server.name);
      await loadHome();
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
