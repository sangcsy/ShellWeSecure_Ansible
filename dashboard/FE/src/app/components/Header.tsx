import { Link } from "react-router-dom";
import { Shield, Clock, Wifi, WifiOff, Sun, Moon } from "lucide-react";
import { useEffect, useState } from "react";

interface AppHeaderProps {
  isDarkMode: boolean;
  onToggleDarkMode: () => void;
  scanStatus?: string;
}

export function AppHeader({
  isDarkMode,
  onToggleDarkMode,
  scanStatus,
}: AppHeaderProps) {

  const [currentTime, setCurrentTime] = useState(new Date());
  const [isOnline, setIsOnline] = useState(
    typeof navigator !== "undefined" ? navigator.onLine : true
  );

  useEffect(() => {
    const timer = setInterval(() => setCurrentTime(new Date()), 1000);
    return () => clearInterval(timer);
  }, []);

  useEffect(() => {
    const on = () => setIsOnline(true);
    const off = () => setIsOnline(false);

    window.addEventListener("online", on);
    window.addEventListener("offline", off);

    return () => {
      window.removeEventListener("online", on);
      window.removeEventListener("offline", off);
    };
  }, []);

  const cardBg = isDarkMode ? "bg-zinc-950/95" : "bg-white";
  const borderColor = isDarkMode ? "border-zinc-700" : "border-slate-300";
  const textPrimary = isDarkMode ? "text-gray-300" : "text-gray-900";
  const hoverBg = isDarkMode ? "hover:bg-zinc-900/70" : "hover:bg-slate-50";
  const panelShadow = isDarkMode ? "shadow-lg shadow-black/35" : "shadow-md shadow-slate-300/60";

  return (
    <div className={`border ${borderColor} ${cardBg} ${panelShadow} p-3 shrink-0`}>
      <div className="flex items-center justify-between mb-2">
        <Link to="/" className="flex items-center gap-3">
          <Shield className="size-5 text-orange-500" />
          <div>
            <div className={`text-base font-semibold ${textPrimary}`}>
              보안 취약점 진단 시스템
            </div>
            <div className="text-[10px] text-gray-500">
              Security Vulnerability Assessment Dashboard
            </div>
          </div>
        </Link>

        <div className="flex items-center gap-3 text-xs">
          <button
            onClick={onToggleDarkMode}
            className={`p-2 rounded border ${borderColor} ${hoverBg}`}
          >
            {isDarkMode ? <Sun className="size-4" /> : <Moon className="size-4" />}
          </button>

          {isOnline ? (
            <>
              <Wifi className="size-3 text-green-500" />
              <span className="text-green-500">온라인</span>
            </>
          ) : (
            <>
              <WifiOff className="size-3 text-red-500" />
              <span className="text-red-500">오프라인</span>
            </>
          )}

          <Clock className="size-3 text-gray-500" />
          <span>
            {currentTime.toLocaleTimeString("ko-KR", {
              hour: "2-digit",
              minute: "2-digit",
              second: "2-digit",
            })}
          </span>
        </div>
      </div>
    </div>
  );
}
