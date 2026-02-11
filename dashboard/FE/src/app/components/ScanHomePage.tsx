import { useNavigate } from "react-router-dom";
import { AppHeader } from "./Header";
import { useMemo, useState, useEffect } from "react";
import {
  Shield,
  Terminal,
  Clock,
  Wifi,
  WifiOff,
  Search,
  Play,
  ArrowRight,
  RefreshCcw,
} from "lucide-react";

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
  startedAt: string; // ISO
  durationSec?: number;
  status: ScanStatus;
  summary?: {
    total: number;
    vulnerable: number;
    critical: number;
  };
};

type ScanHomePageProps = {
  // 이력 클릭 시 상세 페이지로 이동하는 핸들러
  onOpenHistory?: (historyId: string) => void;

  // 서버 단일 진단 실행
  onScanServer?: (serverId: string) => Promise<void> | void;

  // 전체 서버 진단 실행
  onScanAll?: () => Promise<void> | void;

  // (옵션) 외부에서 주입하고 싶으면 사용
  servers?: Server[];
  histories?: ScanHistoryItem[];
};

const DEFAULT_SERVERS: Server[] = [
  { id: "server-01", name: "Rocky9-01", ip: "192.168.1.101", os: "Rocky9" },
  { id: "server-02", name: "Rocky9-02", ip: "192.168.1.102", os: "Rocky9" },
  { id: "server-03", name: "Rocky10-01", ip: "192.168.1.201", os: "Rocky10" },
  { id: "server-04", name: "Rocky10-02", ip: "192.168.1.202", os: "Rocky10" },
  { id: "server-05", name: "Ubuntu24-01", ip: "192.168.1.301", os: "Ubuntu24" },
  { id: "server-06", name: "Ubuntu24-02", ip: "192.168.1.302", os: "Ubuntu24" },
];



function pad2(n: number) {
  return String(n).padStart(2, "0");
}

function formatKoreanDate(iso: string) {
  // iso: "YYYY-MM-DDTHH:mm:ss"
  const [d, t] = iso.split("T");
  if (!d || !t) return iso;
  const [y, m, day] = d.split("-");
  return `${y}.${m}.${day}`;
}

function formatTime(iso: string) {
  const t = iso.split("T")[1];
  if (!t) return "-";
  const [hh, mm, ss] = t.split(":");
  if (!hh || !mm) return "-";
  return `${hh}:${mm}${ss ? `:${ss}` : ""}`;
}

function statusColor(status: ScanStatus, isDark: boolean) {
  if (isDark) {
    switch (status) {
      case "완료":
        return "text-green-500";
      case "진행중":
        return "text-yellow-500";
      case "실패":
        return "text-red-500";
    }
  } else {
    switch (status) {
      case "완료":
        return "text-green-600";
      case "진행중":
        return "text-yellow-600";
      case "실패":
        return "text-red-600";
    }
  }
}

