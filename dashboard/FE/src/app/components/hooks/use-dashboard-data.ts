import { useEffect, useState } from "react";
import { toast } from "sonner";
import { apiJson } from "../lib/api-client";

export type DashboardVulnerability = {
  id: string;
  code: string;
  title: string;
  severity: "critical" | "high" | "medium" | "low";
  category: string;
  status: "양호" | "취약" | "수동 확인 필요" | "점검 불가";
  discoveredDate: string;
  description: string;
  currentState: string;
  recommendedState: string;
  operationalMeaning: string;
  inspectionCode: string;
};

export type DashboardStats = {
  history_id: string;
  total: number;
  critical: number;
  vulnerable: number;
  good: number;
};

export type CategoryDist = {
  category: string;
  total: number;
  vulnerable: number;
  good: number;
};

type HomeHistoryItem = {
  historyId: string;
  serverName: string;
  displayName?: string;
};

type CacheEntry = {
  vulnerabilities: DashboardVulnerability[];
  stats: DashboardStats | null;
  categoryDist: CategoryDist[];
  historyServerName: string | null;
  historyDisplayName: string | null;
};

const dashboardCache = new Map<string, CacheEntry>();

export function useDashboardData(historyId?: string) {
  const [vulnerabilities, setVulnerabilities] = useState<DashboardVulnerability[]>([]);
  const [stats, setStats] = useState<DashboardStats | null>(null);
  const [categoryDist, setCategoryDist] = useState<CategoryDist[]>([]);
  const [historyServerName, setHistoryServerName] = useState<string | null>(null);
  const [historyDisplayName, setHistoryDisplayName] = useState<string | null>(null);
  const [isLoading, setIsLoading] = useState<boolean>(!!historyId);

  useEffect(() => {
    if (!historyId) {
      setIsLoading(false);
      return;
    }

    const cached = dashboardCache.get(historyId);
    const hasCache = !!cached;
    if (cached) {
      setVulnerabilities(cached.vulnerabilities);
      setStats(cached.stats);
      setCategoryDist(cached.categoryDist);
      setHistoryServerName(cached.historyServerName);
      setHistoryDisplayName(cached.historyDisplayName);
      setIsLoading(false);
    } else {
      setIsLoading(true);
    }

    let nextVulnerabilities = cached?.vulnerabilities ?? [];
    let nextStats: DashboardStats | null = cached?.stats ?? null;
    let nextCategoryDist = cached?.categoryDist ?? [];
    let nextHistoryServerName = cached?.historyServerName ?? null;
    let nextHistoryDisplayName = cached?.historyDisplayName ?? null;

    const fetchAll = async () => {
      try {
        const data = await apiJson<DashboardVulnerability[]>(`/api/v1/dashboard/${historyId}/all`);
        nextVulnerabilities = data ?? [];
        setVulnerabilities(nextVulnerabilities);
      } catch (e: any) {
        if (!hasCache) setVulnerabilities([]);
        toast.error("점검 결과 조회 실패", { description: e?.message ?? "알 수 없는 오류" });
      }
    };

    const fetchStats = async () => {
      try {
        const data = await apiJson<DashboardStats>(`/api/v1/dashboard/${historyId}/stats`);
        nextStats = data;
        setStats(data);
      } catch (e: any) {
        if (!hasCache) setStats(null);
        toast.error("통계 조회 실패", { description: e?.message ?? "알 수 없는 오류" });
      }
    };

    const fetchCategory = async () => {
      try {
        const data = await apiJson<CategoryDist[]>(`/api/v1/dashboard/${historyId}/category`);
        nextCategoryDist = data ?? [];
        setCategoryDist(nextCategoryDist);
      } catch (e: any) {
        if (!hasCache) setCategoryDist([]);
        toast.error("카테고리 조회 실패", { description: e?.message ?? "알 수 없는 오류" });
      }
    };

    const fetchHistoryContext = async () => {
      try {
        const list = await apiJson<HomeHistoryItem[]>("/api/v1/home");
        const found = Array.isArray(list) ? list.find((x) => x?.historyId === historyId) : null;
        const serverName = found?.serverName ?? null;
        const displayName = found?.displayName ?? serverName ?? null;
        nextHistoryServerName = serverName;
        nextHistoryDisplayName = displayName;
        setHistoryServerName(serverName);
        setHistoryDisplayName(displayName);
      } catch (e: any) {
        if (!hasCache) {
          setHistoryServerName(null);
          setHistoryDisplayName(null);
        }
        toast.error("이력 컨텍스트 조회 실패", { description: e?.message ?? "알 수 없는 오류" });
      }
    };

    Promise.all([fetchAll(), fetchStats(), fetchCategory(), fetchHistoryContext()])
      .then(() => {
        dashboardCache.set(historyId, {
          vulnerabilities: nextVulnerabilities,
          stats: nextStats,
          categoryDist: nextCategoryDist,
          historyServerName: nextHistoryServerName,
          historyDisplayName: nextHistoryDisplayName,
        });
      })
      .finally(() => setIsLoading(false));
  }, [historyId]);

  return {
    vulnerabilities,
    stats,
    categoryDist,
    historyServerName,
    historyDisplayName,
    isLoading,
  };
}
