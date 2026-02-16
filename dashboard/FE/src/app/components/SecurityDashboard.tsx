import { Link, useNavigate, useParams } from "react-router-dom";
import { useState, useEffect, useMemo } from "react";
import {
  Shield,
  Terminal,
  Database,
  Search,
  X,
  Filter,
  Eye,
  Download,
  Send,
  Bot,
  Loader2,
  CheckCircle2,
  AlertTriangle,
  CircleHelp,
  Ban,
} from "lucide-react";
import { PieChart, Pie, Cell, Tooltip, ResponsiveContainer } from "recharts";
import { Dialog, DialogContent, DialogHeader, DialogTitle, DialogDescription } from "./ui/dialog";
import {
  AlertDialog,
  AlertDialogContent,
  AlertDialogDescription,
  AlertDialogFooter,
  AlertDialogHeader,
  AlertDialogTitle,
} from "./ui/alert-dialog";
import { Button } from "./ui/button";
import { Input } from "./ui/input";
import { SecurityChatbot } from "./SecurityChatbot";
import { toast } from "sonner";
import { Skeleton } from "./ui/skeleton";
import { AppHeader } from "./Header";
import { RemediationModal, type RemediationState } from "./RemediationModal";
import { getDashboardTheme } from "./ui/dashboard-theme";
import { useThemeMode } from "./ui/theme-mode";
import { useDashboardData } from "./hooks/use-dashboard-data";
import { apiJson, clearAuthToken } from "./lib/api-client";
import {
  executionModeLabel,
  getExecutionMode,
  setExecutionMode,
  toggleExecutionMode,
  type ExecutionMode,
} from "./lib/execution-mode";
import ExcelJS from "exceljs";
import { Sheet, SheetContent, SheetDescription, SheetTitle } from "./ui/sheet";

type Severity = "critical" | "high" | "medium" | "low";
type SeverityLevel = "high" | "medium" | "low";
type SeverityFilter = "전체" | SeverityLevel;
type Status = "양호" | "취약" | "수동 확인 필요" | "점검 불가";

interface Vulnerability {
  id: string;
  code: string;
  title: string;
  severity: Severity;
  category: string;
  status: Status;
  discoveredDate: string;
  description: string;
  currentState: string;
  recommendedState: string;
  operationalMeaning: string;
  inspectionCode: string;
}

interface ActionResultItem {
  CHECK_CODE?: string;
  ACTION_STATUS?: string;
  CURRENT_STATE?: string;
  TIMESTAMP?: string;
}

interface ActionStatusPayload {
  historyId: string;
  status: string;
  serverName: string;
  progress: {
    current: number;
    total: number;
    percent: number;
  };
  results: ActionResultItem[];
}

interface RecentActionSession {
  historyId: string;
  serverName: string;
  startedAt: string;
  durationSec: number;
  status: string;
  targetCount: number;
  completedCount: number;
  successCount: number;
  failedCount: number;
  rollbackCount: number;
  requestedCodes: string[];
  rollbackReady: boolean;
  rollbackReason: string;
}

interface RollbackRunResponse {
  status: string;
  actionHistoryId: string;
  rollbackHistoryId?: string;
  serverName: string;
  message: string;
}

const mockVulnerabilities: Vulnerability[] = [
  {
    id: "1",
    code: "U-01",
    title: "root 계정 원격 접속 제한",
    severity: "critical",
    category: "계정 관리",
    status: "취약",
    discoveredDate: "2024-02-01",
    description: "root 계정의 원격 접속이 허용되어 있어 무차별 대입 공격에 취약합니다.",
    currentState: "PermitRootLogin yes",
    recommendedState: "PermitRootLogin no",
    operationalMeaning: "시스템 최고 관리자 계정이 외부에서 직접 접속 가능한 상태로, 보안 위협이 높습니다.",
    inspectionCode: "grep PermitRootLogin /etc/ssh/sshd_config"
  },
  {
    id: "2",
    code: "U-02",
    title: "패스워드 복잡성 설정",
    severity: "high",
    category: "계정 관리",
    status: "취약",
    discoveredDate: "2024-02-02",
    description: "패스워드 복잡성 정책이 미설정되어 약한 패스워드 사용 가능",
    currentState: "복잡성 정책 미설정",
    recommendedState: "최소 8자, 영문/숫자/특수문자 조합",
    operationalMeaning: "사용자가 단순한 패스워드를 설정할 수 있어 계정 탈취 위험이 있습니다.",
    inspectionCode: "cat /etc/pam.d/system-auth"
  },
  {
    id: "3",
    code: "U-03",
    title: "계정 잠금 임계값 설정",
    severity: "high",
    category: "계정 관리",
    status: "취약",
    discoveredDate: "2024-02-03",
    description: "로그인 실패 시 계정 잠금 설정이 되어있지 않음",
    currentState: "잠금 정책 없음",
    recommendedState: "5회 실패 시 계정 잠금",
    operationalMeaning: "무차별 대입 공격에 대한 방어가 불가능합니다.",
    inspectionCode: "cat /etc/pam.d/system-auth | grep pam_tally"
  },
  {
    id: "4",
    code: "U-04",
    title: "패스워드 파일 보호",
    severity: "medium",
    category: "파일 및 디렉토리 관리",
    status: "양호",
    discoveredDate: "2024-01-28",
    description: "패스워드 파일의 권한이 적절하게 설정되어 있음",
    currentState: "-rw-r--r-- /etc/passwd",
    recommendedState: "-rw-r--r-- 또는 더 제한적",
    operationalMeaning: "패스워드 파일 권한이 적절히 설정되어 정보 노출 위험이 낮습니다.",
    inspectionCode: "ls -l /etc/passwd /etc/shadow"
  },
  {
    id: "5",
    code: "U-05",
    title: "root 홈, 패스 디렉토리 권한 및 패스 설정",
    severity: "medium",
    category: "파일 및 디렉토리 관리",
    status: "수동 확인 필요",
    discoveredDate: "2024-02-04",
    description: "root 계정의 PATH 환경변수에 '.' 포함 여부 확인 필요",
    currentState: "수동 점검 필요",
    recommendedState: "PATH에 현재 디렉토리(.) 미포함",
    operationalMeaning: "트로이목마 공격 취약점이 존재할 수 있습니다.",
    inspectionCode: "echo $PATH"
  },
  {
    id: "6",
    code: "U-06",
    title: "파일 및 디렉토리 소유자 설정",
    severity: "low",
    category: "파일 및 디렉토리 관리",
    status: "양호",
    discoveredDate: "2024-01-25",
    description: "소유자가 존재하지 않는 파일 및 디렉토리가 없음",
    currentState: "소유자 없는 파일 0개",
    recommendedState: "소유자 없는 파일 없음",
    operationalMeaning: "파일 소유권이 명확하게 관리되고 있습니다.",
    inspectionCode: "find / -nouser -o -nogroup 2>/dev/null"
  },
  {
    id: "7",
    code: "U-07",
    title: "/etc/passwd 파일 소유자 및 권한 설정",
    severity: "critical",
    category: "파일 및 디렉토리 관리",
    status: "취약",
    discoveredDate: "2024-02-01",
    description: "/etc/passwd 파일의 권한이 644보다 큰 값으로 설정되어 있음",
    currentState: "-rw-rw-r-- /etc/passwd",
    recommendedState: "-rw-r--r-- (644)",
    operationalMeaning: "시스템 계정 정보가 노출될 위험이 있습니다.",
    inspectionCode: "ls -l /etc/passwd"
  },
  {
    id: "8",
    code: "U-08",
    title: "/etc/shadow 파일 소유자 및 권한 설정",
    severity: "critical",
    category: "파일 및 디렉토리 관리",
    status: "점검 불가",
    discoveredDate: "2024-01-30",
    description: "권한 부족으로 파일 확인 불가",
    currentState: "접근 권한 없음",
    recommendedState: "-r-------- (400)",
    operationalMeaning: "점검을 위해 적절한 권한 필요",
    inspectionCode: "ls -l /etc/shadow"
  }
];

const normalizeSeverityLevel = (severity: Severity): SeverityLevel => (
  severity === "critical" ? "high" : severity
);

const getSeverityLabel = (severity: Severity) => {
  switch (normalizeSeverityLevel(severity)) {
    case "high": return "높음";
    case "medium": return "보통";
    case "low": return "낮음";
  }
};

const getSeverityColor = (severity: Severity, isDark: boolean) => {
  const normalized = normalizeSeverityLevel(severity);
  if (isDark) {
    switch (normalized) {
      case "high": return "text-orange-500";
      case "medium": return "text-yellow-500";
      case "low": return "text-zinc-400";
    }
  } else {
    switch (normalized) {
      case "high": return "text-orange-600";
      case "medium": return "text-yellow-600";
      case "low": return "text-slate-500";
    }
  }
};

const getStatusColor = (status: Status, isDark: boolean) => {
  if (isDark) {
    switch (status) {
      case "양호": return "text-green-500";
      case "취약": return "text-red-500";
      case "수동 확인 필요": return "text-yellow-500";
      case "점검 불가": return "text-zinc-400";
    }
  } else {
    switch (status) {
      case "양호": return "text-green-600";
      case "취약": return "text-red-600";
      case "수동 확인 필요": return "text-yellow-600";
      case "점검 불가": return "text-slate-500";
    }
  }
};

const getStatusBadgeMeta = (status: Status, isDark: boolean) => {
  if (status === "양호") {
    return {
      icon: CheckCircle2,
      className: isDark
        ? "text-green-300 bg-green-500/15 border-green-500/40"
        : "text-green-700 bg-green-100 border-green-300",
    };
  }
  if (status === "취약") {
    return {
      icon: AlertTriangle,
      className: isDark
        ? "text-red-300 bg-red-500/15 border-red-500/40"
        : "text-red-700 bg-red-100 border-red-300",
    };
  }
  if (status === "수동 확인 필요") {
    return {
      icon: CircleHelp,
      className: isDark
        ? "text-yellow-200 bg-yellow-500/15 border-yellow-500/40"
        : "text-yellow-700 bg-yellow-100 border-yellow-300",
    };
  }
  return {
    icon: Ban,
    className: isDark
      ? "text-zinc-300 bg-zinc-500/15 border-zinc-500/40"
      : "text-zinc-700 bg-zinc-100 border-zinc-300",
  };
};

const getStatusLabel = (status: Status) => (status === "수동 확인 필요" ? "수동 확인" : status);

const getActionSessionStatusLabel = (status: string) => {
  const s = (status || "").trim().toUpperCase();
  if (s === "SUCCESS" || s === "완료".toUpperCase()) return "완료";
  if (s === "RUNNING" || s === "진행중".toUpperCase()) return "진행중";
  if (s === "FAIL" || s === "FAILED" || s === "실패".toUpperCase()) return "실패";
  return status || "UNKNOWN";
};

const getActionSessionStatusClass = (status: string, isDark: boolean) => {
  const s = (status || "").trim().toUpperCase();
  if (s === "SUCCESS" || s === "완료".toUpperCase()) {
    return isDark
      ? "text-green-300 bg-green-500/15 border-green-500/40"
      : "text-green-700 bg-green-100 border-green-300";
  }
  if (s === "RUNNING" || s === "진행중".toUpperCase()) {
    return isDark
      ? "text-cyan-300 bg-cyan-500/15 border-cyan-500/40"
      : "text-cyan-700 bg-cyan-100 border-cyan-300";
  }
  if (s === "FAIL" || s === "FAILED" || s === "실패".toUpperCase()) {
    return isDark
      ? "text-red-300 bg-red-500/15 border-red-500/40"
      : "text-red-700 bg-red-100 border-red-300";
  }
  return isDark
    ? "text-zinc-300 bg-zinc-500/15 border-zinc-500/40"
    : "text-zinc-700 bg-zinc-100 border-zinc-300";
};

const splitDateTime = (value: string) => {
  if (!value) return { date: "-", time: "-" };
  const raw = value.trim();
  if (!raw) return { date: "-", time: "-" };
  if (raw.includes("T")) {
    const normalized = raw.replace("Z", "").split(".")[0];
    const [date = "-", time = "-"] = normalized.split("T");
    return { date, time: time || "-" };
  }
  if (raw.includes(" ")) {
    const [date = "-", time = "-"] = raw.split(" ");
    return { date, time: time || "-" };
  }
  return { date: raw, time: "-" };
};

