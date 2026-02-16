import { AppHeader } from "./Header";
import { useMemo, useState, useEffect, useCallback, useRef } from "react";
import { toast } from "sonner";
import { Skeleton } from "./ui/skeleton";
import { getDashboardTheme } from "./ui/dashboard-theme";
import { useThemeMode } from "./ui/theme-mode";
import { apiJson } from "./lib/api-client";
import {
  Shield,
  Terminal,
  Search,
  Play,
  ArrowRight,
  RefreshCcw,
  CheckCircle2,
  Loader2,
  AlertTriangle,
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
  serverId?: string;   // ✅ 필수 -> optional 로
  serverName: string;
  displayName?: string;
  jobType?: "SCAN";    // ✅ home/history에 있음(선택)
  startedAt: string;
  durationSec?: number;
  status: ScanStatus;
  summary?: {
    total: number;
    vulnerable: number;
    critical: number;
  };
};



type ScanHomePageProps = {
  onOpenHistory?: (historyId: string) => void;
  onScanServer?: (serverId: string) => Promise<void> | void;
  onScanAll?: () => Promise<void> | void;
  onLogout?: () => void;
  executionMode?: "normal" | "availability";
  onToggleExecutionMode?: () => void;

  servers?: Server[];
  histories?: ScanHistoryItem[];

  historyLoading?: boolean;
  historyError?: string | null;
};



function pad2(n: number) {
  return String(n).padStart(2, "0");
}

function normalizeDatetime(dt: string) {
  if (!dt || dt === "-") return null;

  // ISO 형태 (2026-02-13T11:49:46Z)
  if (dt.includes("T")) {
    return dt.replace("Z", "").split(".")[0];
  }

  // DB datetime 형태 (2026-02-13 11:49:46) -> (2026-02-13T11:49:46)
  if (dt.includes(" ")) {
    const [d, t] = dt.split(" ");
    if (d && t) return `${d}T${t}`;
  }

  return null;
}

function formatKoreanDate(dt: string) {
  const norm = normalizeDatetime(dt);
  if (!norm) return "-";
  const [d] = norm.split("T");
  if (!d) return "-";
  const [y, m, day] = d.split("-");
  if (!y || !m || !day) return "-";
  return `${y}.${m}.${day}`;
}

function formatTime(dt: string) {
  const norm = normalizeDatetime(dt);
  if (!norm) return "-";
  const t = norm.split("T")[1];
  if (!t) return "-";
  const [hh, mm, ss] = t.split(":");
  if (!hh || !mm) return "-";
  return `${hh}:${mm}${ss ? `:${ss}` : ""}`;
}


function getScanStatusBadgeMeta(status: ScanStatus, isDark: boolean) {
  if (status === "완료") {
    return {
      icon: CheckCircle2,
      className: isDark
        ? "text-green-300 bg-green-500/15 border-green-500/40"
        : "text-green-700 bg-green-100 border-green-300",
    };
  }
  if (status === "진행중") {
    return {
      icon: Loader2,
      className: isDark
        ? "text-yellow-200 bg-yellow-500/15 border-yellow-500/40"
        : "text-yellow-700 bg-yellow-100 border-yellow-300",
    };
  }
  return {
    icon: AlertTriangle,
    className: isDark
      ? "text-red-300 bg-red-500/15 border-red-500/40"
      : "text-red-700 bg-red-100 border-red-300",
  };
}

