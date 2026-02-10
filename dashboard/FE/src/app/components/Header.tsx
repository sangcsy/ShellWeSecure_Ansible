import { Link } from "react-router-dom";
import { Shield, Clock, Wifi, WifiOff, Sun, Moon } from "lucide-react";

type AppHeaderProps = {
  isDarkMode: boolean;
  onToggleDarkMode: () => void;

  // 실시간/온라인
  currentTime: Date;
  isOnline: boolean;

  // (선택) 스캔 상태 뱃지
  scanStatus?: "완료" | "진행중" | "대기중";
};

export function AppHeader({
  isDarkMode,
  onToggleDarkMode,
  currentTime,
  isOnline,
  scanStatus,
}: AppHeaderProps) {
  const cardBg = isDarkMode ? "bg-zinc-950" : "bg-gray-50";
  const borderColor = isDarkMode ? "border-zinc-800" : "border-gray-200";
  const textPrimary = isDarkMode ? "text-gray-300" : "text-gray-900";
  const hoverBg = isDarkMode ? "hover:bg-zinc-900/50" : "hover:bg-gray-100";

  return (
    <div className={`border ${borderColor} ${cardBg} p-3 shrink-0`}>
      <div className="flex items-center justify-between mb-2">
        {/* Logo (클릭 시 홈) */}
        <Link to="/" className="flex items-center gap-3">
          <Shield className="size-5 text-orange-500" />
          <div>
            <div className={`text-base font-semibold ${textPrimary}`}>보안 취약점 진단 시스템</div>
            <div className="text-[10px] text-gray-500">Security Vulnerability Assessment Dashboard</div>
          </div>
        </Link>

        {/* Right status */}
        <div className="flex items-center gap-3 text-xs">
          <button
            onClick={onToggleDarkMode}
            className={`p-2 rounded ${borderColor} border ${hoverBg} transition-colors`}
            title="다크모드 전환"
          >
            {isDarkMode ? <Sun className="size-4" /> : <Moon className="size-4" />}
          </button>

          {scanStatus && (
            <>
              <span
                className={`${
                  scanStatus === "완료"
                    ? "text-green-500"
                    : scanStatus === "진행중"
                    ? "text-yellow-500"
                    : "text-gray-500"
                }`}
              >
                [스캔 {scanStatus}]
              </span>
              <span className={isDarkMode ? "text-gray-600" : "text-gray-400"}>|</span>
            </>
          )}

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

          <span className={isDarkMode ? "text-gray-600" : "text-gray-400"}>|</span>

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