// 기준상태
const BASELINE_BY_UCODE: Record<string, string> = {
  "U-01": "원격터미널 서비스를 사용하지 않거나, 사용 시 root 직접 접속을 차단한 경우",
  "U-02": "비밀번호 관리 정책이 설정된 경우",
  "U-03": "계정 잠금 임계값이 10회 이하의 값으로 설정된 경우",
  "U-04": "쉐도우 비밀번호를 사용하거나, 비밀번호를 암호화하여 저장하는 경우",
  "U-05": "root 계정과 동일한 UID를 갖는 계정이 존재하지 않는 경우",
  "U-06": "su 명령어를 특정 그룹에 속한 사용자만 사용하도록 제한된 경우",
  "U-07": "불필요한 계정이 존재하지 않는 경우",
  "U-08": "관리자 그룹에 불필요한 계정이 등록되어 있지 않은 경우",
  "U-09": "시스템 관리나 운용에 불필요한 그룹이 제거된 경우",
  "U-10": "동일한 UID로 설정된 사용자 계정이 존재하지 않는 경우",
  "U-11": "로그인이 필요하지 않은 계정에 /bin/false(/sbin/nologin) 쉘이 부여된 경우",
  "U-12": "Session Timeout이 600초(10분) 이하로 설정된 경우",
  "U-13": "SHA-2 이상의 안전한 비밀번호 암호화 알고리즘을 사용하는 경우",
  "U-14": "PATH 환경변수에 '.' 이 맨 앞이나 중간에 포함되지 않은 경우",
  "U-15": "소유자가 존재하지 않는 파일 및 디렉터리가 존재하지 않는 경우",
  "U-16": "/etc/passwd 파일의 소유자가 root이고, 권한이 644 이하인 경우",
  "U-17": "시스템 시작 스크립트 파일의 소유자가 root이고, 일반 사용자의 쓰기 권한이 제거된 경우",
  "U-18": "/etc/shadow 파일의 소유자가 root이고, 권한이 400 이하인 경우",
  "U-19": "/etc/hosts 파일의 소유자가 root이고, 권한이 644 이하인 경우",
  "U-20": "/etc/(x)inetd.conf 파일의 소유자가 root이고, 권한이 600 이하인 경우",
  "U-21": "/etc/(r)syslog.conf 파일의 소유자가 root(또는 bin, sys)이고, 권한이 640 이하인 경우",
  "U-22": "/etc/services 파일의 소유자가 root(또는 bin, sys)이고, 권한이 644 이하인 경우",
  "U-23": "주요 실행 파일의 권한에 SUID와 SGID에 대한 설정이 부여되어 있지 않은 경우",
  "U-24": "홈 디렉터리 환경변수 파일 소유자가 root 또는 해당 계정으로 지정되어 있고, 홈 디렉터리 환경변수 파일에 root 계정과 소유자만 쓰기 권한이 부여된 경우",
  "U-25": "world writable 파일이 존재하지 않거나, 존재 시 설정 이유를 인지하고 있는 경우",
  "U-26": "/dev 디렉터리에 대한 파일 점검 후 존재하지 않는 device 파일을 제거한 경우",
  "U-27": "rlogin/rsh/rexec 서비스를 미사용하거나, 사용 시 /etc/hosts.equiv 및 $HOME/.rhosts 파일이 적절한 소유자(root 또는 해당 계정), 권한 600 이하, '+' 설정 미존재로 안전하게 설정된 경우",
  "U-28": "접속을 허용할 특정 호스트에 대한 IP주소 및 포트 제한을 설정한 경우",
  "U-29": "/etc/hosts.lpd 파일이 존재하지 않거나, 불가피하게 사용 시 /etc/hosts.lpd 파일의 소유자가 root이고, 권한이 600 이하인 경우",
  "U-30": "UMASK 값이 022 이상으로 설정된 경우",
  "U-31": "홈 디렉토리 소유자가 해당 계정이고, 타 사용자 쓰기 권한이 제거된 경우",
  "U-32": "홈 디렉토리가 존재하지 않는 계정이 발견되지 않는 경우",
  "U-33": "불필요하거나 의심스러운 숨겨진 파일 및 디렉토리를 제거한 경우",
  "U-34": "Finger 서비스가 비활성화된 경우",
  "U-35": "공유 서비스에 대해 익명 접근을 제한한 경우",
  "U-36": "불필요한 r 계열 서비스가 비활성화된 경우",
  "U-37": "crontab 및 at 명령어에 일반 사용자 실행 권한이 제거되어 있으며, cron 및 at 관련 파일 권한이 640 이하인 경우",
  "U-38": "DoS 공격에 취약한 서비스가 비활성화된 경우",
  "U-39": "불필요한 NFS 서비스 관련 데몬이 비활성화된 경우",
  "U-40": "접근 통제가 설정되어 있으며 NFS 설정 파일 접근 권한이 644 이하인 경우",
  "U-41": "automountd 서비스가 비활성화된 경우",
  "U-42": "불필요한 RPC 서비스가 비활성화된 경우",
  "U-43": "NIS 서비스가 비활성화되어 있거나, 불가피하게 사용 시 NIS+ 서비스를 사용하는 경우",
  "U-44": "tftp, talk, ntalk 서비스가 비활성화된 경우",
  "U-45": "메일 서비스 버전이 최신 버전인 경우",
  "U-46": "일반 사용자의 메일 서비스 실행 방지가 설정된 경우",
  "U-47": "릴레이 제한이 설정된 경우",
  "U-48": "noexpn, novrfy 옵션이 설정된 경우",
  "U-49": "주기적으로 패치를 관리하는 경우",
  "U-50": "Zone Transfer를 허가된 사용자에게만 허용한 경우",
  "U-51": "DNS 서비스의 동적 업데이트 기능이 비활성화되었거나, 활성화 시 적절한 접근통제를 수행하고 있는 경우",
  "U-52": "원격 접속 시 Telnet 프로토콜을 비활성화하고 있는 경우",
  "U-53": "FTP 접속 배너에 노출되는 정보가 없는 경우",
  "U-54": "암호화되지 않은 FTP 서비스가 비활성화된 경우",
  "U-55": "FTP 계정에 /bin/false(/sbin/nologin) 쉘이 부여된 경우",
  "U-56": "특정 IP주소 또는 호스트에서만 FTP 서버에 접속할 수 있도록 접근 제어 설정을 적용한 경우",
  "U-57": "root 계정 접속을 차단한 경우",
  "U-58": "SNMP 서비스를 사용하지 않는 경우",
  "U-59": "SNMP 서비스를 v3 이상으로 사용하는 경우",
  "U-60": "SNMP Community String 기본값인 'public', 'private'이 아닌 영문자, 숫자 포함 10자리 이상 또는 영문자, 숫자, 특수문자 포함 8자리 이상인 경우",
  "U-61": "SNMP 서비스에 접근 제어 설정이 되어 있는 경우",
  "U-62": "서버 및 Telnet, FTP, SMTP, DNS 서비스에 로그온 시 경고 메시지가 설정된 경우",
  "U-63": "/etc/sudoers 파일 소유자가 root이고, 파일 권한이 640인 경우",
  "U-64": "패치 적용 정책을 수립하여 주기적으로 패치 관리를 하고 있으며, 패치 관련 내용을 확인하고 적용하였을 경우",
  "U-65": "NTP 및 시각 동기화 설정이 기준에 따라 적용된 경우",
  "U-66": "로그 기록 정책이 보안 정책에 따라 설정되어 수립되어 있으며, 로그를 남기고 있는 경우",
  "U-67": "디렉터리 내 로그 파일의 소유자가 root이고, 권한이 644 이하인 경우",
};

const normalizeUCode = (code: unknown) => {
  if (!code) return "";
  const m = String(code).trim().toUpperCase().match(/^U-?(\d+)$/);
  return m ? `U-${m[1].padStart(2, "0")}` : String(code).trim().toUpperCase();
};

const getBaseline = (code: unknown) =>
  BASELINE_BY_UCODE[normalizeUCode(code)] ?? "기준상태 미정(수동 확인)";

const getAreaByUCode = (code: unknown): string => {
  const u = normalizeUCode(code);
  const n = Number(u.replace("U-", ""));

  if (n >= 1 && n <= 13) return "계정 관리";
  if (n >= 14 && n <= 33) return "파일 및 디렉토리 관리";
  if (n >= 34 && n <= 63) return "서비스 관리";
  if (n >= 64 && n <= 67) return "패치 관리";

  return "기타";
};

const sleep = (ms: number) => new Promise((resolve) => setTimeout(resolve, ms));

