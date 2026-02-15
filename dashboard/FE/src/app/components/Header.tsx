import { Link } from "react-router-dom";
import { Shield, Clock, Wifi, WifiOff, Sun, Moon } from "lucide-react";
import { useEffect, useState } from "react";
import { getDashboardTheme } from "./ui/dashboard-theme";

interface AppHeaderProps {
  isDarkMode: boolean;
  onToggleDarkMode: () => void;
  scanStatus?: string;
  onLogout?: () => void;
}

export function AppHeader({
  isDarkMode,
  onToggleDarkMode,
  scanStatus,
  onLogout,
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

  const theme = getDashboardTheme(isDarkMode);
  const { cardBg, borderColor, textPrimary, textSecondary, hoverBg } = theme;

  return (
    <div className="flex flex-col gap-2 sm:flex-row sm:items-center sm:justify-between">
      <Link to="/" className="flex items-center gap-3">
        <Shield className="size-5 text-orange-500" />
        <div>
          <div className={`text-base font-semibold ${textPrimary}`}>
            보안 취약점 진단 시스템
          </div>
          <div className={`text-xs ${textSecondary}`}>
            Security Vulnerability Assessment Dashboard
          </div>
        </div>
      </Link>

      <div className="flex flex-wrap items-center gap-2 sm:gap-3 text-xs">
        {onLogout && (
          <button
            type="button"
            onClick={onLogout}
            className={`px-2 py-1 rounded border transition-colors border-orange-900/50 bg-orange-500/10 text-orange-500 hover:bg-orange-500/20`}
          >
            로그아웃
          </button>
        )}
        <button
          type="button"
          onClick={onToggleDarkMode}
          aria-label={isDarkMode ? "라이트 모드로 전환" : "다크 모드로 전환"}
          className={`p-2 rounded border transition-colors ${borderColor} ${cardBg} ${hoverBg} ${textPrimary}`}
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

        <Clock className={`size-3 ${textSecondary}`} />
        <span>
          {currentTime.toLocaleTimeString("ko-KR", {
            hour: "2-digit",
            minute: "2-digit",
            second: "2-digit",
          })}
        </span>
      </div>
    </div>
  );
}