export function ScanHomePage(props: ScanHomePageProps) {
  const navigate = useNavigate();
  const [isDarkMode, setIsDarkMode] = useState(true);
 // const [isOnline] = useState<boolean>(typeof navigator !== "undefined" ? navigator.onLine : true);

  const [currentTime, setCurrentTime] = useState(new Date());
    const [isOnline, setIsOnline] = useState(
    typeof navigator !== "undefined" ? navigator.onLine : true
    );


      // 로딩(버튼 눌렀을 때) 표시용
  const [busyServerId, setBusyServerId] = useState<string | null>(null);
  const [busyAll, setBusyAll] = useState(false);

  // 홈 화면 이력(API)
  const [histories, setHistories] = useState<ScanHistoryItem[]>(props.histories ?? []);
  const [historyLoading, setHistoryLoading] = useState(false);
  const [historyError, setHistoryError] = useState<string | null>(null);



  const [searchQuery, setSearchQuery] = useState("");
  const [serverFilter, setServerFilter] = useState<string>("전체");
  const [statusFilter, setStatusFilter] = useState<ScanStatus | "전체">("전체");

  const servers = props.servers ?? DEFAULT_SERVERS;


    // 실시간 시계
    useEffect(() => {
    const timer = setInterval(() => setCurrentTime(new Date()), 1000);
    return () => clearInterval(timer);
    }, []);

    // 온라인/오프라인 감지
    useEffect(() => {
    const handleOnline = () => setIsOnline(true);
    const handleOffline = () => setIsOnline(false);

    window.addEventListener("online", handleOnline);
    window.addEventListener("offline", handleOffline);

    return () => {
        window.removeEventListener("online", handleOnline);
        window.removeEventListener("offline", handleOffline);
    };
    }, []);


        // 홈 화면 이력 불러오기
    useEffect(() => {
      // 외부에서 histories를 주입하면(API 호출 스킵)
      if (props.histories) {
        setHistories(props.histories);
        return;
      }

      let alive = true;

      (async () => {
        try {
          setHistoryLoading(true);
          setHistoryError(null);

          const res = await fetch("/api/v1/home", {
            method: "GET",
            headers: { accept: "application/json" },
          });

          if (!res.ok) throw new Error(`GET /api/v1/home 실패: ${res.status}`);

          const data: ScanHistoryItem[] = await res.json();
          if (!alive) return;

          setHistories(data ?? []);
        } catch (e: any) {
          if (!alive) return;
          setHistoryError(e?.message ?? "홈 이력 조회 실패");
          setHistories([]);
        } finally {
          if (!alive) return;
          setHistoryLoading(false);
        }
      })();

      return () => {
        alive = false;
      };
    }, [props.histories]);






  const bgColor = isDarkMode ? "bg-black" : "bg-white";
  const cardBg = isDarkMode ? "bg-zinc-950" : "bg-gray-50";
  const borderColor = isDarkMode ? "border-zinc-800" : "border-gray-200";
  const textPrimary = isDarkMode ? "text-gray-300" : "text-gray-900";
  const textSecondary = isDarkMode ? "text-gray-500" : "text-gray-600";
  const hoverBg = isDarkMode ? "hover:bg-zinc-900/50" : "hover:bg-gray-100";

  //const now = useMemo(() => new Date(), []);
  //const timeLabel = `${pad2(now.getHours())}:${pad2(now.getMinutes())}:${pad2(now.getSeconds())}`;
  const timeLabel = `${pad2(currentTime.getHours())}:${pad2(currentTime.getMinutes())}:${pad2(currentTime.getSeconds())}`;


  const latestByServer = useMemo(() => {
    const map = new Map<string, ScanHistoryItem>();
    const sorted = [...histories].sort((a, b) => b.startedAt.localeCompare(a.startedAt));
    for (const h of sorted) {
      if (!map.has(h.serverId)) map.set(h.serverId, h);
    }
    return map;
  }, [histories]);

  const latestOverall = useMemo(() => {
    return [...histories].sort((a, b) => b.startedAt.localeCompare(a.startedAt))[0] ?? null;
  }, [histories]);

  const filteredHistories = useMemo(() => {
    const q = searchQuery.trim().toLowerCase();
    return histories
      .filter((h) => {
        const matchesSearch =
          !q ||
          h.serverName.toLowerCase().includes(q) ||
          h.historyId.toLowerCase().includes(q) ||
          h.startedAt.toLowerCase().includes(q);

        const matchesServer = serverFilter === "전체" || h.serverId === serverFilter;
        const matchesStatus = statusFilter === "전체" || h.status === statusFilter;

        return matchesSearch && matchesServer && matchesStatus;
      })
      .sort((a, b) => b.startedAt.localeCompare(a.startedAt));
  }, [histories, searchQuery, serverFilter, statusFilter]);

  const stats = useMemo(() => {
    const total = histories.length;
    const done = histories.filter((h) => h.status === "완료").length;
    const running = histories.filter((h) => h.status === "진행중").length;
    const failed = histories.filter((h) => h.status === "실패").length;
    return { total, done, running, failed };
  }, [histories]);

  //const handleOpenHistory = (historyId: string) => {
   // if (props.onOpenHistory) props.onOpenHistory(historyId);
   // else {
      // 라우터 연결 전 임시 동작
    //  console.log("open history:", historyId);
   // }
  //};
  

  const handleOpenHistory = (historyId: string) => {
  navigate(`/dashboard/report/${historyId}`);
  };


  const handleScanServer = async (serverId: string) => {
    try {
      setBusyServerId(serverId);
      await props.onScanServer?.(serverId);
    } finally {
      setBusyServerId(null);
    }
  };

  const handleScanAll = async () => {
    try {
      setBusyAll(true);
      await props.onScanAll?.();
    } finally {
      setBusyAll(false);
    }
  };

  return (
    <div className={`h-screen ${bgColor} ${textPrimary} p-4 font-mono overflow-hidden flex flex-col`}>
      <div className="flex-1 flex flex-col gap-3 min-h-0">
        {/* Header */}
        <div className={`border ${borderColor} ${cardBg} p-3 shrink-0`}>
          <AppHeader
            isDarkMode={isDarkMode}
            onToggleDarkMode={() => setIsDarkMode(!isDarkMode)}
            currentTime={currentTime}
            isOnline={isOnline}
            />



          {/* Quick actions */}
          <div className={`flex items-center gap-2 pt-2 border-t ${borderColor}`}>
            <Terminal className="size-3 text-gray-500" />
            <span className="text-[10px] text-gray-500">빠른 실행:</span>

            <button
              onClick={handleScanAll}
              disabled={busyAll}
              className={`px-3 py-1 rounded border ${
                busyAll ? "opacity-60 cursor-not-allowed" : ""
              } border-orange-900/50 bg-orange-500/10 text-orange-500 hover:bg-orange-500/20 transition-colors flex items-center gap-1 text-xs`}
            >
              {busyAll ? <RefreshCcw className="size-3 animate-spin" /> : <Play className="size-3" />}
              모두 진단하기
            </button>

            <span className={`ml-2 ${isDarkMode ? "text-gray-700" : "text-gray-400"}`}>·</span>


            {latestOverall && (
              <div className={`ml-2 text-[10px] ${textSecondary} flex items-center gap-2`}>
                <span>최근 전체 진단:</span>
                <span className="text-orange-500">{latestOverall.serverName}</span>
                <span className={isDarkMode ? "text-gray-700" : "text-gray-400"}>|</span>
                <span>{formatKoreanDate(latestOverall.startedAt)}</span>
                <span>{formatTime(latestOverall.startedAt)}</span>
                <button
                  onClick={() => handleOpenHistory(latestOverall.historyId)}
                  className={`ml-2 px-2 py-1 rounded border ${borderColor} ${hoverBg} transition-colors flex items-center gap-1`}
                >
                  <ArrowRight className="size-3" />
                  상세
                </button>
              </div>
            )}
          </div>
        </div>

        {/* Main layout */}
        <div className="flex-1 grid grid-cols-12 gap-3 min-h-0">
          {/* Left: Recent per server */}
          <div className="col-span-4 flex flex-col gap-3 min-h-0">
            {/* Stats */}
            <div className="grid grid-cols-2 gap-2 shrink-0">
              <div className={`border ${borderColor} ${cardBg} p-3`}>
                <div className={`text-xs ${textSecondary} mb-1`}>// 이력</div>
                <div className={`text-2xl ${textPrimary}`}>{stats.total}</div>
                <div className={`text-xs ${textSecondary}`}>전체 진단 기록</div>
              </div>

              <div className={`border ${borderColor} ${cardBg} p-3`}>
                <div className="text-xs text-green-500 mb-1">// 완료</div>
                <div className="text-2xl text-green-500">{stats.done}</div>
                <div className={`text-xs ${textSecondary}`}>정상 종료</div>
              </div>

              <div className={`border ${borderColor} ${cardBg} p-3`}>
                <div className="text-xs text-yellow-500 mb-1">// 진행중</div>
                <div className="text-2xl text-yellow-500">{stats.running}</div>
                <div className={`text-xs ${textSecondary}`}>스캔 실행</div>
              </div>

              <div className={`border ${borderColor} ${cardBg} p-3`}>
                <div className="text-xs text-red-500 mb-1">// 실패</div>
                <div className="text-2xl text-red-500">{stats.failed}</div>
                <div className={`text-xs ${textSecondary}`}>오류/중단</div>
              </div>
            </div>

            {/* Recent scan per server */}
            <div className={`border ${borderColor} ${cardBg} p-3 flex flex-col flex-1 min-h-0`}>
              <div className={`text-xs ${textSecondary} mb-2 flex items-center gap-2 shrink-0`}>
                <Terminal className="size-3" />
                <span>최근 진단 이력 (서버별)</span>
              </div>

              <div className="flex-1 overflow-auto min-h-0">
                <div className="space-y-2">
                  {servers.map((s) => {
                    const last = latestByServer.get(s.id) ?? null;
                    const busy = busyServerId === s.id;
                    return (
                      <div
                        key={s.id}
                        className={`border ${borderColor} ${isDarkMode ? "bg-zinc-950/60" : "bg-white"} p-2 rounded`}
                      >
                        <div className="flex items-start justify-between gap-2">
                          <div className="min-w-0">
                            <div className="flex items-center gap-2">
                              <span className="text-orange-500 text-xs">{s.name}</span>
                              <span className={`text-[10px] ${textSecondary} truncate`}>({s.ip})</span>
                            </div>

                            {last ? (
                              <div className={`text-[10px] ${textSecondary} mt-1`}>
                                최근: {formatKoreanDate(last.startedAt)} {formatTime(last.startedAt)}{" "}
                                <span className={isDarkMode ? "text-gray-700" : "text-gray-400"}>|</span>{" "}
                                <span className={statusColor(last.status, isDarkMode)}>[{last.status}]</span>
                              </div>
                            ) : (
                              <div className={`text-[10px] ${textSecondary} mt-1`}>최근 진단 없음</div>
                            )}

                            <div className={`text-[10px] ${textSecondary} mt-1 truncate`}>
                              OS: {s.os}
                            </div>
                          </div>

                          <div className="flex flex-col items-end gap-2 shrink-0">
                            <button
                              onClick={() => handleScanServer(s.id)}
                              disabled={busy}
                              className={`px-2 py-1 rounded border ${
                                busy ? "opacity-60 cursor-not-allowed" : ""
                              } border-orange-900/50 bg-orange-500/10 text-orange-500 hover:bg-orange-500/20 transition-colors flex items-center gap-1 text-[10px]`}
                            >
                              {busy ? <RefreshCcw className="size-3 animate-spin" /> : <Play className="size-3" />}
                              진단하기
                            </button>

                            {last && (
                              <button
                                //onClick={() => handleOpenHistory(last.historyId)}
                                onClick={(e) => {
                                    e.stopPropagation();
                                    handleOpenHistory(last.historyId);
                                }}
                                className={`px-2 py-1 rounded border ${borderColor} ${hoverBg} transition-colors flex items-center gap-1 text-[10px]`}
                              >
                                <ArrowRight className="size-3" />
                                상세
                              </button>
                            )}
                          </div>
                        </div>

                        {last?.summary && (
                          <div className={`mt-2 text-[10px] ${textSecondary} flex items-center gap-2`}>
                            <span>항목 {last.summary.total}</span>
                            <span className={isDarkMode ? "text-gray-700" : "text-gray-400"}>|</span>
                            <span className="text-red-500">취약 {last.summary.vulnerable}</span>
                            <span className={isDarkMode ? "text-gray-700" : "text-gray-400"}>|</span>
                            <span className="text-orange-500">긴급 {last.summary.critical}</span>
                          </div>
                        )}
                      </div>
                    );
                  })}
                </div>
              </div>

              
            </div>
          </div>

          {/* Right: History table */}
          <div className="col-span-8 flex flex-col gap-3 min-h-0">
            <div className={`border ${borderColor} ${cardBg} flex flex-col min-h-0 h-full`}>
              <div className={`p-3 border-b ${borderColor} shrink-0`}>
                <div className="flex items-center justify-between mb-3">
                  <div className={`text-xs ${textSecondary} flex items-center gap-2`}>
                    <Shield className="size-3" />
                    <span>진단 이력</span>
                    <span className={isDarkMode ? "text-gray-600" : "text-gray-400"}>
                      ({filteredHistories.length}건)
                    </span>
                  </div>
                </div>

                {/* Search & filters */}
                <div className="space-y-2">
                  <div className="relative">
                    <Search className={`absolute left-2 top-1/2 -translate-y-1/2 size-3 ${textSecondary}`} />
                    <input
                      placeholder="서버명 / 이력ID / 날짜 검색..."
                      value={searchQuery}
                      onChange={(e) => setSearchQuery(e.target.value)}
                      className={`w-full pl-7 pr-3 h-8 text-xs font-mono rounded border ${borderColor} ${cardBg} ${textPrimary} outline-none`}
                    />
                  </div>

                  <div className="flex gap-2 text-xs flex-wrap">
                    <select
                      value={serverFilter}
                      onChange={(e) => setServerFilter(e.target.value)}
                      className={`px-2 py-1 rounded border ${borderColor} ${cardBg} ${textPrimary}`}
                    >
                      <option value="전체">전체 서버</option>
                      {servers.map((s) => (
                        <option key={s.id} value={s.id}>
                          {s.name}
                        </option>
                      ))}
                    </select>

                    <select
                      value={statusFilter}
                      onChange={(e) => setStatusFilter(e.target.value as ScanStatus | "전체")}
                      className={`px-2 py-1 rounded border ${borderColor} ${cardBg} ${textPrimary}`}
                    >
                      <option value="전체">전체 상태</option>
                      <option value="완료">완료</option>
                      <option value="진행중">진행중</option>
                      <option value="실패">실패</option>
                    </select>

                    {(searchQuery || serverFilter !== "전체" || statusFilter !== "전체") && (
                      <button
                        onClick={() => {
                          setSearchQuery("");
                          setServerFilter("전체");
                          setStatusFilter("전체");
                        }}
                        className={`px-2 py-1 rounded border ${borderColor} ${hoverBg} transition-colors text-xs`}
                      >
                        초기화
                      </button>
                    )}
                  </div>
                </div>
              </div>

              <div className="flex-1 overflow-auto min-h-0">
                <table className="w-full text-xs">
                  <thead className={`sticky top-0 ${cardBg}`}>
                    <tr className={`border-b ${borderColor} ${textSecondary}`}>
                      <th className="text-left py-2 px-3 font-normal">날짜</th>
                      <th className="text-left py-2 px-3 font-normal">시간</th>
                      <th className="text-left py-2 px-3 font-normal">서버</th>
                      <th className="text-left py-2 px-3 font-normal">상태</th>
                      <th className="text-left py-2 px-3 font-normal">요약</th>
                      <th className="text-left py-2 px-3 font-normal">이력ID</th>
                      <th className="text-left py-2 px-3 font-normal"></th>
                    </tr>
                  </thead>
                    <tbody>
                      {filteredHistories.map((h) => {
                        const date = formatKoreanDate(h.startedAt);
                        const time = formatTime(h.startedAt);
                        const sum = h.summary;

                        return (
                          <tr
                            key={h.historyId}
                            className={`border-b ${isDarkMode ? "border-zinc-900" : "border-gray-200"} ${hoverBg} transition-colors cursor-pointer`}
                            onClick={() => handleOpenHistory(h.historyId)}
                          >
                            <td className={`py-2 px-3 ${textSecondary}`}>{date}</td>
                            <td className={`py-2 px-3 ${textSecondary}`}>{time}</td>
                            <td className="py-2 px-3">
                              <div className={textPrimary}>{h.serverName}</div>
                              <div className={`text-[10px] ${textSecondary}`}>
                                {servers.find((s) => s.id === h.serverId)?.ip ?? "-"}
                              </div>
                            </td>
                            <td className="py-2 px-3">
                              <span className={`${statusColor(h.status, isDarkMode)}`}>[{h.status}]</span>
                            </td>
                            <td className={`py-2 px-3 ${textSecondary}`}>
                              {sum ? (
                                <div className="flex items-center gap-2 flex-wrap">
                                  <span>항목 {sum.total}</span>
                                  <span className="text-red-500">취약 {sum.vulnerable}</span>
                                  <span className="text-orange-500">긴급 {sum.critical}</span>
                                </div>
                              ) : (
                                "-"
                              )}
                            </td>
                            <td className={`py-2 px-3 ${textSecondary}`}>{h.historyId}</td>
                            <td className="py-2 px-3">
                              <button
                                onClick={(e) => {
                                  e.stopPropagation();
                                  handleOpenHistory(h.historyId);
                                }}
                                className={`px-2 py-1 rounded border ${borderColor} ${hoverBg} transition-colors flex items-center gap-1 text-[10px]`}
                              >
                                <ArrowRight className="size-3" />
                                상세
                              </button>
                            </td>
                          </tr>
                        );
                      })}

                      {historyLoading && (
                        <tr>
                          <td colSpan={7} className={`py-10 text-center ${textSecondary}`}>
                            이력 불러오는 중...
                          </td>
                        </tr>
                      )}

                      {!historyLoading && historyError && (
                        <tr>
                          <td colSpan={7} className={`py-10 text-center ${textSecondary}`}>
                            이력 조회 실패: {historyError}
                          </td>
                        </tr>
                      )}

                      {!historyLoading && !historyError && filteredHistories.length === 0 && (
                        <tr>
                          <td colSpan={7} className={`py-10 text-center ${textSecondary}`}>
                            검색 결과가 없습니다. (histories: {histories.length})
                          </td>
                        </tr>
                      )}
                    </tbody>

                </table>
              </div>

              {/* Footer */}
              <div className={`border-t ${borderColor} p-2 text-[10px] ${textSecondary} shrink-0`}>
                <div className="flex items-center justify-between">
                  <div>
                    <span className={textSecondary}>스캐너@로컬호스트</span>
                    <span className={`${isDarkMode ? "text-gray-700" : "text-gray-400"} mx-2`}>~</span>
                    <span>진단 이력 조회 / 실행</span>
                  </div>
                  <div className="flex items-center gap-3">
                    <span>v2.4.1</span>
                    <span className={isDarkMode ? "text-gray-700" : "text-gray-400"}>|</span>
                    <span className="text-green-500">● 실행중</span>
                  </div>
                </div>
              </div>
            </div>
          </div>
        </div>

      </div>
    </div>
  );
}
