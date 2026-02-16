import { useEffect, useState } from "react";
import { toast } from "sonner";
import { apiJson } from "../lib/api-client";

export type ServerCatalogItem = {
  id: string;
  name: string;
  ip: string;
  os: string;
};

type ServerCache = {
  loaded: boolean;
  items: ServerCatalogItem[];
};

const serverCache: ServerCache = {
  loaded: false,
  items: [],
};

const normalizeServer = (item: Partial<ServerCatalogItem>): ServerCatalogItem | null => {
  const name = String(item.name ?? item.id ?? "").trim();
  if (!name) return null;
  return {
    id: String(item.id ?? name),
    name,
    ip: String(item.ip ?? "").trim(),
    os: String(item.os ?? "").trim(),
  };
};

export function useServerCatalog() {
  const [servers, setServers] = useState<ServerCatalogItem[]>(serverCache.items);
  const [isLoading, setIsLoading] = useState<boolean>(!serverCache.loaded);

  useEffect(() => {
    let mounted = true;
    if (serverCache.loaded) {
      setServers(serverCache.items);
      setIsLoading(false);
      return () => {
        mounted = false;
      };
    }

    setIsLoading(true);
    apiJson<Partial<ServerCatalogItem>[]>("/api/v1/servers")
      .then((data) => {
        const list = Array.isArray(data)
          ? data.map((row) => normalizeServer(row)).filter((row): row is ServerCatalogItem => !!row)
          : [];
        serverCache.items = list;
        serverCache.loaded = true;
        if (!mounted) return;
        setServers(list);
      })
      .catch((e: any) => {
        if (!mounted) return;
        setServers([]);
        toast.error("서버 목록 조회 실패", { description: e?.message ?? "알 수 없는 오류" });
      })
      .finally(() => {
        if (!mounted) return;
        setIsLoading(false);
      });

    return () => {
      mounted = false;
    };
  }, []);

  return { servers, isLoading };
}