export function ScanHomePage(props: ScanHomePageProps) {
  const { isDarkMode, toggleMode } = useThemeMode();
  const handleOpenHistory = (historyId: string) => {
    props.onOpenHistory?.(historyId);
  };

      // 로딩(버튼 눌렀을 때) 표시용
  const [busyServerId, setBusyServerId] = useState<string | null>(null);
  const [busyAll, setBusyAll] = useState(false);


  const histories = props.histories ?? [];
  const historyLoading = props.historyLoading ?? false;
  const historyError = props.historyError ?? null;



  const [searchQuery, setSearchQuery] = useState("");
  const [serverFilter, setServerFilter] = useState<string>("전체");
  const [statusFilter, setStatusFilter] = useState<ScanStatus | "전체">("전체");

  const servers = props.servers ?? [];
  const serverByName = useMemo(
    () => Object.fromEntries(servers.map((server) => [server.name, server])),
    [servers]
  );


  // ✅ [NEW] 서버별 최신 진단 이력 (대시보드 메인용)
const [statusList, setStatusList] = useState<ScanHistoryItem[]>([]);
const [statusLoading, setStatusLoading] = useState(false);
const [statusError, setStatusError] = useState<string | null>(null);
const hasLoadedStatusRef = useRef(false);

const fetchStatus = useCallback(async (opts?: { foreground?: boolean; silent?: boolean }) => {
  const foreground = !!opts?.foreground || !hasLoadedStatusRef.current;
  const silent = !!opts?.silent;
  try {
    if (foreground) {
      setStatusLoading(true);
      setStatusError(null);
    }

    const data = await apiJson<ScanHistoryItem[]>("/api/v1/home/history");
    setStatusList(data ?? []);
    hasLoadedStatusRef.current = true;
    if (!silent) setStatusError(null);
  } catch (e: any) {
    const msg = e?.message ?? "status 조회 실패";
    setStatusError(msg);
    if (!hasLoadedStatusRef.current) setStatusList([]);
    if (!silent) toast.error("서버 상태 조회 실패", { description: msg });
  } finally {
    if (foreground) setStatusLoading(false);
  }
}, []);


// ✅ [NEW] 최근 진단이력(왼쪽) 자동 폴링
useEffect(() => {
  const hasRunning = statusList.some((h) => h.status === "진행중");
  if (!hasRunning) return;

  const startedAt = Date.now();
  const id = setInterval(() => {
    // 60초 지나면 폴링 종료(원하는 시간으로 조절)
    if (Date.now() - startedAt > 60_000) {
      clearInterval(id);
      return;
    }
    fetchStatus({ silent: true }).catch(() => {});
  }, 1500);

  return () => clearInterval(id);
}, [statusList, fetchStatus]);


useEffect(() => {
  fetchStatus({ foreground: true });
}, [fetchStatus]);





  const theme = getDashboardTheme(isDarkMode);
  const { bgColor, cardBg, borderColor, textPrimary, textSecondary, hoverBg, panelShadow, tableHeadBg, dividerTone } = theme;
  const executionMode = props.executionMode ?? "normal";
  const executionModeLabel = executionMode === "availability" ? "가용성 모드" : "일반 모드";
  const executionModeAccentClass =
    executionMode === "availability"
      ? (
        isDarkMode
          ? "border-emerald-800/60 bg-emerald-500/15 text-emerald-300 hover:bg-emerald-500/25"
          : "border-emerald-300 bg-emerald-50 text-emerald-700 hover:bg-emerald-100"
      )
      : (
        isDarkMode
          ? "border-orange-900/50 bg-orange-500/10 text-orange-300 hover:bg-orange-500/20"
          : "border-orange-300 bg-orange-50 text-orange-700 hover:bg-orange-100"
      );


  // 서버별 최신 이력을 맵으로 만든 뒤, 화면은 항상 전체 서버 목록 기준으로 렌더링한다.
  const latestByServer = useMemo(() => {
    const map = new Map<string, ScanHistoryItem>();
    for (const h of statusList) {
      const prev = map.get(h.serverName);
      if (!prev || h.startedAt > prev.startedAt) {
        map.set(h.serverName, h);
      }
    }
    return map;
  }, [statusList]);

  const serverCards = useMemo(
    () =>
      servers.map((server) => ({
        server,
        latest: latestByServer.get(server.name),
      })),
    [servers, latestByServer]
  );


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

        const matchesServer =
          serverFilter === "전체" ||
          h.serverId === serverFilter ||     // serverId가 있으면 그걸로도 매칭
          h.serverName === serverFilter;     // ✅ home API 기준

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

  


  const handleScanServer = async (serverName: string) => {
    try {
      setBusyServerId(serverName);
      await props.onScanServer?.(serverName);

      // ✅ 즉시 1번 갱신 + 2초 뒤 한 번 더
      await fetchStatus({ silent: true });
      setTimeout(() => { fetchStatus({ silent: true }).catch(() => {}); }, 2000);
    } catch (e: any) {
      toast.error("진단 실행 실패", { description: e?.message ?? serverName });
    } finally {
      setBusyServerId(null);
    }
  };


  const handleScanAll = async () => {
    try {
      setBusyAll(true);
      await props.onScanAll?.();

      await fetchStatus({ silent: true });
      setTimeout(() => { fetchStatus({ silent: true }).catch(() => {}); }, 2000);
    } catch (e: any) {
      toast.error("전체 진단 실행 실패", { description: e?.message });
    } finally {
      setBusyAll(false);
    }
  };



  return (
    <div className={`min-h-screen lg:h-screen ${bgColor} ${textPrimary} p-3 sm:p-4 font-mono overflow-x-hidden flex flex-col`}>
      <div className="flex-1 flex flex-col gap-3 min-h-0">
        {/* Header */}
        <div className={`border ${borderColor} ${cardBg} ${panelShadow} p-3 shrink-0`}>
          <AppHeader
            isDarkMode={isDarkMode}
            onToggleDarkMode={toggleMode}
            onLogout={props.onLogout}
          />

        </div>

        {/* Main layout */}
        <div className="flex-1 grid grid-cols-1 lg:grid-cols-12 gap-3 min-h-0">
          {/* Left: Recent per server */}
          <div className="col-span-12 lg:col-span-4 flex flex-col gap-3 min-h-0">
            {/* Stats */}
            <div className="grid grid-cols-2 gap-2 shrink-0">
              {/* 이력 */}
              <div className={`border ${borderColor} ${cardBg} p-3`}>
                <div className={`text-xs ${textSecondary} mb-1`}>// 이력</div>
                <div className={`text-2xl ${textPrimary}`}>{stats.total}</div>
                <div className={`text-xs ${textSecondary}`}>전체 진단 기록</div>
              </div>

              {/* 완료 */}
              <div className={`border ${borderColor} ${cardBg} p-3`}>
                <div className="text-xs text-green-500 mb-1">// 완료</div>
                <div className="text-2xl text-green-500">{stats.done}</div>
                <div className={`text-xs ${textSecondary}`}>정상 종료</div>
              </div>

              {/* 실패 (원래 진행중 자리 대체) */}
              <div className={`border ${borderColor} ${cardBg} p-3`}>
                <div className="text-xs text-red-500 mb-1">// 실패</div>
                <div className="text-2xl text-red-500">{stats.failed}</div>
                <div className={`text-xs ${textSecondary}`}>오류/중단</div>
              </div>

              {/* 모두 진단하기 (원래 실패 자리 대체) */}
              {/* 모두 진단하기 */}
              <div className={`border ${borderColor} ${cardBg} p-3 flex flex-col justify-between`}>
                <div className="flex items-center justify-between gap-2 mb-2">
                  <div className={`text-xs ${textSecondary}`}>// 실행 모드</div>
                  <button
                    onClick={() => props.onToggleExecutionMode?.()}
                    className={`px-2 py-1 rounded border text-xs transition-colors ${executionModeAccentClass}`}
                  >
                    {executionModeLabel}
                  </button>
                </div>

                <button
                  onClick={handleScanAll}
                  disabled={busyAll}
                  className={`w-full px-3 py-2 rounded border ${
                    busyAll ? "opacity-60 cursor-not-allowed" : ""
                  } ${executionModeAccentClass}
                    transition-colors 
                    flex items-center justify-center gap-2 text-xs`}
                >
                  {busyAll ? (
                    <RefreshCcw className="size-4 animate-spin" />
                  ) : (
                    <Play className="size-4" />
                  )}
                  모두 진단하기
                </button>

                <div className={`text-xs ${textSecondary} mt-2`}>
                  전체 서버 대상 점검
                </div>
              </div>

            </div>


            {/* Recent scan per server */}
            <div className={`border ${borderColor} ${cardBg} ${panelShadow} p-3 flex flex-col flex-1 min-h-0`}>
              <div className={`text-xs ${textSecondary} mb-2 flex items-center gap-2 shrink-0`}>
                <Terminal className="size-3" />
                <span>최근 진단 이력 (서버별)</span>
              </div>

              <div className="flex-1 overflow-auto min-h-0">
                <div className="space-y-2">
              {statusLoading && (
                <>
                  {Array.from({ length: 6 }).map((_, i) => (
                    <div key={i} className={`border ${borderColor} ${cardBg} p-2 rounded`}>
                      <Skeleton className="h-3 w-24 mb-2" />
                      <Skeleton className="h-2 w-32 mb-1" />
                      <Skeleton className="h-2 w-20" />
                    </div>
                  ))}
                </>
              )}
              {!statusLoading && statusError && (
                <div className={`text-xs ${textSecondary}`}>상태 조회 실패: {statusError} (서버별 진단은 계속 가능합니다)</div>
              )}

              {!statusLoading && serverCards.map(({ server, latest }) => {
                const busy = busyServerId === server.name;
                const hasRun = !!latest && normalizeDatetime(latest.startedAt) !== null;

                return (
                  <div
                    key={server.name}
                    className={`border ${borderColor} ${cardBg} p-2 rounded`}
                  >
                    <div className="flex items-start justify-between gap-2">
                      <div className="min-w-0">
                        <div className="flex items-center gap-2">
                          {/* ✅ 서버명: API serverName 그대로 */}
                          <span className="text-orange-500 text-xs">{latest?.displayName || server.name}</span>

                          {/* IP는 status 응답에 없어서 SERVERS에서 찾아오기 */}
                          <span className={`text-xs ${textSecondary} truncate`}>
                            ({server.ip ?? "-"})
                          </span>
                        </div>

                        {hasRun ? (
                          <div className={`text-xs ${textSecondary} mt-1 flex flex-wrap items-center gap-1.5`}>
                            최근: {formatKoreanDate(latest!.startedAt)} {formatTime(latest!.startedAt)}{" "}
                            <span className={dividerTone}>|</span>{" "}
                            <span className={`inline-flex items-center gap-1 rounded-full border px-2 py-0.5 ${getScanStatusBadgeMeta(latest!.status, isDarkMode).className}`}>
                              {(() => {
                                const ScanStatusIcon = getScanStatusBadgeMeta(latest!.status, isDarkMode).icon;
                                return <ScanStatusIcon className={`size-3 ${latest!.status === "진행중" ? "animate-spin" : ""}`} />;
                              })()}
                              {latest!.status}
                            </span>
                          </div>
                        ) : (
                          <div className={`text-xs ${textSecondary} mt-1`}>최근 진단 없음</div>
                        )}

                        <div className={`text-xs ${textSecondary} mt-1 truncate`}>
                          OS: {server.os ?? "-"}
                        </div>
                      </div>

                      <div className="flex flex-col items-end gap-2 shrink-0">
                        <button
                          // ✅ 컨테이너 onScanServer는 "serverName"을 받으니까 그대로 item.serverName 전달
                            onClick={() => handleScanServer(server.name)}
                            disabled={busy}
                            className={`px-2 py-1 rounded border ${busy ? "opacity-60 cursor-not-allowed" : ""}
                            ${executionModeAccentClass} transition-colors
                            flex items-center gap-1 text-xs`}
                          >
                            {busy ? <RefreshCcw className="size-3 animate-spin" /> : <Play className="size-3" />}
                            진단하기
                          </button>

                          {hasRun && latest?.historyId && (
                            <button
                              onClick={(e) => {
                                e.stopPropagation();
                                handleOpenHistory(latest.historyId);
                              }}
                              className={`px-2 py-1 rounded border transition-colors inline-flex items-center gap-1 whitespace-nowrap text-xs ${
                                isDarkMode
                                  ? "border-cyan-800/60 bg-cyan-500/10 text-cyan-300 hover:bg-cyan-500/20"
                                  : "border-cyan-300 bg-cyan-50 text-cyan-700 hover:bg-cyan-100"
                              }`}
                            >
                              <ArrowRight className="size-3" />
                              상세
                            </button>
                          )}
                        </div>
                      </div>

                      {latest?.summary && hasRun && (
                        <div className={`mt-2 text-xs ${textSecondary} inline-flex items-center gap-2 whitespace-nowrap`}>
                          <span>항목 {latest.summary.total}</span>
                          <span className={dividerTone}>|</span>
                          <span className="text-red-500">취약 {latest.summary.vulnerable}</span>
                          <span className={dividerTone}>|</span>
                          <span className="text-orange-500">긴급 {latest.summary.critical}</span>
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
          <div className="col-span-12 lg:col-span-8 flex flex-col gap-3 min-h-0">
            <div className={`border ${borderColor} ${cardBg} ${panelShadow} flex flex-col min-h-0 h-full`}>
              <div className={`p-3 border-b ${borderColor} shrink-0`}>
                <div className="flex items-center justify-between mb-3">
                  <div className={`text-xs ${textSecondary} flex items-center gap-2`}>
                    <Shield className="size-3" />
                    <span>진단 이력</span>
                    <span className={dividerTone}>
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
                        <option key={s.id} value={s.name}>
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
                        className={`px-2 py-1 rounded border text-xs transition-colors ${
                          isDarkMode
                            ? "border-orange-900/50 bg-orange-500/10 text-orange-300 hover:bg-orange-500/20"
                            : "border-orange-300 bg-orange-50 text-orange-700 hover:bg-orange-100"
                        }`}
                      >
                        초기화
                      </button>
                    )}
                  </div>
                </div>
              </div>

              <div className="flex-1 overflow-auto min-h-0">
                <table className="w-full min-w-[980px] table-fixed text-xs">
                  <colgroup>
                    <col className="w-[110px]" />
                    <col className="w-[92px]" />
                    <col />
                    <col className="w-[128px]" />
                    <col className="w-[170px]" />
                    <col className="w-[190px]" />
                    <col className="w-[90px]" />
                  </colgroup>
                  <thead className={`sticky top-0 ${tableHeadBg}`}>
                    <tr className={`border-b ${borderColor} ${textSecondary}`}>
                      <th className="text-left py-2.5 px-3 font-normal">날짜</th>
                      <th className="text-left py-2.5 px-3 font-normal">시간</th>
                      <th className="text-left py-2.5 px-3 font-normal">서버</th>
                      <th className="text-left py-2.5 px-3 font-normal">상태</th>
                      <th className="text-left py-2.5 px-3 font-normal">요약</th>
                      <th className="text-left py-2.5 px-3 font-normal">이력ID</th>
                      <th className="text-left py-2.5 px-3 font-normal"></th>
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
                            className={`border-b ${borderColor} ${hoverBg} transition-colors cursor-pointer`}
                            onClick={() => handleOpenHistory(h.historyId)}
                            onKeyDown={(e) => {
                              if (e.key === "Enter" || e.key === " ") {
                                e.preventDefault();
                                handleOpenHistory(h.historyId);
                              }
                            }}
                            tabIndex={0}
                            role="button"
                            aria-label={`${h.displayName || h.serverName} 진단 상세 보기`}
                          >
                            <td className={`py-3 px-3 ${textSecondary} whitespace-nowrap`}>{date}</td>
                            <td className={`py-3 px-3 ${textSecondary} whitespace-nowrap`}>{time}</td>
                            <td className="py-3 px-3">
                              <div className={textPrimary}>{h.displayName || h.serverName}</div>
                              <div className={`text-xs ${textSecondary}`}>
                                {serverByName[h.serverName]?.ip ?? "-"}
                              </div>
                            </td>
                            <td className="py-3 px-3 whitespace-nowrap">
                              <span className={`inline-flex items-center gap-1 rounded-full border px-2 py-0.5 ${getScanStatusBadgeMeta(h.status, isDarkMode).className}`}>
                                {(() => {
                                  const ScanStatusIcon = getScanStatusBadgeMeta(h.status, isDarkMode).icon;
                                  return <ScanStatusIcon className={`size-3 ${h.status === "진행중" ? "animate-spin" : ""}`} />;
                                })()}
                                {h.status}
                              </span>
                            </td>
                            <td className={`py-3 px-3 ${textSecondary} whitespace-nowrap`}>
                              {sum ? (
                                <div className="inline-flex items-center gap-2 whitespace-nowrap">
                                  <span>항목 {sum.total}</span>
                                  <span className="text-red-500">취약 {sum.vulnerable}</span>
                                  <span className="text-orange-500">긴급 {sum.critical}</span>
                                </div>
                              ) : (
                                "-"
                              )}
                            </td>
                            <td className={`py-3 px-3 ${textSecondary} whitespace-nowrap`}>{h.historyId}</td>
                            <td className="py-3 px-3">
                              <button
                                onClick={(e) => {
                                  e.stopPropagation();
                                  handleOpenHistory(h.historyId);
                                }}
                                className={`px-2 py-1 rounded border transition-colors inline-flex items-center gap-1 whitespace-nowrap text-xs ${
                                  isDarkMode
                                    ? "border-cyan-800/60 bg-cyan-500/10 text-cyan-300 hover:bg-cyan-500/20"
                                    : "border-cyan-300 bg-cyan-50 text-cyan-700 hover:bg-cyan-100"
                                }`}
                              >
                                <ArrowRight className="size-3" />
                                상세
                              </button>
                            </td>
                          </tr>
                        );
                      })}

                      {historyLoading && (
                        <>
                          {Array.from({ length: 5 }).map((_, i) => (
                            <tr key={`skel-${i}`}>
                              {Array.from({ length: 7 }).map((_, j) => (
                                <td key={j} className="py-2 px-3"><Skeleton className="h-3 w-full" /></td>
                              ))}
                            </tr>
                          ))}
                        </>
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
              <div className={`border-t ${borderColor} p-2 text-xs ${textSecondary} shrink-0`}>
                <div className="flex flex-wrap items-center justify-between gap-2">
	                  <div>
	                    <span className={textSecondary}>scanner@localhost</span>
	                    <span className={`${dividerTone} mx-2`}>|</span>
	                    <span>진단 이력 조회 / 실행</span>
	                  </div>
                  <div className="flex items-center gap-3">
                    <span>v2.4.1</span>
                    <span className={dividerTone}>|</span>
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