export function SecurityDashboard() {
  const { isDarkMode, toggleMode } = useThemeMode();
  const navigate = useNavigate();
  const { historyId } = useParams<{ historyId: string }>();
  const [selectedVuln, setSelectedVuln] = useState<Vulnerability | null>(null);
  const [detailLoading, setDetailLoading] = useState(false);
  const [detailError, setDetailError] = useState<string | null>(null);
  const [searchQuery, setSearchQuery] = useState("");
  const [categoryFilter, setCategoryFilter] = useState<string>("전체");
  const [statusFilter, setStatusFilter] = useState<Status | "전체">("전체");
  const [severityFilter, setSeverityFilter] = useState<SeverityFilter>("전체");
  const [selectedServer, setSelectedServer] = useState<string>("rocky9-server1");
  const [executionMode, setExecutionModeState] = useState<ExecutionMode>(() => getExecutionMode());
  const [isRemediationOpen, setIsRemediationOpen] = useState(false);
  const [remStateByCode, setRemStateByCode] = useState<Record<string, RemediationState>>({});
  const [remErrorByCode, setRemErrorByCode] = useState<Record<string, string | undefined>>({});
  const [bulkRunning, setBulkRunning] = useState(false);
  const [postActionOpen, setPostActionOpen] = useState(false);
  const [postActionDoneCodes, setPostActionDoneCodes] = useState<string[]>([]);
  const [postActionFailedCodes, setPostActionFailedCodes] = useState<string[]>([]);
  const [postActionRecheckCodes, setPostActionRecheckCodes] = useState<string[]>([]);
  const [recheckRunning, setRecheckRunning] = useState(false);
  const [recheckError, setRecheckError] = useState<string | null>(null);
  const [recentAction, setRecentAction] = useState<RecentActionSession | null>(null);
  const [recentActionLoading, setRecentActionLoading] = useState(false);
  const [recentActionError, setRecentActionError] = useState<string | null>(null);
  const [recentActionDetailOpen, setRecentActionDetailOpen] = useState(false);
  const [recentActionDetailLoading, setRecentActionDetailLoading] = useState(false);
  const [recentActionDetail, setRecentActionDetail] = useState<ActionStatusPayload | null>(null);
  const [recentRecheckRunning, setRecentRecheckRunning] = useState(false);
  const [rollbackConfirmOpen, setRollbackConfirmOpen] = useState(false);
  const [rollbackRunning, setRollbackRunning] = useState(false);
  const [isChatbotSheetOpen, setIsChatbotSheetOpen] = useState(false);
  const {
    vulnerabilities,
    stats,
    historyServerName,
    historyDisplayName,
    isLoading,
  } = useDashboardData(historyId);
  const servers = [
    { id: "rocky9-server1", name: "rocky9-server1", ip: "192.168.1.101", os: "Rocky9" },
    { id: "rocky9-server2", name: "rocky9-server2", ip: "192.168.1.102", os: "Rocky9" },
    { id: "rocky10-server1", name: "rocky10-server1", ip: "192.168.1.201", os: "Rocky10" },
    { id: "rocky10-server2", name: "rocky10-server2", ip: "192.168.1.202", os: "Rocky10" },
    { id: "ubuntu24-server1", name: "ubuntu24-server1", ip: "192.168.1.301", os: "Ubuntu24" },
    { id: "ubuntu24-server2", name: "ubuntu24-server2", ip: "192.168.1.302", os: "Ubuntu24" },
  ];

  const preferredServerId = historyServerName ?? selectedServer;
  const currentServer = servers.find(
    (s) =>
      s.id === preferredServerId ||
      s.name === preferredServerId
  );

  useEffect(() => {
    if (historyServerName) setSelectedServer(historyServerName);
  }, [historyServerName]);

  // 필터링된 취약점 목록
  const sourceVulnerabilities = historyId ? vulnerabilities : mockVulnerabilities;
  const filteredVulnerabilities = useMemo(() => {
    const q = searchQuery.toLowerCase();
    return sourceVulnerabilities.filter((vuln) => {
      const matchesSearch =
        vuln.title.toLowerCase().includes(q) ||
        vuln.code.toLowerCase().includes(q) ||
        vuln.description.toLowerCase().includes(q);
      const matchesCategory = categoryFilter === "전체" || vuln.category === categoryFilter;
      const matchesStatus = statusFilter === "전체" || vuln.status === statusFilter;
      const matchesSeverity = severityFilter === "전체" || normalizeSeverityLevel(vuln.severity) === severityFilter;
      return matchesSearch && matchesCategory && matchesStatus && matchesSeverity;
    });
  }, [sourceVulnerabilities, searchQuery, categoryFilter, statusFilter, severityFilter]);

  // 통계 계산
  const totalVulnerabilities = stats?.total ?? sourceVulnerabilities.length;
  const vulnerableCount = stats?.vulnerable ?? sourceVulnerabilities.filter(v => v.status === "취약").length;
  const manualCheckCount = sourceVulnerabilities.filter(v => v.status === "수동 확인 필요").length;
  const goodCount = stats?.good ?? sourceVulnerabilities.filter(v => v.status === "양호").length;
  const showSkeleton = isLoading && sourceVulnerabilities.length === 0 && !stats;

  // 카테고리 목록
  const categories = useMemo(
    () => ["전체", ...Array.from(new Set(sourceVulnerabilities.map((v) => v.category)))],
    [sourceVulnerabilities]
  );
  const statuses: (Status | "전체")[] = ["전체", "양호", "취약", "수동 확인 필요", "점검 불가"];

  // 상태별 데이터
  const statusData = useMemo(
    () => [
      { name: "양호", value: sourceVulnerabilities.filter((v) => v.status === "양호").length, color: "#22c55e" },
      { name: "취약", value: sourceVulnerabilities.filter((v) => v.status === "취약").length, color: "#ef4444" },
      { name: "수동 확인", value: sourceVulnerabilities.filter((v) => v.status === "수동 확인 필요").length, color: "#eab308" },
      { name: "점검 불가", value: sourceVulnerabilities.filter((v) => v.status === "점검 불가").length, color: "#6b7280" },
    ],
    [sourceVulnerabilities]
  );

  const theme = getDashboardTheme(isDarkMode);
  const { bgColor, cardBg, borderColor, textPrimary, textSecondary, hoverBg, panelShadow, tableHeadBg, dividerTone } = theme;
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

  const normalizeCode = (code: string) => normalizeUCode(code);
  const resolveServerName = () => historyServerName ?? currentServer?.id ?? selectedServer;
  const isActionDone = (status: string) => {
    const s = (status || "").trim();
    if (!s) return false;
    if (s === "PENDING" || s === "RUNNING" || s === "진행중" || s === "대기중" || s === "요청중") return false;
    return true;
  };
  const isActionSuccess = (status: string) => {
    const s = (status || "").trim();
    return s === "조치완료" || s === "조치불필요" || s === "DRY-RUN" || s === "SUCCESS" || s === "완료";
  };

  const ACTIONABLE_CODES = [
    "U-01", "U-03", "U-04", "U-12", "U-13", "U-16",
    "U-18", "U-19", "U-21", "U-22", "U-30", "U-34",
    "U-41", "U-43", "U-44", "U-52", "U-62", "U-63",
  ];
  const ACTIONABLE_SET = new Set(ACTIONABLE_CODES);
  const actionOrder = new Map(ACTIONABLE_CODES.map((c, i) => [c, i]));
  const handleLogout = () => {
    clearAuthToken();
    navigate("/login", { replace: true });
  };
  const handleToggleExecutionMode = () => {
    setExecutionModeState((prev) => {
      const next = toggleExecutionMode(prev);
      setExecutionMode(next);
      toast.info(`실행 모드 변경: ${executionModeLabel(next)}`);
      return next;
    });
  };

  const remediationItems = sourceVulnerabilities
    .filter((v) => ACTIONABLE_SET.has(normalizeCode(v.code)))
    .sort((a, b) => (actionOrder.get(normalizeCode(a.code)) ?? 999) - (actionOrder.get(normalizeCode(b.code)) ?? 999));
  const recentActionDetailResults = recentActionDetail?.results ?? [];
  const recentActionDetailSuccessCount = recentActionDetailResults.filter((r) => isActionSuccess(String(r?.ACTION_STATUS ?? ""))).length;
  const recentActionDetailRollbackCount = recentActionDetailResults.filter((r) => String(r?.ACTION_STATUS ?? "").trim() === "롤백완료").length;
  const recentActionDetailFailedCount = recentActionDetailResults.length - recentActionDetailSuccessCount - recentActionDetailRollbackCount;

  const loadRecentActionSession = async (serverName: string, quiet = false) => {
    if (!historyId || !serverName) return;
    setRecentActionLoading(true);
    if (!quiet) setRecentActionError(null);
    try {
      const url = `/api/v1/action/recent?server_name=${encodeURIComponent(serverName)}`;
      const data = await apiJson<RecentActionSession | null>(url);
      setRecentAction(data);
      setRecentActionError(null);
    } catch (e: any) {
      const msg = e?.message ?? "최근 조치 세션 조회 실패";
      setRecentAction(null);
      setRecentActionError(msg);
      if (!quiet) toast.error("최근 조치 세션 조회 실패", { description: msg });
    } finally {
      setRecentActionLoading(false);
    }
  };

  const handleOpenRecentActionResult = async () => {
    if (!recentAction) return;
    setRecentActionDetailLoading(true);
    try {
      const data = await apiJson<ActionStatusPayload>(`/api/v1/action/status/${recentAction.historyId}`);
      setRecentActionDetail(data);
      setRecentActionDetailOpen(true);
    } catch (e: any) {
      toast.error("조치 결과 조회 실패", { description: e?.message ?? "상세 조회 실패" });
    } finally {
      setRecentActionDetailLoading(false);
    }
  };

  const handleRunRecentRecheck = async () => {
    const serverName = resolveServerName();
    const targetCodes = Array.from(new Set((recentAction?.requestedCodes ?? []).map((c) => normalizeCode(c)))).filter(Boolean);
    if (!serverName) {
      toast.error("재점검 대상 서버를 찾을 수 없습니다.");
      return;
    }
    if (targetCodes.length === 0) {
      toast.error("최근 조치 세션의 재점검 대상 항목이 없습니다.");
      return;
    }

    setRecentRecheckRunning(true);
    try {
      const runUrl = `/api/v1/diagnostics/run?server_name=${encodeURIComponent(serverName)}&execution_mode=${encodeURIComponent(executionMode)}`;
      const runData = await apiJson<{ historyId?: string }>(runUrl, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          target_codes: targetCodes,
          recheck_context: recentAction?.rollbackCount > 0 ? "post_rollback" : "post_action",
        }),
      });
      const newHistoryId: string | undefined = runData?.historyId;
      if (!newHistoryId) throw new Error("재점검 historyId 누락");

      for (let i = 0; i < 180; i++) {
        await sleep(1000);
        let stData: any;
        try {
          stData = await apiJson<any>(`/api/v1/scan/status/${newHistoryId}`);
        } catch {
          continue;
        }
        const raw = String(stData?.status ?? "").trim().toUpperCase();
        if (raw === "SUCCESS" || raw === "완료".toUpperCase()) {
          toast.success("부분 재점검이 완료되었습니다.");
          navigate(`/dashboard/report/${encodeURIComponent(newHistoryId)}`);
          return;
        }
        if (raw === "FAIL" || raw === "FAILED" || raw === "실패".toUpperCase()) {
          throw new Error("부분 재점검 실행은 완료됐지만 실패 상태입니다.");
        }
      }

      throw new Error("부분 재점검 상태 확인 시간 초과");
    } catch (e: any) {
      toast.error("부분 재점검 실행 실패", { description: e?.message ?? "재점검 실행 실패" });
    } finally {
      setRecentRecheckRunning(false);
    }
  };

  const handleRunRollback = async () => {
    if (!recentAction) return;
    setRollbackRunning(true);
    try {
      const serverName = resolveServerName();
      const data = await apiJson<RollbackRunResponse>("/api/v1/action/rollback/run", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          actionHistoryId: recentAction.historyId,
          serverName,
        }),
      });
      const rollbackHistoryId = (data?.rollbackHistoryId ?? "").trim();
      if (!rollbackHistoryId) {
        toast.error("롤백 실행 실패", { description: data?.message ?? "rollbackHistoryId 누락" });
        return;
      }

      toast.success("롤백 실행 요청 완료", { description: data?.message ?? "롤백 작업이 시작되었습니다." });

      for (let i = 0; i < 180; i++) {
        await sleep(1000);
        let stData: any;
        try {
          stData = await apiJson<any>(`/api/v1/action/status/${rollbackHistoryId}`);
        } catch {
          continue;
        }
        const raw = String(stData?.status ?? "").trim().toUpperCase();
        if (raw === "SUCCESS" || raw === "완료".toUpperCase()) {
          toast.success("롤백이 완료되었습니다.");
          const resolved = resolveServerName();
          if (resolved) await loadRecentActionSession(resolved, true);
          return;
        }
        if (raw === "FAIL" || raw === "FAILED" || raw === "실패".toUpperCase()) {
          throw new Error("롤백 실행은 완료됐지만 실패 상태입니다.");
        }
      }

      throw new Error("롤백 상태 확인 시간 초과");
    } catch (e: any) {
      toast.error("롤백 실행 실패", { description: e?.message ?? "롤백 실행 실패" });
    } finally {
      setRollbackRunning(false);
      setRollbackConfirmOpen(false);
      const serverName = resolveServerName();
      if (serverName) void loadRecentActionSession(serverName, true);
    }
  };

  useEffect(() => {
    if (!historyId) {
      setRecentAction(null);
      setRecentActionError(null);
      return;
    }
    const serverName = resolveServerName();
    if (!serverName) return;
    void loadRecentActionSession(serverName, true);
  }, [historyId, historyServerName, selectedServer]);

  const openDetail = async (vuln: Vulnerability) => {
    if (!historyId) {
      setSelectedVuln(vuln);
      return;
    }

    setDetailLoading(true);
    setDetailError(null);
    try {
      const code = normalizeCode(vuln.code);
      const detail = await apiJson<Vulnerability>(`/api/v1/dashboard/${historyId}/${code}`);
      setSelectedVuln(detail);
    } catch (e: any) {
      const msg = e?.message ?? "상세 조회 실패";
      setDetailError(msg);
      setSelectedVuln(vuln);
      toast.error("상세 조회 실패", { description: msg });
    } finally {
      setDetailLoading(false);
    }
  };

  const handleRemediateSelected = async (codes: string[]) => {
    if (!historyId || codes.length === 0) return;
    const serverName = resolveServerName();

    const normToRaw = new Map<string, string[]>();
    for (const raw of codes) {
      const norm = normalizeCode(raw);
      const arr = normToRaw.get(norm) ?? [];
      arr.push(raw);
      normToRaw.set(norm, arr);
    }
    const targets = Array.from(normToRaw.keys());
    const pending = new Set(targets);
    const outcomeByCode: Record<string, "success" | "failed"> = {};

    const applyState = (norm: string, state: RemediationState, error?: string) => {
      const raws = normToRaw.get(norm) ?? [norm];
      setRemStateByCode((prev) => {
        const next = { ...prev, [norm]: state };
        raws.forEach((r) => {
          next[r] = state;
        });
        return next;
      });
      if (error !== undefined) {
        setRemErrorByCode((prev) => {
          const next = { ...prev, [norm]: error };
          raws.forEach((r) => {
            next[r] = error;
          });
          return next;
        });
      } else {
        setRemErrorByCode((prev) => {
          const next = { ...prev, [norm]: undefined };
          raws.forEach((r) => {
            next[r] = undefined;
          });
          return next;
        });
      }
    };

    targets.forEach((norm) => applyState(norm, "running"));

    setBulkRunning(true);
    try {
      const runUrl = `/api/v1/action/run?server_name=${encodeURIComponent(serverName)}&execution_mode=${encodeURIComponent(executionMode)}`;
      const runData = await apiJson<{ historyId?: string }>(runUrl, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ target_codes: targets }),
      });
      const actionHistoryId: string | undefined = runData?.historyId;
      if (!actionHistoryId) throw new Error("action historyId 누락");

      for (let i = 0; i < 120; i++) {
        await sleep(1000);
        let stData: any;
        try {
          stData = await apiJson<any>(`/api/v1/action/status/${actionHistoryId}`);
        } catch {
          continue;
        }
        const topStatus = String(stData?.status ?? "").toUpperCase();
        const results = Array.isArray(stData?.results) ? stData.results : [];

        for (const item of results) {
          const norm = normalizeCode(item?.CHECK_CODE ?? "");
          if (!pending.has(norm)) continue;
          const actionStatus = String(item?.ACTION_STATUS ?? "");
          if (!isActionDone(actionStatus)) continue;

          if (isActionSuccess(actionStatus)) {
            applyState(norm, "success");
            outcomeByCode[norm] = "success";
          } else {
            applyState(norm, "failed", item?.CURRENT_STATE ?? `조치 상태: ${actionStatus}`);
            outcomeByCode[norm] = "failed";
          }
          pending.delete(norm);
        }

        if (pending.size === 0) break;

        if (topStatus === "FAIL" || topStatus === "FAILED" || topStatus === "SUCCESS") {
          pending.forEach((norm) => {
            applyState(norm, "failed", `최종 상태(${topStatus})에서 결과 미수신`);
            outcomeByCode[norm] = "failed";
          });
          pending.clear();
          break;
        }
      }

      if (pending.size > 0) {
        pending.forEach((norm) => {
          applyState(norm, "failed", "조치 결과 확인 시간 초과");
          outcomeByCode[norm] = "failed";
        });
      }

      const doneCodes = targets.filter((c) => outcomeByCode[c] === "success");
      const failedCodes = targets.filter((c) => outcomeByCode[c] === "failed");
      setPostActionDoneCodes(doneCodes);
      setPostActionFailedCodes(failedCodes);
      setPostActionRecheckCodes(targets);
      setRecheckError(null);
      setPostActionOpen(true);
      toast.success("조치 실행이 완료되었습니다.");
    } catch (e: any) {
      const msg = e?.message ?? "조치 실행 실패";
      targets.forEach((norm) => {
        applyState(norm, "failed", msg);
        outcomeByCode[norm] = "failed";
      });
      setPostActionDoneCodes([]);
      setPostActionFailedCodes(targets);
      setPostActionRecheckCodes(targets);
      setRecheckError(msg);
      setPostActionOpen(true);
      toast.error("조치 실행 실패", { description: msg });
    } finally {
      setBulkRunning(false);
      void loadRecentActionSession(serverName, true);
    }
  };

  const handleRunRecheck = async () => {
    const serverName = resolveServerName();
    if (!serverName) {
      setRecheckError("재점검 대상 서버를 찾을 수 없습니다.");
      toast.error("재점검 대상 서버를 찾을 수 없습니다.");
      return;
    }
    if (postActionRecheckCodes.length === 0) {
      setRecheckError("재점검 대상 항목이 없습니다.");
      toast.error("재점검 대상 항목이 없습니다.");
      return;
    }

    setRecheckRunning(true);
    setRecheckError(null);
    try {
      const runUrl = `/api/v1/diagnostics/run?server_name=${encodeURIComponent(serverName)}&execution_mode=${encodeURIComponent(executionMode)}`;
      const targetCodes = postActionRecheckCodes;
      const runData = await apiJson<{ historyId?: string }>(runUrl, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          target_codes: targetCodes,
          recheck_context: "post_action",
        }),
      });
      const newHistoryId: string | undefined = runData?.historyId;
      if (!newHistoryId) throw new Error("재점검 historyId 누락");

      for (let i = 0; i < 180; i++) {
        await sleep(1000);
        let stData: any;
        try {
          stData = await apiJson<any>(`/api/v1/scan/status/${newHistoryId}`);
        } catch {
          continue;
        }
        const raw = String(stData?.status ?? "").trim().toUpperCase();
        if (raw === "SUCCESS" || raw === "완료".toUpperCase()) {
          setPostActionOpen(false);
          toast.success("재점검이 완료되었습니다.");
          navigate(`/dashboard/report/${encodeURIComponent(newHistoryId)}`);
          return;
        }
        if (raw === "FAIL" || raw === "FAILED" || raw === "실패".toUpperCase()) {
          throw new Error("재점검 실행은 완료됐지만 실패 상태입니다.");
        }
      }

      throw new Error("재점검 상태 확인 시간 초과");
    } catch (e: any) {
      const msg = e?.message ?? "재점검 실행 실패";
      setRecheckError(msg);
      toast.error("재점검 실행 실패", { description: msg });
    } finally {
      setRecheckRunning(false);
    }
  };

  const handleOpenDetailFromRemediation = async (code: string) => {
    const found = sourceVulnerabilities.find((v) => normalizeCode(v.code) === normalizeCode(code));
    if (found) await openDetail(found);
  };

  // XLSX 다운로드 함수
  const downloadXLSX = async () => {
    try {
      // ExcelJS 라이브러리 확인
      if (typeof ExcelJS === 'undefined') {
        toast.error("XLSX 라이브러리를 불러오지 못했습니다.");
        return;
      }

      const workbook = new ExcelJS.Workbook();
      workbook.creator = "AutoEver";
      workbook.created = new Date();
      const worksheet = workbook.addWorksheet("보안점검결과", {
        views: [{ state: "frozen", ySplit: 9 }],
      });

      // =========================
      // (1) 대상정보 값 매핑
      // =========================
      const host = currentServer?.name ?? "알 수 없음";

      const osFullText = currentServer?.os ?? "알 수 없음";
      let osType = osFullText;
      const osMatch = osFullText.match(/^([A-Za-z]+)\s+(.+)$/);
      if (osMatch) {
        osType = osMatch[1];
      }
      const now = new Date();
      const pad2 = (n: number) => String(n).padStart(2, "0");
      const scanDateTime = `${now.getFullYear()}-${pad2(now.getMonth() + 1)}-${pad2(now.getDate())} ${pad2(now.getHours())}:${pad2(now.getMinutes())}:${pad2(now.getSeconds())}`;
      const tsCompact = `${now.getFullYear()}${pad2(now.getMonth() + 1)}${pad2(now.getDate())}_${pad2(now.getHours())}${pad2(now.getMinutes())}${pad2(now.getSeconds())}`;

      // =========================
      // (2) 컬럼 정의
      // =========================
      worksheet.columns = [
        { key: "category", width: 15 },
        { key: "code", width: 7 },
        { key: "title", width: 26 },
        { key: "baseline", width: 36 },
        { key: "current", width: 38 },
        { key: "status", width: 10 },
        { key: "implementationCheck", width: 11 },
        { key: "finalGood", width: 9 },
      ];

      worksheet.pageSetup = {
        paperSize: 9,
        orientation: "landscape",
        fitToPage: true,
        fitToWidth: 1,
        fitToHeight: 0,
        margins: {
          left: 0.3,
          right: 0.3,
          top: 0.5,
          bottom: 0.5,
          header: 0.2,
          footer: 0.2,
        },
      };

      // =========================
      // 스타일/헬퍼
      // =========================
      const COLOR = {
        border: "FFCBD5E1",
        text: "FF0F172A",
        mutedText: "FF64748B",
        white: "FFFFFFFF",
        titleBg: "FF0F172A",
        titleText: "FFF8FAFC",
        sectionBg: "FF334155",
        labelBg: "FFF8FAFC",
        altRowBg: "FFF8FAFC",
        goodBg: "FFDCFCE7",
        goodText: "FF166534",
        weakBg: "FFFEE2E2",
        weakText: "FF991B1B",
        manualBg: "FFFEF9C3",
        manualText: "FF854D0E",
        naBg: "FFE5E7EB",
        naText: "FF374151",
        metaBg: "FFEEF2FF",
        runningBg: "FFE0F2FE",
        runningText: "FF0C4A6E",
      };

      const setCellStyle = (
        cell: ExcelJS.Cell,
        opts?: {
          bold?: boolean;
          bg?: string;
          color?: string;
          size?: number;
          center?: boolean;
          middle?: boolean;
        }
      ) => {
        cell.font = {
          name: "Malgun Gothic",
          bold: !!opts?.bold,
          size: opts?.size ?? 10,
          color: { argb: opts?.color ?? COLOR.text },
        };
        cell.alignment = {
          vertical: opts?.middle === false ? "top" : "middle",
          horizontal: opts?.center ? "center" : "left",
          wrapText: true,
        };
        cell.fill = { type: "pattern", pattern: "solid", fgColor: { argb: opts?.bg ?? COLOR.white } };
        cell.border = {
          top: { style: "thin", color: { argb: COLOR.border } },
          left: { style: "thin", color: { argb: COLOR.border } },
          bottom: { style: "thin", color: { argb: COLOR.border } },
          right: { style: "thin", color: { argb: COLOR.border } },
        };
      };

      const applyRangeBorder = (
        ws: ExcelJS.Worksheet,
        r1: number,
        c1: number,
        r2: number,
        c2: number
      ) => {
        for (let r = r1; r <= r2; r++) {
          for (let c = c1; c <= c2; c++) {
            const cell = ws.getCell(r, c);
            cell.border = {
              top: { style: "thin", color: { argb: COLOR.border } },
              left: { style: "thin", color: { argb: COLOR.border } },
              bottom: { style: "thin", color: { argb: COLOR.border } },
              right: { style: "thin", color: { argb: COLOR.border } },
            };
          }
        }
      };

      const applyMergedBorder = (
        ws: ExcelJS.Worksheet,
        startRow: number,
        endRow: number,
        col: number
      ) => {
        for (let r = startRow; r <= endRow; r++) {
          const cell = ws.getCell(r, col);
          cell.border = {
            top: { style: "thin", color: { argb: COLOR.border } },
            left: { style: "thin", color: { argb: COLOR.border } },
            bottom: { style: "thin", color: { argb: COLOR.border } },
            right: { style: "thin", color: { argb: COLOR.border } },
          };
        }
      };

      const wrapLongTextForExcel = (value: unknown, colWidth: number) => {
        const raw = String(value ?? "");
        if (!raw) return "";
        const normalized = raw.replace(/\r\n/g, "\n");
        const limit = Math.max(10, Math.floor((colWidth - 1) * 1.5));
        const wrappedLines: string[] = [];

        for (const line of normalized.split("\n")) {
          if (!line) {
            wrappedLines.push("");
            continue;
          }
          let chunk = "";
          let units = 0;
          for (const ch of Array.from(line)) {
            const u = /[\u0000-\u007f]/.test(ch) ? 1 : 2;
            if (units + u > limit) {
              wrappedLines.push(chunk);
              chunk = ch;
              units = u;
            } else {
              chunk += ch;
              units += u;
            }
          }
          wrappedLines.push(chunk);
        }
        return wrappedLines.join("\n");
      };

      const countWrappedLines = (value: string) => {
        if (!value) return 1;
        return value.split("\n").length;
      };

      const getRemediationDisplay = (code: string) => {
        const state = remStateByCode[code] ?? "idle";
        if (state === "success") return { label: "완료", bg: COLOR.goodBg, color: COLOR.goodText };
        if (state === "failed") return { label: "실패", bg: COLOR.weakBg, color: COLOR.weakText };
        if (state === "running") return { label: "진행중", bg: COLOR.runningBg, color: COLOR.runningText };
        return { label: "미이행", bg: COLOR.naBg, color: COLOR.naText };
      };

      const getConsultDisplay = (status: Status, actionable: boolean, code: string) => {
        const state = remStateByCode[code] ?? "idle";
        if (!actionable) return { label: "자동조치 비대상", bg: COLOR.naBg, color: COLOR.naText };
        if (status === "취약") {
          if (state === "success") return { label: "협의 완료", bg: COLOR.goodBg, color: COLOR.goodText };
          if (state === "running") return { label: "협의 진행중", bg: COLOR.runningBg, color: COLOR.runningText };
          if (state === "failed") return { label: "재협의 필요", bg: COLOR.weakBg, color: COLOR.weakText };
          return { label: "협의 필요", bg: COLOR.manualBg, color: COLOR.manualText };
        }
        if (status === "수동 확인 필요") return { label: "검토 필요", bg: COLOR.manualBg, color: COLOR.manualText };
        if (status === "양호") return { label: "협의 불필요", bg: COLOR.goodBg, color: COLOR.goodText };
        return { label: "판단 필요", bg: COLOR.naBg, color: COLOR.naText };
      };

      // =========================
      // (3) 헤더 + "대상정보" 블록 (A1~H5)
      // =========================
      worksheet.getRow(1).height = 28;
      worksheet.getRow(2).height = 8;
      worksheet.getRow(3).height = 22;
      worksheet.getRow(4).height = 22;
      worksheet.getRow(5).height = 30;
      worksheet.getRow(6).height = 8;
      worksheet.getRow(7).height = 22;
      worksheet.getRow(8).height = 8;

      worksheet.mergeCells("A1:H1");
      worksheet.getCell("A1").value = "자동화 보안 점검 결과 보고서";
      setCellStyle(worksheet.getCell("A1"), {
        bold: true,
        bg: COLOR.titleBg,
        color: COLOR.titleText,
        size: 14,
        center: true,
      });
      applyRangeBorder(worksheet, 1, 1, 1, 8);

      worksheet.mergeCells("A3:B3");
      worksheet.mergeCells("C3:D3");
      worksheet.mergeCells("E3:F3");
      worksheet.mergeCells("G3:H3");
      worksheet.mergeCells("A4:B4");
      worksheet.mergeCells("C4:D4");
      worksheet.mergeCells("E4:F4");
      worksheet.mergeCells("G4:H4");
      worksheet.mergeCells("A5:B5");
      worksheet.mergeCells("C5:D5");
      worksheet.mergeCells("E5:F5");
      worksheet.mergeCells("G5:H5");

      worksheet.getCell("A3").value = "점검 대상";
      worksheet.getCell("C3").value = host;
      worksheet.getCell("E3").value = "IP";
      worksheet.getCell("G3").value = currentServer?.ip ?? "-";

      const severityWeight: Record<Severity, number> = {
        critical: 5,
        high: 5,
        medium: 3,
        low: 1,
      };
      const totalRiskScore = sourceVulnerabilities.reduce(
        (acc, v) => acc + (severityWeight[v.severity] ?? 1),
        0
      );
      const detectedRiskScore = sourceVulnerabilities
        .filter((v) => v.status === "취약")
        .reduce((acc, v) => acc + (severityWeight[v.severity] ?? 1), 0);
      const securityScore = totalRiskScore > 0
        ? Math.max(0, Math.min(100, ((totalRiskScore - detectedRiskScore) / totalRiskScore) * 100))
        : 100;
      const securityLevel = securityScore >= 90 ? "높음" : securityScore >= 70 ? "보통" : "낮음";
      const securityLabel = `${securityLevel} (${securityScore.toFixed(1)}점)`;
      worksheet.getCell("A4").value = "이력 ID";
      worksheet.getCell("C4").value = historyId ?? "-";
      worksheet.getCell("E4").value = "생성 일시";
      worksheet.getCell("G4").value = scanDateTime;
      worksheet.getCell("A5").value = "운영체제";
      worksheet.getCell("C5").value = osType;
      worksheet.getCell("E5").value = "보안 수준";
      worksheet.getCell("G5").value = securityLabel;
      worksheet.getCell("G5").note = {
        texts: [
          { font: { bold: true, size: 9, name: "Malgun Gothic" }, text: "보안수준 계산기준\n" },
          { font: { size: 8, name: "Malgun Gothic" }, text: "점수=((전체위험-취약위험)/전체위험)×100\n" },
          { font: { size: 8, name: "Malgun Gothic" }, text: "전체(취약)위험: 전체(취약) 항목 가중치 합 (가중치: 높음5 / 보통3 / 낮음1)" },
        ],
        margins: {
          insetmode: "custom",
          inset: [0.08, 0.08, 0.12, 0.12],
        },
        editAs: "twoCells",
      };

      ["A3", "E3", "A4", "E4", "A5", "E5"].forEach((addr) => {
        setCellStyle(worksheet.getCell(addr), {
          bold: true,
          bg: COLOR.sectionBg,
          color: COLOR.titleText,
          center: true,
        });
      });

      ["C3", "G3", "C4", "G4", "C5", "G5"].forEach((addr) => {
        setCellStyle(worksheet.getCell(addr), {
          bold: true,
          bg: COLOR.labelBg,
          color: COLOR.mutedText,
        });
      });
      worksheet.getCell("G4").alignment = {
        vertical: "middle",
        horizontal: "left",
        wrapText: false,
      };
      applyRangeBorder(worksheet, 3, 1, 5, 8);

      // =========================
      // (4) 요약 블록 (A7~H8)
      // =========================
      const totalCountInView = filteredVulnerabilities.length;
      const vulnerableInView = filteredVulnerabilities.filter((v) => v.status === "취약").length;
      const goodInView = filteredVulnerabilities.filter((v) => v.status === "양호").length;
      const manualInView = filteredVulnerabilities.filter((v) => v.status === "수동 확인 필요").length;
      const naInView = filteredVulnerabilities.filter((v) => v.status === "점검 불가").length;

      worksheet.mergeCells("A7:B7");
      worksheet.mergeCells("C7:H7");

      worksheet.getCell("A7").value = "요약";
      worksheet.getCell("C7").value = `내보낸 항목: ${totalCountInView}  |  취약: ${vulnerableInView}  |  양호: ${goodInView}  |  수동 확인: ${manualInView}  |  점검 불가: ${naInView}`;

      setCellStyle(worksheet.getCell("A7"), {
        bold: true,
        bg: COLOR.sectionBg,
        color: COLOR.titleText,
        center: true,
      });
      setCellStyle(worksheet.getCell("C7"), {
        bold: true,
        bg: COLOR.metaBg,
        color: COLOR.text,
        center: false,
      });
      applyRangeBorder(worksheet, 7, 1, 7, 8);

      // =========================
      // (5) 테이블 헤더를 9행에 작성
      // =========================
      const tableHeaderRowIndex = 9;
      const headerRow = worksheet.getRow(tableHeaderRowIndex);
      headerRow.height = 24;

      const headers = ["점검 영역", "코드", "항목명", "기준 상태", "현재 상태", "결과", "조치 협의", "이행 점검"];
      headers.forEach((h, i) => {
        const cell = headerRow.getCell(i + 1);
        cell.value = h;
        setCellStyle(cell, {
          bold: true,
          bg: COLOR.titleBg,
          color: COLOR.titleText,
          center: true,
        });
      });
      worksheet.autoFilter = {
        from: { row: tableHeaderRowIndex, column: 1 },
        to: { row: tableHeaderRowIndex, column: 8 },
      };
      (worksheet.pageSetup as any).printTitlesRow = `${tableHeaderRowIndex}:${tableHeaderRowIndex}`;
      worksheet.headerFooter = {
        oddFooter: `&LAutoEver 보안점검&R생성 ${scanDateTime}  |  페이지 &P/&N`,
      };

      // =========================
      // (6) 결과 데이터를 10행부터 추가
      // =========================
      const startRow = 10;

      // 코드 순 정렬
      const sortedVulnerabilities = [...filteredVulnerabilities].sort((a, b) =>
        normalizeUCode(a.code).localeCompare(normalizeUCode(b.code))
      );

      let rowIdx = startRow;

      for (const vuln of sortedVulnerabilities) {
        const row = worksheet.getRow(rowIdx);
        const isAltRow = rowIdx % 2 === 0;
        const rowBg = isAltRow ? COLOR.white : COLOR.altRowBg;

        row.getCell(1).value = getAreaByUCode(vuln.code);
        row.getCell(2).value = normalizeUCode(vuln.code);
        const titleText = wrapLongTextForExcel(vuln.title, worksheet.getColumn(3).width ?? 26);
        const baselineText = wrapLongTextForExcel(getBaseline(vuln.code), worksheet.getColumn(4).width ?? 40);
        const currentText = wrapLongTextForExcel(vuln.currentState, worksheet.getColumn(5).width ?? 34);

        row.getCell(3).value = titleText;
        row.getCell(4).value = baselineText;
        row.getCell(5).value = currentText;
        row.getCell(6).value = vuln.status;
        const normCode = normalizeUCode(vuln.code);
        const consult = getConsultDisplay(vuln.status, ACTIONABLE_SET.has(normCode), normCode);
        const remediation = getRemediationDisplay(normCode);
        row.getCell(7).value = consult.label;
        row.getCell(8).value = remediation.label;
        for (let c = 1; c <= 8; c++) {
          const cell = row.getCell(c);
          setCellStyle(cell, {
            bg: rowBg,
            center: c === 2 || c === 6 || c === 7 || c === 8,
            middle: c !== 3 && c !== 4 && c !== 5,
          });
        }

        const titleLines = countWrappedLines(titleText);
        const baselineLines = countWrappedLines(baselineText);
        const currentLines = countWrappedLines(currentText);
        const requiredLines = Math.max(1, titleLines, baselineLines, currentLines);
        row.height = Math.max(48, requiredLines * 24 + 14);

        const statusCell = row.getCell(6);
        const codeCell = row.getCell(2);
        if (vuln.status === "양호") {
          setCellStyle(statusCell, {
            bold: true,
            bg: COLOR.goodBg,
            color: COLOR.goodText,
            center: true,
          });
          setCellStyle(codeCell, {
            bold: true,
            bg: rowBg,
            color: COLOR.goodText,
            center: true,
          });
        } else if (vuln.status === "취약") {
          setCellStyle(statusCell, {
            bold: true,
            bg: COLOR.weakBg,
            color: COLOR.weakText,
            center: true,
          });
          setCellStyle(codeCell, {
            bold: true,
            bg: rowBg,
            color: COLOR.weakText,
            center: true,
          });
        } else if (vuln.status === "수동 확인 필요") {
          setCellStyle(statusCell, {
            bold: true,
            bg: COLOR.manualBg,
            color: COLOR.manualText,
            center: true,
          });
          setCellStyle(codeCell, {
            bold: true,
            bg: rowBg,
            color: COLOR.manualText,
            center: true,
          });
        } else {
          setCellStyle(statusCell, {
            bold: true,
            bg: COLOR.naBg,
            color: COLOR.naText,
            center: true,
          });
          setCellStyle(codeCell, {
            bold: true,
            bg: rowBg,
            color: COLOR.naText,
            center: true,
          });
        }
        setCellStyle(row.getCell(7), {
          bold: true,
          bg: consult.bg,
          color: consult.color,
          center: true,
        });
        setCellStyle(row.getCell(8), {
          bold: true,
          bg: remediation.bg,
          color: remediation.color,
          center: true,
        });

        if (row.commit) row.commit();
        rowIdx++;
      }

      // =========================
      // (7) 점검영역 병합
      // =========================
      const CATEGORY_COL = 1;
      const firstDataRow = startRow;

      if (rowIdx > firstDataRow) {
        let mergeStartRow = firstDataRow;
        let prevValue = worksheet.getCell(mergeStartRow, CATEGORY_COL).value;

        for (let r = firstDataRow + 1; r < rowIdx; r++) {
          const curValue = worksheet.getCell(r, CATEGORY_COL).value;

          if (curValue !== prevValue) {
            if (r - 1 > mergeStartRow) {
              worksheet.mergeCells(mergeStartRow, CATEGORY_COL, r - 1, CATEGORY_COL);
              applyMergedBorder(worksheet, mergeStartRow, r - 1, CATEGORY_COL);
            }
            mergeStartRow = r;
            prevValue = curValue;
          }
        }

        if (rowIdx - 1 > mergeStartRow) {
          worksheet.mergeCells(mergeStartRow, CATEGORY_COL, rowIdx - 1, CATEGORY_COL);
          applyMergedBorder(worksheet, mergeStartRow, rowIdx - 1, CATEGORY_COL);
        }

        for (let r = firstDataRow; r < rowIdx; r++) {
          const cell = worksheet.getCell(r, CATEGORY_COL);
          cell.alignment = { vertical: "middle", horizontal: "center", wrapText: true };
          cell.font = { name: "Malgun Gothic", bold: true, size: 10, color: { argb: COLOR.text } };
        }
      }
      (worksheet.pageSetup as any).printArea = `A1:H${Math.max(tableHeaderRowIndex, rowIdx - 1)}`;

      // =========================
      // (8) 취약 항목 전용 시트
      // =========================
      const vulnerableWorksheet = workbook.addWorksheet("취약항목", {
        views: [{ state: "frozen", ySplit: 6 }],
      });
      vulnerableWorksheet.columns = worksheet.columns;
      vulnerableWorksheet.pageSetup = {
        paperSize: 9,
        orientation: "landscape",
        fitToPage: true,
        fitToWidth: 1,
        fitToHeight: 0,
        margins: {
          left: 0.3,
          right: 0.3,
          top: 0.5,
          bottom: 0.5,
          header: 0.2,
          footer: 0.2,
        },
      };

      vulnerableWorksheet.getRow(1).height = 28;
      vulnerableWorksheet.getRow(2).height = 8;
      vulnerableWorksheet.getRow(3).height = 22;
      vulnerableWorksheet.getRow(4).height = 22;
      vulnerableWorksheet.getRow(5).height = 8;

      vulnerableWorksheet.mergeCells("A1:H1");
      vulnerableWorksheet.getCell("A1").value = "자동화 보안 점검 결과 보고서 (취약 항목)";
      setCellStyle(vulnerableWorksheet.getCell("A1"), {
        bold: true,
        bg: COLOR.titleBg,
        color: COLOR.titleText,
        size: 14,
        center: true,
      });
      applyRangeBorder(vulnerableWorksheet, 1, 1, 1, 8);

      vulnerableWorksheet.mergeCells("A3:B3");
      vulnerableWorksheet.mergeCells("C3:D3");
      vulnerableWorksheet.mergeCells("E3:F3");
      vulnerableWorksheet.mergeCells("G3:H3");
      vulnerableWorksheet.mergeCells("A4:B4");
      vulnerableWorksheet.mergeCells("C4:D4");
      vulnerableWorksheet.mergeCells("E4:F4");
      vulnerableWorksheet.mergeCells("G4:H4");
      vulnerableWorksheet.getCell("A3").value = "점검 대상";
      vulnerableWorksheet.getCell("C3").value = host;
      vulnerableWorksheet.getCell("E3").value = "이력 ID";
      vulnerableWorksheet.getCell("G3").value = historyId ?? "-";
      vulnerableWorksheet.getCell("A4").value = "생성 일시";
      vulnerableWorksheet.getCell("C4").value = scanDateTime;
      vulnerableWorksheet.getCell("E4").value = "취약 항목 수";
      const vulnerableOnly = sortedVulnerabilities.filter((v) => v.status === "취약");
      vulnerableWorksheet.getCell("G4").value = String(vulnerableOnly.length);

      ["A3", "E3", "A4", "E4"].forEach((addr) => {
        setCellStyle(vulnerableWorksheet.getCell(addr), {
          bold: true,
          bg: COLOR.sectionBg,
          color: COLOR.titleText,
          center: true,
        });
      });
      ["C3", "G3", "C4", "G4"].forEach((addr) => {
        setCellStyle(vulnerableWorksheet.getCell(addr), {
          bold: true,
          bg: COLOR.labelBg,
          color: COLOR.mutedText,
        });
      });
      vulnerableWorksheet.getCell("C4").alignment = {
        vertical: "middle",
        horizontal: "left",
        wrapText: false,
      };
      applyRangeBorder(vulnerableWorksheet, 3, 1, 4, 8);

      const vulnerableHeaderRowIndex = 6;
      const vulnerableHeaderRow = vulnerableWorksheet.getRow(vulnerableHeaderRowIndex);
      vulnerableHeaderRow.height = 24;
      const vulnerableHeaders = ["점검 영역", "코드", "항목명", "기준 상태", "현재 상태", "결과", "조치 협의", "이행 점검"];
      vulnerableHeaders.forEach((h, i) => {
        const cell = vulnerableHeaderRow.getCell(i + 1);
        cell.value = h;
        setCellStyle(cell, {
          bold: true,
          bg: COLOR.titleBg,
          color: COLOR.titleText,
          center: true,
        });
      });
      vulnerableWorksheet.autoFilter = {
        from: { row: vulnerableHeaderRowIndex, column: 1 },
        to: { row: vulnerableHeaderRowIndex, column: 8 },
      };
      (vulnerableWorksheet.pageSetup as any).printTitlesRow = `${vulnerableHeaderRowIndex}:${vulnerableHeaderRowIndex}`;
      vulnerableWorksheet.headerFooter = {
        oddFooter: `&LAutoEver 취약항목&R생성 ${scanDateTime}  |  페이지 &P/&N`,
      };

      let vulnerableRowIdx = vulnerableHeaderRowIndex + 1;
      for (const vuln of vulnerableOnly) {
        const row = vulnerableWorksheet.getRow(vulnerableRowIdx);
        const isAltRow = vulnerableRowIdx % 2 === 0;
        const rowBg = isAltRow ? COLOR.white : COLOR.altRowBg;
        const normCode = normalizeUCode(vuln.code);
        const consult = getConsultDisplay(vuln.status, ACTIONABLE_SET.has(normCode), normCode);
        const remediation = getRemediationDisplay(normCode);
        const titleText = wrapLongTextForExcel(vuln.title, vulnerableWorksheet.getColumn(3).width ?? 26);
        const baselineText = wrapLongTextForExcel(getBaseline(vuln.code), vulnerableWorksheet.getColumn(4).width ?? 40);
        const currentText = wrapLongTextForExcel(vuln.currentState, vulnerableWorksheet.getColumn(5).width ?? 34);

        row.getCell(1).value = getAreaByUCode(vuln.code);
        row.getCell(2).value = normCode;
        row.getCell(3).value = titleText;
        row.getCell(4).value = baselineText;
        row.getCell(5).value = currentText;
        row.getCell(6).value = vuln.status;
        row.getCell(7).value = consult.label;
        row.getCell(8).value = remediation.label;

        for (let c = 1; c <= 8; c++) {
          const cell = row.getCell(c);
          setCellStyle(cell, {
            bg: rowBg,
            center: c === 2 || c === 6 || c === 7 || c === 8,
            middle: c !== 3 && c !== 4 && c !== 5,
          });
        }
        const titleLines = countWrappedLines(titleText);
        const baselineLines = countWrappedLines(baselineText);
        const currentLines = countWrappedLines(currentText);
        const requiredLines = Math.max(1, titleLines, baselineLines, currentLines);
        row.height = Math.max(48, requiredLines * 24 + 14);

        setCellStyle(row.getCell(2), {
          bold: true,
          bg: rowBg,
          color: COLOR.weakText,
          center: true,
        });
        setCellStyle(row.getCell(6), {
          bold: true,
          bg: COLOR.weakBg,
          color: COLOR.weakText,
          center: true,
        });
        setCellStyle(row.getCell(7), {
          bold: true,
          bg: consult.bg,
          color: consult.color,
          center: true,
        });
        setCellStyle(row.getCell(8), {
          bold: true,
          bg: remediation.bg,
          color: remediation.color,
          center: true,
        });
        vulnerableRowIdx++;
      }

      const vulnerableFirstDataRow = vulnerableHeaderRowIndex + 1;
      if (vulnerableRowIdx > vulnerableFirstDataRow) {
        let mergeStartRow = vulnerableFirstDataRow;
        let prevValue = vulnerableWorksheet.getCell(mergeStartRow, CATEGORY_COL).value;
        for (let r = vulnerableFirstDataRow + 1; r < vulnerableRowIdx; r++) {
          const curValue = vulnerableWorksheet.getCell(r, CATEGORY_COL).value;
          if (curValue !== prevValue) {
            if (r - 1 > mergeStartRow) {
              vulnerableWorksheet.mergeCells(mergeStartRow, CATEGORY_COL, r - 1, CATEGORY_COL);
              applyMergedBorder(vulnerableWorksheet, mergeStartRow, r - 1, CATEGORY_COL);
            }
            mergeStartRow = r;
            prevValue = curValue;
          }
        }
        if (vulnerableRowIdx - 1 > mergeStartRow) {
          vulnerableWorksheet.mergeCells(mergeStartRow, CATEGORY_COL, vulnerableRowIdx - 1, CATEGORY_COL);
          applyMergedBorder(vulnerableWorksheet, mergeStartRow, vulnerableRowIdx - 1, CATEGORY_COL);
        }
        for (let r = vulnerableFirstDataRow; r < vulnerableRowIdx; r++) {
          const cell = vulnerableWorksheet.getCell(r, CATEGORY_COL);
          cell.alignment = { vertical: "middle", horizontal: "center", wrapText: true };
          cell.font = { name: "Malgun Gothic", bold: true, size: 10, color: { argb: COLOR.text } };
        }
      } else {
        vulnerableWorksheet.mergeCells(vulnerableHeaderRowIndex + 1, 1, vulnerableHeaderRowIndex + 1, 8);
        const emptyCell = vulnerableWorksheet.getCell(vulnerableHeaderRowIndex + 1, 1);
        emptyCell.value = "해당 항목 없음";
        setCellStyle(emptyCell, {
          bold: true,
          bg: COLOR.labelBg,
          color: COLOR.mutedText,
          center: true,
        });
        vulnerableWorksheet.getRow(vulnerableHeaderRowIndex + 1).height = 26;
        applyRangeBorder(vulnerableWorksheet, vulnerableHeaderRowIndex + 1, 1, vulnerableHeaderRowIndex + 1, 8);
        vulnerableRowIdx = vulnerableHeaderRowIndex + 2;
      }
      (vulnerableWorksheet.pageSetup as any).printArea = `A1:H${Math.max(vulnerableHeaderRowIndex, vulnerableRowIdx - 1)}`;

      // =========================
      // (9) 수동 확인 전용 시트
      // =========================
      const manualWorksheet = workbook.addWorksheet("수동확인", {
        views: [{ state: "frozen", ySplit: 6 }],
      });
      manualWorksheet.columns = worksheet.columns;
      manualWorksheet.pageSetup = {
        paperSize: 9,
        orientation: "landscape",
        fitToPage: true,
        fitToWidth: 1,
        fitToHeight: 0,
        margins: {
          left: 0.3,
          right: 0.3,
          top: 0.5,
          bottom: 0.5,
          header: 0.2,
          footer: 0.2,
        },
      };

      manualWorksheet.getRow(1).height = 28;
      manualWorksheet.getRow(2).height = 8;
      manualWorksheet.getRow(3).height = 22;
      manualWorksheet.getRow(4).height = 22;
      manualWorksheet.getRow(5).height = 8;

      manualWorksheet.mergeCells("A1:H1");
      manualWorksheet.getCell("A1").value = "자동화 보안 점검 결과 보고서 (수동 확인 항목)";
      setCellStyle(manualWorksheet.getCell("A1"), {
        bold: true,
        bg: COLOR.titleBg,
        color: COLOR.titleText,
        size: 14,
        center: true,
      });
      applyRangeBorder(manualWorksheet, 1, 1, 1, 8);

      manualWorksheet.mergeCells("A3:B3");
      manualWorksheet.mergeCells("C3:D3");
      manualWorksheet.mergeCells("E3:F3");
      manualWorksheet.mergeCells("G3:H3");
      manualWorksheet.mergeCells("A4:B4");
      manualWorksheet.mergeCells("C4:D4");
      manualWorksheet.mergeCells("E4:F4");
      manualWorksheet.mergeCells("G4:H4");
      manualWorksheet.getCell("A3").value = "점검 대상";
      manualWorksheet.getCell("C3").value = host;
      manualWorksheet.getCell("E3").value = "이력 ID";
      manualWorksheet.getCell("G3").value = historyId ?? "-";
      manualWorksheet.getCell("A4").value = "생성 일시";
      manualWorksheet.getCell("C4").value = scanDateTime;
      manualWorksheet.getCell("E4").value = "수동 확인 수";
      const manualOnly = sortedVulnerabilities.filter((v) => v.status === "수동 확인 필요");
      manualWorksheet.getCell("G4").value = String(manualOnly.length);

      ["A3", "E3", "A4", "E4"].forEach((addr) => {
        setCellStyle(manualWorksheet.getCell(addr), {
          bold: true,
          bg: COLOR.sectionBg,
          color: COLOR.titleText,
          center: true,
        });
      });
      ["C3", "G3", "C4", "G4"].forEach((addr) => {
        setCellStyle(manualWorksheet.getCell(addr), {
          bold: true,
          bg: COLOR.labelBg,
          color: COLOR.mutedText,
        });
      });
      manualWorksheet.getCell("C4").alignment = {
        vertical: "middle",
        horizontal: "left",
        wrapText: false,
      };
      applyRangeBorder(manualWorksheet, 3, 1, 4, 8);

      const manualHeaderRowIndex = 6;
      const manualHeaderRow = manualWorksheet.getRow(manualHeaderRowIndex);
      manualHeaderRow.height = 24;
      const manualHeaders = ["점검 영역", "코드", "항목명", "기준 상태", "현재 상태", "결과", "조치 협의", "이행 점검"];
      manualHeaders.forEach((h, i) => {
        const cell = manualHeaderRow.getCell(i + 1);
        cell.value = h;
        setCellStyle(cell, {
          bold: true,
          bg: COLOR.titleBg,
          color: COLOR.titleText,
          center: true,
        });
      });
      manualWorksheet.autoFilter = {
        from: { row: manualHeaderRowIndex, column: 1 },
        to: { row: manualHeaderRowIndex, column: 8 },
      };
      (manualWorksheet.pageSetup as any).printTitlesRow = `${manualHeaderRowIndex}:${manualHeaderRowIndex}`;
      manualWorksheet.headerFooter = {
        oddFooter: `&LAutoEver 수동확인&R생성 ${scanDateTime}  |  페이지 &P/&N`,
      };

      let manualRowIdx = manualHeaderRowIndex + 1;
      for (const vuln of manualOnly) {
        const row = manualWorksheet.getRow(manualRowIdx);
        const isAltRow = manualRowIdx % 2 === 0;
        const rowBg = isAltRow ? COLOR.white : COLOR.altRowBg;
        const normCode = normalizeUCode(vuln.code);
        const consult = getConsultDisplay(vuln.status, ACTIONABLE_SET.has(normCode), normCode);
        const remediation = getRemediationDisplay(normCode);
        const titleText = wrapLongTextForExcel(vuln.title, manualWorksheet.getColumn(3).width ?? 26);
        const baselineText = wrapLongTextForExcel(getBaseline(vuln.code), manualWorksheet.getColumn(4).width ?? 40);
        const currentText = wrapLongTextForExcel(vuln.currentState, manualWorksheet.getColumn(5).width ?? 34);

        row.getCell(1).value = getAreaByUCode(vuln.code);
        row.getCell(2).value = normCode;
        row.getCell(3).value = titleText;
        row.getCell(4).value = baselineText;
        row.getCell(5).value = currentText;
        row.getCell(6).value = vuln.status;
        row.getCell(7).value = consult.label;
        row.getCell(8).value = remediation.label;

        for (let c = 1; c <= 8; c++) {
          const cell = row.getCell(c);
          setCellStyle(cell, {
            bg: rowBg,
            center: c === 2 || c === 6 || c === 7 || c === 8,
            middle: c !== 3 && c !== 4 && c !== 5,
          });
        }
        const titleLines = countWrappedLines(titleText);
        const baselineLines = countWrappedLines(baselineText);
        const currentLines = countWrappedLines(currentText);
        const requiredLines = Math.max(1, titleLines, baselineLines, currentLines);
        row.height = Math.max(48, requiredLines * 24 + 14);

        setCellStyle(row.getCell(2), {
          bold: true,
          bg: rowBg,
          color: COLOR.manualText,
          center: true,
        });
        setCellStyle(row.getCell(6), {
          bold: true,
          bg: COLOR.manualBg,
          color: COLOR.manualText,
          center: true,
        });
        setCellStyle(row.getCell(7), {
          bold: true,
          bg: consult.bg,
          color: consult.color,
          center: true,
        });
        setCellStyle(row.getCell(8), {
          bold: true,
          bg: remediation.bg,
          color: remediation.color,
          center: true,
        });
        manualRowIdx++;
      }

      const manualFirstDataRow = manualHeaderRowIndex + 1;
      if (manualRowIdx > manualFirstDataRow) {
        let mergeStartRow = manualFirstDataRow;
        let prevValue = manualWorksheet.getCell(mergeStartRow, CATEGORY_COL).value;
        for (let r = manualFirstDataRow + 1; r < manualRowIdx; r++) {
          const curValue = manualWorksheet.getCell(r, CATEGORY_COL).value;
          if (curValue !== prevValue) {
            if (r - 1 > mergeStartRow) {
              manualWorksheet.mergeCells(mergeStartRow, CATEGORY_COL, r - 1, CATEGORY_COL);
              applyMergedBorder(manualWorksheet, mergeStartRow, r - 1, CATEGORY_COL);
            }
            mergeStartRow = r;
            prevValue = curValue;
          }
        }
        if (manualRowIdx - 1 > mergeStartRow) {
          manualWorksheet.mergeCells(mergeStartRow, CATEGORY_COL, manualRowIdx - 1, CATEGORY_COL);
          applyMergedBorder(manualWorksheet, mergeStartRow, manualRowIdx - 1, CATEGORY_COL);
        }
        for (let r = manualFirstDataRow; r < manualRowIdx; r++) {
          const cell = manualWorksheet.getCell(r, CATEGORY_COL);
          cell.alignment = { vertical: "middle", horizontal: "center", wrapText: true };
          cell.font = { name: "Malgun Gothic", bold: true, size: 10, color: { argb: COLOR.text } };
        }
      } else {
        manualWorksheet.mergeCells(manualHeaderRowIndex + 1, 1, manualHeaderRowIndex + 1, 8);
        const emptyCell = manualWorksheet.getCell(manualHeaderRowIndex + 1, 1);
        emptyCell.value = "해당 항목 없음";
        setCellStyle(emptyCell, {
          bold: true,
          bg: COLOR.labelBg,
          color: COLOR.mutedText,
          center: true,
        });
        manualWorksheet.getRow(manualHeaderRowIndex + 1).height = 26;
        applyRangeBorder(manualWorksheet, manualHeaderRowIndex + 1, 1, manualHeaderRowIndex + 1, 8);
        manualRowIdx = manualHeaderRowIndex + 2;
      }
      (manualWorksheet.pageSetup as any).printArea = `A1:H${Math.max(manualHeaderRowIndex, manualRowIdx - 1)}`;

      // =========================
      // (10) 다운로드
      // =========================
      const buffer = await workbook.xlsx.writeBuffer();
      
      const blob = new Blob([buffer], {
        type: "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
      });

      const url = URL.createObjectURL(blob);
      const link = document.createElement("a");
      link.href = url;
      const serverForName = (historyDisplayName || historyServerName || resolveServerName() || "server")
        .replace(/[^\w\-가-힣]/g, "_");
      const historyForName = (historyId || "no_history").replace(/[^\w\-]/g, "_");
      link.download = `보안점검결과_${serverForName}_${historyForName}_${tsCompact}_TZ(KST).xlsx`;
      document.body.appendChild(link);
      link.click();

      // 정리
      setTimeout(() => {
        document.body.removeChild(link);
        URL.revokeObjectURL(url);
      }, 100);
      toast.success("XLSX 다운로드를 시작했습니다.");
    } catch (error) {
      if (error instanceof Error) {
        toast.error("XLSX 다운로드 실패", { description: error.message });
      } else {
        toast.error("다운로드 중 알 수 없는 오류가 발생했습니다.");
      }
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
            onLogout={handleLogout}
          />
        </div>

        {/* Main Content */}
        <div className="flex-1 grid grid-cols-1 lg:grid-cols-12 gap-3 min-h-0">
          {/* Left Column */}
          <div className="col-span-12 lg:col-span-4 flex flex-col gap-3 min-h-0">
            {/* Stats Grid */}
            <div className="grid grid-cols-2 gap-2 shrink-0">
              <div className={`border ${borderColor} ${cardBg} ${panelShadow} p-3`}>
                <div className={`text-xs ${textSecondary} mb-1`}>// 전체</div>
                <div className={`text-2xl ${textPrimary}`}>{showSkeleton ? <Skeleton className="h-8 w-16" /> : totalVulnerabilities}</div>
                <div className={`text-xs ${textSecondary}`}>검사 항목</div>
              </div>

              <div className={`border ${borderColor} ${cardBg} ${panelShadow} p-3 border-l-2 border-l-green-400/80`}>
                <div className={`text-xs ${textSecondary} mb-1`}>// 양호</div>
                <div className="text-2xl text-green-500">{showSkeleton ? <Skeleton className="h-8 w-16" /> : goodCount}</div>
                <div className={`text-xs ${textSecondary}`}>정상</div>
              </div>

              <div className={`border border-red-800/70 ${isDarkMode ? "bg-red-950/25" : "bg-red-50"} ${panelShadow} p-3 border-l-4 border-l-red-500`}>
                <div className={`text-xs ${textSecondary} mb-1`}>// 취약</div>
                <div className="text-2xl text-red-500">{showSkeleton ? <Skeleton className="h-8 w-16" /> : vulnerableCount}</div>
                <div className={`text-xs ${textSecondary}`}>보안 위험</div>
              </div>

              <div className={`border border-yellow-700/70 ${cardBg} ${panelShadow} p-3 border-l-2 border-l-yellow-500`}>
                <div className="text-xs text-yellow-500 mb-1">// 수동 확인</div>
                <div className="text-2xl text-yellow-500">{showSkeleton ? <Skeleton className="h-8 w-16" /> : manualCheckCount}</div>
                <div className="text-xs text-yellow-500/70">검토 필요</div>
              </div>
            </div>

            {/* Status Distribution Chart */}
            <div className={`border ${borderColor} ${cardBg} ${panelShadow} p-3 flex flex-col flex-1 min-h-0`}>
              <div className={`text-xs ${textSecondary} mb-2 flex items-center gap-2 shrink-0`}>
                <Database className="size-3" />
                <span>상태별 분포</span>
              </div>
              <div className="flex-1 min-h-0">
                {showSkeleton ? (
                  <div className="h-full flex items-center justify-center">
                    <Skeleton className="h-40 w-40 rounded-full" />
                  </div>
                ) : (
                <ResponsiveContainer width="100%" height="100%">
                  <PieChart>
                    <Pie
                      data={statusData}
                      cx="50%"
                      cy="46%"
                      labelLine={false}
                      label={false}
                      outerRadius="74%"
                      fill="#8884d8"
                      dataKey="value"
                      stroke={isDarkMode ? "#18181b" : "#ffffff"}
                      strokeWidth={2}
                    >
                      {statusData.map((entry, index) => (
                        <Cell key={`cell-${index}`} fill={entry.color} />
                      ))}
                    </Pie>
                    <Tooltip
                      cursor={false}
                      contentStyle={{
                        backgroundColor: isDarkMode ? '#09090b' : '#ffffff',
                        border: `1px solid ${isDarkMode ? '#27272a' : '#e5e7eb'}`,
                        borderRadius: '8px',
                        boxShadow: isDarkMode ? '0 8px 24px rgba(0,0,0,0.45)' : '0 8px 24px rgba(15,23,42,0.12)',
                        fontFamily: 'monospace',
                        fontSize: '12px',
                        color: isDarkMode ? '#e5e7eb' : '#111827'
                      }}
                      itemStyle={{ color: isDarkMode ? '#e5e7eb' : '#111827' }}
                      labelStyle={{ color: isDarkMode ? '#f3f4f6' : '#0f172a', fontWeight: 600 }}
                    />
                  </PieChart>
                </ResponsiveContainer>
                )}
              </div>
              <div className="mt-2 shrink-0 grid grid-cols-2 gap-x-2 gap-y-1 text-[11px]">
                {statusData
                  .filter((item) => item.value > 0)
                  .map((item) => (
                    <div key={item.name} className={`flex items-center gap-1.5 ${textSecondary}`}>
                      <span className="inline-block size-2 rounded-full" style={{ backgroundColor: item.color }} />
                      <span>{item.name}</span>
                      <span className={textPrimary}>{item.value}</span>
                    </div>
                  ))}
              </div>
            </div>
          </div>

          {/* Right Column - Table and Chatbot */}
          <div className="col-span-12 lg:col-span-8 flex flex-col gap-3 min-h-0">
            {/* Table */}
            <div className={`border ${borderColor} ${cardBg} ${panelShadow} flex flex-col flex-1 min-h-0`}>
              <div className={`p-3 border-b ${borderColor} shrink-0`}>
                <div className="flex items-center justify-between mb-3">
                  <div className={`text-xs ${textSecondary} flex items-center gap-2`}>
                    <Shield className="size-3" />
                    <span>상세 검사 결과</span>
                    <span className={dividerTone}>({filteredVulnerabilities.length}개 항목)</span>
                  </div>
	                  <div className="flex items-center gap-2">
	                    <button
	                      type="button"
	                      onClick={handleToggleExecutionMode}
	                      className={`px-3 py-1 rounded border text-xs transition-colors ${executionModeAccentClass}`}
	                    >
	                      {executionModeLabel(executionMode)}
	                    </button>
	                    <button
	                      onClick={() => setIsRemediationOpen(true)}
	                      disabled={!historyId || remediationItems.length === 0}
	                      className={`px-3 py-1 rounded border flex items-center gap-1 text-xs transition-colors disabled:opacity-50 ${executionModeAccentClass}`}
	                    >
	                      조치하기
	                    </button>
                    <button
                      onClick={downloadXLSX}
                      className={`px-3 py-1 rounded border flex items-center gap-1 text-xs transition-colors ${
                        isDarkMode
                          ? "border-cyan-800/60 bg-cyan-500/10 text-cyan-300 hover:bg-cyan-500/20"
                          : "border-cyan-300 bg-cyan-50 text-cyan-700 hover:bg-cyan-100"
                      }`}
                    >
                      <Download className="size-3" />
                      XLSX 다운로드
                    </button>
                  </div>
                </div>
                <div className={`text-[11px] ${textSecondary} mb-2`}>
                  대상: <span className={textPrimary}>{historyDisplayName || historyServerName || resolveServerName()}</span>
                  <span className={dividerTone}> | </span>
                  이력: <span className={textPrimary}>{historyId || "-"}</span>
                </div>

                <div className={`mb-3 rounded border ${borderColor} ${isDarkMode ? "bg-zinc-950/40" : "bg-slate-50"} p-2`}>
                  <div className="flex items-center justify-between gap-2">
                    <div className={`text-[11px] ${textSecondary}`}>최근 조치 세션</div>
                    {recentActionLoading ? <Loader2 className="size-3 animate-spin" /> : null}
                  </div>

                  {recentAction ? (
                    <>
                      <div className="mt-1 flex flex-wrap items-center gap-2 text-[11px]">
                        <span className={`inline-flex items-center rounded-full border px-2 py-0.5 ${getActionSessionStatusClass(recentAction.status, isDarkMode)}`}>
                          {getActionSessionStatusLabel(recentAction.status)}
                        </span>
                        <span className={textSecondary}>ID</span>
                        <span className={`${textPrimary} font-mono`}>{recentAction.historyId}</span>
                        <span className={dividerTone}>|</span>
                        <span className={textSecondary}>완료</span>
                        <span className={textPrimary}>
                          {recentAction.completedCount}/{recentAction.targetCount}
                        </span>
                        <span className={dividerTone}>|</span>
                        <span className="text-green-500">성공 {recentAction.successCount}</span>
                        <span className="text-red-500">실패 {recentAction.failedCount}</span>
                        <span className="text-yellow-500">롤백 {recentAction.rollbackCount}</span>
                      </div>
                      {recentAction.rollbackReason ? (
                        <div className={`mt-1 text-[11px] ${isDarkMode ? "text-yellow-300" : "text-amber-700"}`}>
                          {recentAction.rollbackReason}
                        </div>
                      ) : null}
                      <div className="mt-2 flex flex-wrap items-center gap-2">
                        <button
                          type="button"
                          onClick={handleOpenRecentActionResult}
                          disabled={recentActionDetailLoading}
                          className={`px-2 py-1 rounded border text-xs transition-colors ${borderColor} ${cardBg} ${hoverBg} ${textPrimary} disabled:opacity-50`}
                        >
                          {recentActionDetailLoading ? "조회 중..." : "결과 보기"}
                        </button>
	                        <button
	                          type="button"
	                          onClick={handleRunRecentRecheck}
	                          disabled={recentRecheckRunning || recentAction.requestedCodes.length === 0}
	                          className={`px-2 py-1 rounded border text-xs transition-colors disabled:opacity-50 ${executionModeAccentClass}`}
	                        >
	                          {recentRecheckRunning ? "재점검 실행 중..." : "부분 재점검"}
	                        </button>
                        <button
                          type="button"
                          onClick={() => setRollbackConfirmOpen(true)}
                          disabled={rollbackRunning || !recentAction.rollbackReady}
                          title={!recentAction.rollbackReady ? (recentAction.rollbackReason || "롤백 불가") : undefined}
                          className={`px-2 py-1 rounded border text-xs transition-colors border-red-900/50 bg-red-500/10 text-red-400 disabled:opacity-50`}
                        >
                          {rollbackRunning ? "롤백 실행 중..." : "롤백 실행"}
                        </button>
                      </div>
                    </>
                  ) : (
                    <div className={`mt-1 text-[11px] ${recentActionError ? "text-red-500" : textSecondary}`}>
                      {recentActionError ?? "최근 조치 세션이 없습니다."}
                    </div>
                  )}
                </div>

                {/* Search and Filters */}
                <div className="space-y-2">
                  <div className="relative">
                    <Search className={`absolute left-2 top-1/2 -translate-y-1/2 size-3 ${textSecondary}`} />
                    <Input
                      placeholder="검색..."
                      value={searchQuery}
                      onChange={(e) => setSearchQuery(e.target.value)}
                      className={`pl-7 h-7 text-xs font-mono ${cardBg} border ${borderColor}`}
                    />
                  </div>

	                  <div className="flex items-center justify-between gap-3 text-xs">
	                    <div className="flex items-center gap-2">
	                      <div className="flex items-center gap-1">
	                        <span className={`${textSecondary} whitespace-nowrap`}>카테고리</span>
	                        <select
	                          value={categoryFilter}
	                          onChange={(e) => setCategoryFilter(e.target.value)}
	                          className={`px-2 py-1 rounded border ${borderColor} ${cardBg} ${textPrimary}`}
	                        >
	                          {categories.map(cat => (
	                            <option key={cat} value={cat}>{cat === "전체" ? "전체 카테고리" : cat}</option>
	                          ))}
	                        </select>
	                      </div>

	                      <select
	                        value={statusFilter}
	                        onChange={(e) => setStatusFilter(e.target.value as Status | "전체")}
	                        className={`px-2 py-1 rounded border ${borderColor} ${cardBg} ${textPrimary}`}
	                      >
	                        {statuses.map(status => (
	                          <option key={status} value={status}>
	                            {status === "전체" ? "전체 상태" : status === "수동 확인 필요" ? "수동 확인" : status}
	                          </option>
	                        ))}
	                      </select>

	                      <select
	                        value={severityFilter}
	                        onChange={(e) => setSeverityFilter(e.target.value as SeverityFilter)}
	                        className={`px-2 py-1 rounded border ${borderColor} ${cardBg} ${textPrimary}`}
	                      >
	                        <option value="전체">전체 심각도</option>
	                        <option value="high">높음</option>
	                        <option value="medium">보통</option>
	                        <option value="low">낮음</option>
	                      </select>

                      {(categoryFilter !== "전체" || statusFilter !== "전체" || severityFilter !== "전체" || searchQuery) && (
                        <button
                          onClick={() => {
                            setCategoryFilter("전체");
                            setStatusFilter("전체");
                            setSeverityFilter("전체");
                            setSearchQuery("");
                          }}
                          className={`px-2 py-1 rounded border text-xs transition-colors flex items-center gap-1 ${
                            isDarkMode
                              ? "border-orange-900/50 bg-orange-500/10 text-orange-300 hover:bg-orange-500/20"
                              : "border-orange-300 bg-orange-50 text-orange-700 hover:bg-orange-100"
                          }`}
                        >
                          <X className="size-3" />
                          초기화
                        </button>
                      )}
                    </div>

                    <button
                      type="button"
                      onClick={() => setIsChatbotSheetOpen(true)}
                      className={`ml-auto inline-flex items-center gap-1 rounded border px-2 py-1 text-xs ${borderColor} ${cardBg} ${hoverBg} text-orange-500 transition-colors`}
                      aria-label="보안 AI 어시스턴트 열기"
                    >
                      <Bot className="size-3" />
                      AI 어시스턴트
                    </button>
                  </div>
                </div>
              </div>

              <div className="flex-1 overflow-auto min-h-0">
                <table className="w-full min-w-[940px] table-fixed text-xs">
                  <colgroup>
                    <col className="w-[88px]" />
                    <col />
                    <col className="w-[120px]" />
                    <col className="w-[128px]" />
                    <col className="w-[96px]" />
                    <col className="w-[140px]" />
                    <col className="w-[96px]" />
                  </colgroup>
                  <thead className={`sticky top-0 ${tableHeadBg}`}>
                    <tr className={`border-b ${borderColor} ${textSecondary}`}>
                      <th className="text-left py-2.5 px-3 font-normal whitespace-nowrap w-[92px]">코드</th>
                      <th className="text-left py-2.5 px-3 font-normal">검사항목</th>
                      <th className="text-left py-2.5 px-3 font-normal">카테고리</th>
                      <th className="text-left py-2.5 px-3 font-normal whitespace-nowrap w-[128px]">상태</th>
                      <th className="text-left py-2.5 px-3 font-normal whitespace-nowrap w-[96px]">심각도</th>
                      <th className="text-left py-2.5 px-3 font-normal whitespace-nowrap w-[140px]">날짜/시간</th>
                      <th className="text-left py-2.5 px-3 font-normal whitespace-nowrap w-[96px]"></th>
                    </tr>
                  </thead>
                  <tbody>
                    {showSkeleton && Array.from({ length: 8 }).map((_, i) => (
                      <tr key={`sk-${i}`} className={`border-b ${borderColor}`}>
                        {Array.from({ length: 7 }).map((__, j) => (
                          <td key={`sk-${i}-${j}`} className="py-3 px-4">
                            <Skeleton className="h-4 w-full" />
                          </td>
                        ))}
                      </tr>
                    ))}
                    {!showSkeleton && filteredVulnerabilities.map((vuln) => (
                      <tr key={vuln.id} className={`border-b ${borderColor} ${hoverBg} transition-colors`}>
                        {(() => {
                          const statusBadge = getStatusBadgeMeta(vuln.status, isDarkMode);
                          const StatusIcon = statusBadge.icon;
                          const { date, time } = splitDateTime(vuln.discoveredDate);
                          return (
                            <>
                        <td className="py-3 px-3 whitespace-nowrap">
                          <span className="text-orange-500">{vuln.code}</span>
                        </td>
                        <td className="py-3 px-3">
                          <div className={textPrimary}>{vuln.title}</div>
                          <div className={`text-xs ${textSecondary} truncate`} title={vuln.description}>{vuln.description}</div>
                        </td>
                        <td className={`py-3 px-3 ${textSecondary}`}>{vuln.category}</td>
                        <td className="py-3 px-3 whitespace-nowrap">
                          <span className={`inline-flex items-center gap-1 rounded-full border px-2 py-0.5 whitespace-nowrap ${statusBadge.className}`}>
                            <StatusIcon className="size-3" />
                            {getStatusLabel(vuln.status)}
                          </span>
                        </td>
                        <td className="py-3 px-3 whitespace-nowrap">
                          <span className={`${getSeverityColor(vuln.severity, isDarkMode)} inline-flex items-center gap-1 whitespace-nowrap`}>
                            ● {getSeverityLabel(vuln.severity)}
                          </span>
                        </td>
                        <td className={`py-3 px-3 ${textSecondary} whitespace-nowrap`}>
                          <div>{date}</div>
                          <div className={dividerTone}>{time}</div>
                        </td>
                        <td className="py-3 px-3 whitespace-nowrap">
                          <button
                            onClick={() => openDetail(vuln)}
                            className={`px-2 py-1 rounded border inline-flex items-center gap-1 whitespace-nowrap text-xs transition-colors ${
                              isDarkMode
                                ? "border-cyan-800/60 bg-cyan-500/10 text-cyan-300 hover:bg-cyan-500/20"
                                : "border-cyan-300 bg-cyan-50 text-cyan-700 hover:bg-cyan-100"
                            }`}
                          >
                            <Eye className="size-3" />
                            상세
                          </button>
                        </td>
                            </>
                          );
                        })()}
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
            </div>

          </div>
        </div>

        {/* Footer */}
        <div className={`border ${borderColor} ${cardBg} p-2 text-xs ${textSecondary} shrink-0`}>
          <div className="flex flex-wrap items-center justify-between gap-2">
            <div>
              <span className={textSecondary}>scanner@localhost</span>
              <span className={`${dividerTone} mx-2`}>|</span>
              <span>자동화 보안 스캔 보고서</span>
            </div>
            <div className="flex items-center gap-3">
              <span>v2.4.1</span>
              <span className={dividerTone}>|</span>
              <span className="text-green-500">● 실행중</span>
            </div>
          </div>
        </div>
      </div>

      <Sheet open={isChatbotSheetOpen} onOpenChange={setIsChatbotSheetOpen}>
        <SheetContent
          side="right"
          className={`w-[94vw] sm:max-w-md md:max-w-lg p-0 gap-0 ${cardBg} ${borderColor}`}
        >
          <div className="sr-only">
            <SheetTitle>보안 AI 어시스턴트</SheetTitle>
            <SheetDescription>보안 점검 결과 기반 질의응답 패널</SheetDescription>
          </div>
          <div className="h-full min-h-0 p-3">
            <SecurityChatbot isDarkMode={isDarkMode} vulnerabilities={sourceVulnerabilities} />
          </div>
        </SheetContent>
      </Sheet>

      {/* Detail Modal */}
      <Dialog
        open={selectedVuln !== null}
        onOpenChange={(open) => {
          if (!open) {
            setSelectedVuln(null);
            setDetailError(null);
          }
        }}
      >
        <DialogContent className={`max-w-2xl ${cardBg} ${borderColor} ${textPrimary} font-mono`}>
          {selectedVuln && (
            <>
              <DialogHeader>
                <DialogTitle className="flex items-center gap-2 text-base">
                  <span className="text-orange-500">{selectedVuln.code}</span>
                  <span>{selectedVuln.title}</span>
                </DialogTitle>
                <DialogDescription className="text-sm">
                  {selectedVuln.description}
                </DialogDescription>
              </DialogHeader>

              <div className="space-y-4 text-sm">
                {detailLoading && (
                  <div className={`text-xs ${textSecondary} flex items-center gap-2`}>
                    <Loader2 className="size-3 animate-spin" />
                    상세 데이터 불러오는 중...
                  </div>
                )}
                {detailError && (
                  <div className="text-xs text-red-500">
                    상세 API 조회 실패: {detailError}
                  </div>
                )}
                <div className="grid grid-cols-2 gap-4">
                  <div>
                    <div className={`text-xs ${textSecondary} mb-1`}>검사 코드</div>
                    <div className={`text-xs ${textPrimary}`}>{selectedVuln.code}</div>
                  </div>
                  <div>
                    <div className={`text-xs ${textSecondary} mb-1`}>카테고리</div>
                    <div className={`text-xs ${textPrimary}`}>{selectedVuln.category}</div>
                  </div>
                  <div>
                    <div className={`text-xs ${textSecondary} mb-1`}>상태</div>
                    <div className={`text-xs ${getStatusColor(selectedVuln.status, isDarkMode)}`}>
                      {getStatusLabel(selectedVuln.status)}
                    </div>
                  </div>
                  <div>
                    <div className={`text-xs ${textSecondary} mb-1`}>심각도</div>
                    <div className={`text-xs ${getSeverityColor(selectedVuln.severity, isDarkMode)}`}>
                      {getSeverityLabel(selectedVuln.severity)}
                    </div>
                  </div>
                  <div>
                    <div className={`text-xs ${textSecondary} mb-1`}>대상 서버</div>
                    <div className={`text-xs ${textPrimary}`}>{historyDisplayName || historyServerName || resolveServerName()}</div>
                  </div>
                  <div>
                    <div className={`text-xs ${textSecondary} mb-1`}>점검 이력</div>
                    <div className={`text-xs ${textPrimary}`}>{historyId || "-"}</div>
                  </div>
                </div>

                <div>
                  <div className={`text-xs ${textSecondary} mb-1`}>현재 상태</div>
                  <div className={`text-xs ${textPrimary} p-2 rounded border ${borderColor} ${cardBg} font-mono`}>
                    {selectedVuln.currentState}
                  </div>
                </div>

                <div>
                  <div className={`text-xs ${textSecondary} mb-1`}>권장 상태</div>
                  <div className={`text-xs text-green-500 p-2 rounded border ${borderColor} ${cardBg} font-mono`}>
                    {selectedVuln.recommendedState}
                  </div>
                </div>

                <div>
                  <div className={`text-xs ${textSecondary} mb-1`}>운영 의미</div>
                  <div className={`text-xs ${textPrimary} p-2 rounded border ${borderColor} ${cardBg}`}>
                    {selectedVuln.operationalMeaning}
                  </div>
                </div>

                <div className={`text-xs ${textSecondary}`}>
                  발견일: {selectedVuln.discoveredDate}
                </div>
              </div>
            </>
          )}
        </DialogContent>
      </Dialog>

      <RemediationModal
        open={isRemediationOpen}
        onOpenChange={setIsRemediationOpen}
        isDarkMode={isDarkMode}
        serverName={resolveServerName()}
        items={remediationItems}
        stateByCode={remStateByCode}
        errorByCode={remErrorByCode}
        bulkRunning={bulkRunning}
        onRemediateSelected={handleRemediateSelected}
        onOpenDetail={handleOpenDetailFromRemediation}
      />

      <AlertDialog
        open={postActionOpen}
        onOpenChange={(open) => {
          setPostActionOpen(open);
        }}
      >
        <AlertDialogContent className={`${cardBg} ${borderColor} ${textPrimary}`}>
          <AlertDialogHeader>
            <AlertDialogTitle>조치가 완료되었습니다.</AlertDialogTitle>
            <AlertDialogDescription>
              선택한 조치 항목만 재점검해서 현재 상태(취약 → 양호)를 확인하세요.
            </AlertDialogDescription>
          </AlertDialogHeader>

	          <div className="text-xs space-y-2">
	            <div>
	              <span className={executionMode === "availability" ? "text-emerald-400" : "text-cyan-400"}>재점검 대상 {postActionRecheckCodes.length}개</span>
	              {postActionRecheckCodes.length > 0 ? (
	                <div className="mt-1 break-all">{postActionRecheckCodes.join(", ")}</div>
	              ) : null}
	            </div>
            <div>
              <span className="text-green-500">완료 항목 {postActionDoneCodes.length}개</span>
              {postActionDoneCodes.length > 0 ? (
                <div className="mt-1 break-all">{postActionDoneCodes.join(", ")}</div>
              ) : null}
            </div>
            <div>
              <span className="text-red-500">실패 항목 {postActionFailedCodes.length}개</span>
              {postActionFailedCodes.length > 0 ? (
                <div className="mt-1 break-all">{postActionFailedCodes.join(", ")}</div>
              ) : null}
            </div>
            {recheckError ? <div className="text-red-500">{recheckError}</div> : null}
          </div>

          <AlertDialogFooter>
            <Button
              type="button"
              variant="outline"
              onClick={() => {
                setPostActionOpen(false);
              }}
              disabled={recheckRunning}
            >
              나중에
            </Button>
	            <Button type="button" onClick={handleRunRecheck} disabled={recheckRunning} className={executionModeAccentClass}>
	              {recheckRunning ? <Loader2 className="size-4 animate-spin" /> : null}
	              {recheckRunning ? "재점검 실행 중..." : "지금 재점검"}
	            </Button>
          </AlertDialogFooter>
        </AlertDialogContent>
      </AlertDialog>

      <Dialog open={recentActionDetailOpen} onOpenChange={setRecentActionDetailOpen}>
        <DialogContent className={`w-[92vw] max-w-5xl ${cardBg} ${borderColor} ${textPrimary}`}>
          <DialogHeader>
            <DialogTitle className="text-sm">최근 조치 세션 결과</DialogTitle>
            <DialogDescription className="text-xs">
              {recentActionDetail?.historyId ?? recentAction?.historyId ?? "-"}
            </DialogDescription>
          </DialogHeader>
          <div className="space-y-2 text-xs">
            <div className={`${textSecondary}`}>
              상태: <span className={textPrimary}>{getActionSessionStatusLabel(recentActionDetail?.status ?? "")}</span>
              <span className={dividerTone}> | </span>
              진행률: <span className={textPrimary}>{recentActionDetail?.progress.current ?? 0}/{recentActionDetail?.progress.total ?? 0}</span>
              <span className={dividerTone}> | </span>
              성공 <span className="text-green-500">{recentActionDetailSuccessCount}</span>
              <span className={dividerTone}> / </span>
              실패 <span className="text-red-500">{recentActionDetailFailedCount}</span>
              <span className={dividerTone}> / </span>
              롤백 <span className="text-yellow-500">{recentActionDetailRollbackCount}</span>
            </div>
            <div className={`max-h-[58vh] overflow-auto rounded border ${borderColor} ${isDarkMode ? "bg-zinc-950/40" : "bg-slate-50"}`}>
              <table className="w-full text-xs table-fixed">
                <thead className={`sticky top-0 ${tableHeadBg}`}>
                  <tr className={`border-b ${borderColor} ${textSecondary}`}>
                    <th className="py-2 px-2 text-left font-normal w-24 whitespace-nowrap">코드</th>
                    <th className="py-2 px-2 text-left font-normal w-28 whitespace-nowrap">상태</th>
                    <th className="py-2 px-2 text-left font-normal">상세</th>
                  </tr>
                </thead>
                <tbody>
                  {recentActionDetailResults.map((item, idx) => (
                    <tr key={`${item?.CHECK_CODE ?? "unknown"}-${idx}`} className={`border-b ${borderColor}`}>
                      <td className={`py-2 px-2 ${textPrimary} whitespace-nowrap`}>{item?.CHECK_CODE ?? "-"}</td>
                      <td className="py-2 px-2 whitespace-nowrap">
                        <span
                          className={
                            String(item?.ACTION_STATUS ?? "").trim() === "롤백완료"
                              ? "text-yellow-500"
                              : isActionSuccess(String(item?.ACTION_STATUS ?? ""))
                                ? "text-green-500"
                                : "text-red-500"
                          }
                        >
                          {item?.ACTION_STATUS ?? "-"}
                        </span>
                      </td>
                      <td className={`py-2 px-2 ${textSecondary} break-words`}>{item?.CURRENT_STATE ?? "-"}</td>
                    </tr>
                  ))}
                  {recentActionDetailResults.length === 0 ? (
                    <tr>
                      <td colSpan={3} className={`py-6 text-center ${textSecondary}`}>
                        결과 데이터가 없습니다.
                      </td>
                    </tr>
                  ) : null}
                </tbody>
              </table>
            </div>
          </div>
        </DialogContent>
      </Dialog>

      <AlertDialog open={rollbackConfirmOpen} onOpenChange={setRollbackConfirmOpen}>
        <AlertDialogContent className={`${cardBg} ${borderColor} ${textPrimary}`}>
          <AlertDialogHeader>
            <AlertDialogTitle>롤백을 실행하시겠습니까?</AlertDialogTitle>
            <AlertDialogDescription>
              최근 조치 세션을 대상으로 롤백을 요청합니다.
            </AlertDialogDescription>
          </AlertDialogHeader>
          <div className="text-xs space-y-1">
            <div>
              대상 서버: <span className={textPrimary}>{recentAction?.serverName ?? resolveServerName()}</span>
            </div>
            <div>
              조치 이력: <span className={`${textPrimary} font-mono`}>{recentAction?.historyId ?? "-"}</span>
            </div>
          </div>
          <AlertDialogFooter>
            <Button
              type="button"
              variant="outline"
              onClick={() => setRollbackConfirmOpen(false)}
              disabled={rollbackRunning}
            >
              취소
            </Button>
            <Button
              type="button"
              onClick={handleRunRollback}
              disabled={rollbackRunning || !recentAction || !recentAction.rollbackReady}
              className="bg-red-600 hover:bg-red-700 text-white"
            >
              {rollbackRunning ? <Loader2 className="size-4 animate-spin" /> : null}
              {rollbackRunning ? "롤백 요청 중..." : "롤백 실행"}
            </Button>
          </AlertDialogFooter>
        </AlertDialogContent>
      </AlertDialog>
    </div>
  );
}
