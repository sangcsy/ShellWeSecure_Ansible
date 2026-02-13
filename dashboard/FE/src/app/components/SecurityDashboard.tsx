import { Link, useNavigate, useParams } from "react-router-dom";
import { useState, useEffect } from "react";
import {
  Shield,
  Terminal,
  Activity,
  Database,
  Clock,
  Wifi,
  Moon,
  Sun,
  Search,
  X,
  Filter,
  Eye,
  Download,
  WifiOff,
  Send,
  Bot,
  Loader2
} from "lucide-react";
import { PieChart, Pie, Cell, BarChart, Bar, XAxis, YAxis, CartesianGrid, Tooltip, ResponsiveContainer } from "recharts";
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
import ExcelJS from "exceljs";

type Severity = "critical" | "high" | "medium" | "low";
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

type DashboardStatsShape = {
  history_id: string;
  total: number;
  critical: number;
  vulnerable: number;
  good: number;
};

type CategoryDistShape = {
  category: string;
  total: number;
  vulnerable: number;
  good: number;
};

type DashboardCacheEntry = {
  vulnerabilities: Vulnerability[];
  stats: DashboardStatsShape | null;
  categoryDist: CategoryDistShape[];
  historyServerName: string | null;
  historyDisplayName: string | null;
};

// 페이지 재진입 시 깜빡임을 줄이기 위한 in-memory 캐시
const dashboardCache = new Map<string, DashboardCacheEntry>();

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

const getSeverityLabel = (severity: Severity) => {
  switch (severity) {
    case "critical": return "긴급";
    case "high": return "높음";
    case "medium": return "보통";
    case "low": return "낮음";
  }
};

const getSeverityColor = (severity: Severity, isDark: boolean) => {
  if (isDark) {
    switch (severity) {
      case "critical": return "text-red-500";
      case "high": return "text-orange-500";
      case "medium": return "text-yellow-500";
      case "low": return "text-gray-500";
    }
  } else {
    switch (severity) {
      case "critical": return "text-red-600";
      case "high": return "text-orange-600";
      case "medium": return "text-yellow-600";
      case "low": return "text-gray-600";
    }
  }
};

const getStatusColor = (status: Status, isDark: boolean) => {
  if (isDark) {
    switch (status) {
      case "양호": return "text-green-500";
      case "취약": return "text-red-500";
      case "수동 확인 필요": return "text-yellow-500";
      case "점검 불가": return "text-gray-500";
    }
  } else {
    switch (status) {
      case "양호": return "text-green-600";
      case "취약": return "text-red-600";
      case "수동 확인 필요": return "text-yellow-600";
      case "점검 불가": return "text-gray-600";
    }
  }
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

  if (n >= 1 && n <= 13) return "계정관리";
  if (n >= 14 && n <= 33) return "파일 및 디렉토리 관리";
  if (n >= 34 && n <= 63) return "서비스 관리";
  if (n >= 64 && n <= 67) return "패치관리";

  return "기타";
};

export function SecurityDashboard() {
  const THEME_STORAGE_KEY = "ui_theme_mode";
  const navigate = useNavigate();
  const { historyId } = useParams<{ historyId: string }>();
  const [isDarkMode, setIsDarkMode] = useState(() => {
    if (typeof window === "undefined") return true;
    const saved = window.localStorage.getItem(THEME_STORAGE_KEY);
    if (saved === "light") return false;
    if (saved === "dark") return true;
    return true;
  });
  const [selectedVuln, setSelectedVuln] = useState<Vulnerability | null>(null);
  const [detailLoading, setDetailLoading] = useState(false);
  const [detailError, setDetailError] = useState<string | null>(null);
  const [searchQuery, setSearchQuery] = useState("");
  const [categoryFilter, setCategoryFilter] = useState<string>("전체");
  const [statusFilter, setStatusFilter] = useState<Status | "전체">("전체");
  const [severityFilter, setSeverityFilter] = useState<Severity | "전체">("전체");
  const [currentTime, setCurrentTime] = useState(new Date());
  const [isOnline, setIsOnline] = useState(navigator.onLine);
  const [scanStatus, setScanStatus] = useState<"완료" | "진행중" | "대기중">("완료");
  const [selectedServer, setSelectedServer] = useState<string>("rocky9-server1");
  const [historyServerName, setHistoryServerName] = useState<string | null>(null);
  const [historyDisplayName, setHistoryDisplayName] = useState<string | null>(null);
  const [vulnerabilities, setVulnerabilities] = useState<Vulnerability[]>([]);
  const [isLoading, setIsLoading] = useState<boolean>(!!historyId);
  const [isRemediationOpen, setIsRemediationOpen] = useState(false);

  type DashboardStats = DashboardStatsShape;
  type CategoryDist = CategoryDistShape;

  const [stats, setStats] = useState<DashboardStats | null>(null);
  const [categoryDist, setCategoryDist] = useState<CategoryDist[]>([]);
  const [remStateByCode, setRemStateByCode] = useState<Record<string, RemediationState>>({});
  const [remErrorByCode, setRemErrorByCode] = useState<Record<string, string | undefined>>({});
  const [bulkRunning, setBulkRunning] = useState(false);
  const [postActionOpen, setPostActionOpen] = useState(false);
  const [postActionDoneCodes, setPostActionDoneCodes] = useState<string[]>([]);
  const [postActionFailedCodes, setPostActionFailedCodes] = useState<string[]>([]);
  const [postActionRecheckCodes, setPostActionRecheckCodes] = useState<string[]>([]);
  const [autoRecheckEnabled, setAutoRecheckEnabled] = useState(true);
  const [autoRecheckTriggered, setAutoRecheckTriggered] = useState(false);
  const [recheckRunning, setRecheckRunning] = useState(false);
  const [recheckError, setRecheckError] = useState<string | null>(null);
  const servers = [
    { id: "rocky9-server1", name: "rocky9-server1", ip: "192.168.1.101", os: "Rocky9" },
    { id: "rocky9-server2", name: "rocky9-server2", ip: "192.168.1.102", os: "Rocky9" },
    { id: "rocky10-server1", name: "rocky10-server1", ip: "192.168.1.201", os: "Rocky10" },
    { id: "rocky10-server2", name: "rocky10-server2", ip: "192.168.1.202", os: "Rocky10" },
    { id: "ubuntu24-server1", name: "ubuntu24-server1", ip: "192.168.1.301", os: "Ubuntu24" },
    { id: "ubuntu24-server2", name: "ubuntu24-server2", ip: "192.168.1.302", os: "Ubuntu24" },
  ];

  const currentServer = servers.find(
    (s) =>
      s.id === selectedServer ||
      s.id === historyServerName ||
      s.name === historyServerName
  );

  // 실시간 시계 업데이트
  useEffect(() => {
    const timer = setInterval(() => {
      setCurrentTime(new Date());
    }, 1000);
    return () => clearInterval(timer);
  }, []);

  useEffect(() => {
    if (typeof window === "undefined") return;
    window.localStorage.setItem(THEME_STORAGE_KEY, isDarkMode ? "dark" : "light");
  }, [isDarkMode]);

  // 온라인 상태 감지
  useEffect(() => {
    const handleOnline = () => setIsOnline(true);
    const handleOffline = () => setIsOnline(false);

    window.addEventListener('online', handleOnline);
    window.addEventListener('offline', handleOffline);

    return () => {
      window.removeEventListener('online', handleOnline);
      window.removeEventListener('offline', handleOffline);
    };
  }, []);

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
      if (cached.historyServerName) setSelectedServer(cached.historyServerName);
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
        const res = await fetch(`/api/v1/dashboard/${historyId}/all`, {
          headers: { accept: "application/json" },
        });
        if (!res.ok) throw new Error(`API ${res.status}`);
        const data: Vulnerability[] = await res.json();
        nextVulnerabilities = data ?? [];
        setVulnerabilities(nextVulnerabilities);
      } catch (e: any) {
        if (!hasCache) setVulnerabilities([]);
        toast.error("점검 결과 조회 실패", { description: e?.message ?? "알 수 없는 오류" });
      }
    };

    const fetchStats = async () => {
      try {
        const res = await fetch(`/api/v1/dashboard/${historyId}/stats`, {
          headers: { accept: "application/json" },
        });
        if (!res.ok) throw new Error(`API ${res.status}`);
        const data: DashboardStats = await res.json();
        nextStats = data;
        setStats(data);
      } catch (e: any) {
        if (!hasCache) setStats(null);
        toast.error("통계 조회 실패", { description: e?.message ?? "알 수 없는 오류" });
      }
    };

    const fetchCategory = async () => {
      try {
        const res = await fetch(`/api/v1/dashboard/${historyId}/category`, {
          headers: { accept: "application/json" },
        });
        if (!res.ok) throw new Error(`API ${res.status}`);
        const data: CategoryDist[] = await res.json();
        nextCategoryDist = data ?? [];
        setCategoryDist(nextCategoryDist);
      } catch (e: any) {
        if (!hasCache) setCategoryDist([]);
        toast.error("카테고리 조회 실패", { description: e?.message ?? "알 수 없는 오류" });
      }
    };

    const fetchHistoryContext = async () => {
      try {
        const res = await fetch("/api/v1/home", {
          headers: { accept: "application/json" },
        });
        if (!res.ok) throw new Error(`API ${res.status}`);
        const list = await res.json();
        const found = Array.isArray(list)
          ? list.find((x: any) => x?.historyId === historyId)
          : null;
        const serverName = found?.serverName ?? null;
        const displayName = found?.displayName ?? serverName ?? null;
        nextHistoryServerName = serverName;
        nextHistoryDisplayName = displayName;
        setHistoryServerName(serverName);
        setHistoryDisplayName(displayName);
        if (serverName) setSelectedServer(serverName);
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

  // 필터링된 취약점 목록
  const sourceVulnerabilities = historyId ? vulnerabilities : mockVulnerabilities;
  const filteredVulnerabilities = sourceVulnerabilities.filter(vuln => {
    const matchesSearch = vuln.title.toLowerCase().includes(searchQuery.toLowerCase()) ||
                         vuln.code.toLowerCase().includes(searchQuery.toLowerCase()) ||
                         vuln.description.toLowerCase().includes(searchQuery.toLowerCase());
    const matchesCategory = categoryFilter === "전체" || vuln.category === categoryFilter;
    const matchesStatus = statusFilter === "전체" || vuln.status === statusFilter;
    const matchesSeverity = severityFilter === "전체" || vuln.severity === severityFilter;
    
    return matchesSearch && matchesCategory && matchesStatus && matchesSeverity;
  });

  // 통계 계산
  const totalVulnerabilities = stats?.total ?? sourceVulnerabilities.length;
  const criticalCount = stats?.critical ?? sourceVulnerabilities.filter(v => v.severity === "critical").length;
  const vulnerableCount = stats?.vulnerable ?? sourceVulnerabilities.filter(v => v.status === "취약").length;
  const goodCount = stats?.good ?? sourceVulnerabilities.filter(v => v.status === "양호").length;
  const showSkeleton = isLoading && sourceVulnerabilities.length === 0 && !stats && categoryDist.length === 0;

  // 카테고리 목록
  const categories = ["전체", ...Array.from(new Set(sourceVulnerabilities.map(v => v.category)))];
  const statuses: (Status | "전체")[] = ["전체", "양호", "취약", "수동 확인 필요", "점검 불가"];

  // 상태별 데이터
  const statusData = [
    { name: "양호", value: sourceVulnerabilities.filter(v => v.status === "양호").length, color: "#22c55e" },
    { name: "취약", value: sourceVulnerabilities.filter(v => v.status === "취약").length, color: "#ef4444" },
    { name: "수동 확인", value: sourceVulnerabilities.filter(v => v.status === "수동 확인 필요").length, color: "#eab308" },
    { name: "점검 불가", value: sourceVulnerabilities.filter(v => v.status === "점검 불가").length, color: "#6b7280" }
  ];

  // 카테고리별 데이터
  const categoryData = categoryDist.length > 0
    ? categoryDist.map((x) => ({ category: x.category, count: x.total }))
    : Array.from(new Set(sourceVulnerabilities.map(v => v.category))).map(cat => ({
        category: cat,
        count: sourceVulnerabilities.filter(v => v.category === cat).length
      }));

  const bgColor = isDarkMode ? "bg-black" : "bg-slate-100";
  const cardBg = isDarkMode ? "bg-zinc-950/95" : "bg-white";
  const borderColor = isDarkMode ? "border-zinc-700" : "border-slate-300";
  const textPrimary = isDarkMode ? "text-gray-300" : "text-gray-900";
  const textSecondary = isDarkMode ? "text-gray-500" : "text-gray-600";
  const hoverBg = isDarkMode ? "hover:bg-zinc-900/70" : "hover:bg-slate-50";
  const panelShadow = isDarkMode ? "shadow-lg shadow-black/35" : "shadow-md shadow-slate-300/60";

  const normalizeCode = (code: string) => normalizeUCode(code);
  const resolveServerName = () => currentServer?.id ?? historyServerName ?? selectedServer;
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

  const remediationItems = sourceVulnerabilities
    .filter((v) => ACTIONABLE_SET.has(normalizeCode(v.code)))
    .sort((a, b) => (actionOrder.get(normalizeCode(a.code)) ?? 999) - (actionOrder.get(normalizeCode(b.code)) ?? 999));

  const openDetail = async (vuln: Vulnerability) => {
    if (!historyId) {
      setSelectedVuln(vuln);
      return;
    }

    setDetailLoading(true);
    setDetailError(null);
    try {
      const code = normalizeCode(vuln.code);
      const res = await fetch(`/api/v1/dashboard/${historyId}/${code}`, {
        headers: { accept: "application/json" },
      });
      if (!res.ok) throw new Error(`API ${res.status}`);
      const detail: Vulnerability = await res.json();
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
      const runUrl = `/api/v1/action/run?server_name=${encodeURIComponent(serverName)}`;
      const runRes = await fetch(runUrl, {
        method: "POST",
        headers: {
          accept: "application/json",
          "Content-Type": "application/json",
        },
        body: JSON.stringify({ target_codes: targets }),
      });
      if (!runRes.ok) {
        const text = await runRes.text().catch(() => "");
        throw new Error(`POST ${runUrl} 실패: ${runRes.status} ${text}`);
      }

      const runData = await runRes.json();
      const actionHistoryId: string | undefined = runData?.historyId;
      if (!actionHistoryId) throw new Error("action historyId 누락");

      for (let i = 0; i < 120; i++) {
        await new Promise((r) => setTimeout(r, 1000));
        const stRes = await fetch(`/api/v1/action/status/${actionHistoryId}`, {
          headers: { accept: "application/json" },
        });
        if (!stRes.ok) continue;
        const stData = await stRes.json();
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
      setAutoRecheckTriggered(false);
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
      setAutoRecheckTriggered(false);
      setPostActionOpen(true);
      toast.error("조치 실행 실패", { description: msg });
    } finally {
      setBulkRunning(false);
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
      const runUrl = `/api/v1/diagnostics/run?server_name=${encodeURIComponent(serverName)}`;
      const targetCodes = postActionRecheckCodes;
      const runRes = await fetch(runUrl, {
        method: "POST",
        headers: { accept: "application/json", "Content-Type": "application/json" },
        body: JSON.stringify({ target_codes: targetCodes }),
      });
      if (!runRes.ok) {
        const text = await runRes.text().catch(() => "");
        throw new Error(`POST ${runUrl} 실패: ${runRes.status} ${text}`);
      }

      const runData = await runRes.json();
      const newHistoryId: string | undefined = runData?.historyId;
      if (!newHistoryId) throw new Error("재점검 historyId 누락");

      for (let i = 0; i < 180; i++) {
        await new Promise((r) => setTimeout(r, 1000));
        const stRes = await fetch(`/api/v1/scan/status/${newHistoryId}`, {
          headers: { accept: "application/json" },
        });
        if (!stRes.ok) continue;
        const stData = await stRes.json();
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

  useEffect(() => {
    if (!postActionOpen || !autoRecheckEnabled || autoRecheckTriggered || recheckRunning) return;
    if (postActionRecheckCodes.length === 0) return;
    setAutoRecheckTriggered(true);
    handleRunRecheck();
  }, [
    postActionOpen,
    autoRecheckEnabled,
    autoRecheckTriggered,
    recheckRunning,
    postActionRecheckCodes,
  ]);

  const handleOpenDetailFromRemediation = async (code: string) => {
    const found = sourceVulnerabilities.find((v) => normalizeCode(v.code) === normalizeCode(code));
    if (found) await openDetail(found);
  };

  // XLSX 다운로드 함수
  const downloadXLSX = async () => {
    console.log("다운로드 시작");
    
    try {
      // ExcelJS 라이브러리 확인
      if (typeof ExcelJS === 'undefined') {
        console.error("ExcelJS 라이브러리가 로드되지 않았습니다.");
        alert("ExcelJS 라이브러리를 찾을 수 없습니다. 페이지를 새로고침해주세요.");
        return;
      }

      const workbook = new ExcelJS.Workbook();
      const worksheet = workbook.addWorksheet("보안점검결과", {
        views: [{ state: "frozen", ySplit: 5 }],
      });

      // =========================
// (1) 대상정보 값 매핑
// =========================
const host = currentServer?.name ?? "알 수 없음";

// OS와 버전 분리
const osFullText = currentServer?.os ?? "알 수 없음";
let osType = osFullText;
let osVersion = "";

// "Ubuntu 22.04" 형식에서 OS명과 버전 분리
const osMatch = osFullText.match(/^([A-Za-z]+)\s+(.+)$/);
if (osMatch) {
  osType = osMatch[1];    // "Ubuntu"
  osVersion = osMatch[2];  // "22.04"
}

console.log("Host:", host, "OS:", osType, "Version:", osVersion);

      console.log("Host:", host, "OS:", osType);

      // =========================
      // (2) 컬럼 정의
      // =========================
      worksheet.columns = [
        { key: "category", width: 13 },
        { key: "code", width: 7 },
        { key: "title", width: 22 },
        { key: "baseline", width: 38 },
        { key: "current", width: 28 },
        { key: "status", width: 8 },
        { key: "implementationCheck", width: 10 },
        { key: "finalGood", width: 8 },
      ];

      worksheet.pageSetup = {
        paperSize: 9,
        orientation: "landscape",
        fitToPage: true,
        fitToWidth: 1,
        fitToHeight: 0,
      };

      // =========================
      // 스타일/헬퍼
      // =========================
      const BORDER = "FF2563EB";
      const TEXT = "FF0F172A";
      const BG = "FFFFFFFF";
      const LABEL_BG = "FFF1F5F9";

      const setCellStyle = (
        cell: ExcelJS.Cell,
        opts?: { bold?: boolean; bg?: string; center?: boolean }
      ) => {
        cell.font = { bold: !!opts?.bold, color: { argb: TEXT } };
        cell.alignment = {
          vertical: "middle",
          horizontal: opts?.center ? "center" : "left",
          wrapText: true,
        };
        cell.fill = { type: "pattern", pattern: "solid", fgColor: { argb: opts?.bg ?? BG } };
        cell.border = {
          top: { style: "medium", color: { argb: BORDER } },
          left: { style: "medium", color: { argb: BORDER } },
          bottom: { style: "medium", color: { argb: BORDER } },
          right: { style: "medium", color: { argb: BORDER } },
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
              top: { style: "medium", color: { argb: BORDER } },
              left: { style: "medium", color: { argb: BORDER } },
              bottom: { style: "medium", color: { argb: BORDER } },
              right: { style: "medium", color: { argb: BORDER } },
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
            top: { style: "medium", color: { argb: BORDER } },
            left: { style: "medium", color: { argb: BORDER } },
            bottom: { style: "medium", color: { argb: BORDER } },
            right: { style: "medium", color: { argb: BORDER } },
          };
        }
      };

      // =========================
      // (3) "대상정보" 블록 (A1~H3)
      // =========================
      worksheet.getRow(1).height = 22;
      worksheet.getRow(2).height = 22;
      worksheet.getRow(3).height = 22;

      worksheet.mergeCells("A1:A3");
      worksheet.mergeCells("C1:D1");
      worksheet.mergeCells("C2:D2");
      worksheet.mergeCells("C3:D3");
      worksheet.mergeCells("F1:H1");
      worksheet.mergeCells("F2:H2");
      worksheet.mergeCells("F3:H3");

      worksheet.getCell("A1").value = "대상정보";

      // 왼쪽
      worksheet.getCell("B1").value = "Host";
      worksheet.getCell("C1").value = host;
      worksheet.getCell("B2").value = "IP";
      worksheet.getCell("C2").value = currentServer?.ip ?? "";
      worksheet.getCell("B3").value = "업무명";
      worksheet.getCell("C3").value = "";

      // 오른쪽
      worksheet.getCell("E1").value = "OS";
      worksheet.getCell("F1").value = osType;
      worksheet.getCell("E2").value = "VERSION";
      worksheet.getCell("F2").value = osVersion;
      worksheet.getCell("E3").value = "담당자";
      worksheet.getCell("F3").value = "";

      // 스타일
      setCellStyle(worksheet.getCell("A1"), { bold: true, bg: LABEL_BG, center: true });

      ["B1", "B2", "B3", "E1", "E2", "E3"].forEach((addr) => {
        setCellStyle(worksheet.getCell(addr), { bold: true, bg: LABEL_BG, center: true });
      });

      ["C1", "C2", "C3", "F1", "F2", "F3"].forEach((addr) => {
        setCellStyle(worksheet.getCell(addr), { bold: false, bg: BG, center: false });
      });

      applyRangeBorder(worksheet, 1, 1, 3, 8);

      // =========================
      // (4) 테이블 헤더를 5행에 작성
      // =========================
      worksheet.getRow(4).height = 6;

      const tableHeaderRowIndex = 5;
      const headerRow = worksheet.getRow(tableHeaderRowIndex);
      headerRow.height = 22;

      const headers = ["점검영역", "코드", "항목명", "기준상태", "현재상태", "결과", "이행점검", "양호"];
      headers.forEach((h, i) => {
        const cell = headerRow.getCell(i + 1);
        cell.value = h;
        setCellStyle(cell, { bold: true, bg: BG, center: true });
      });

      // =========================
      // (5) 결과 데이터를 6행부터 추가
      // =========================
      const startRow = 6;
      
      // 코드 순으로 정렬
      const sortedVulnerabilities = [...filteredVulnerabilities].sort((a, b) =>
        normalizeUCode(a.code).localeCompare(normalizeUCode(b.code))
      );

      console.log("결과 데이터 개수:", sortedVulnerabilities.length);

      let rowIdx = startRow;

      for (const vuln of sortedVulnerabilities) {
        const row = worksheet.getRow(rowIdx);

        row.getCell(1).value = getAreaByUCode(vuln.code);
        row.getCell(2).value = normalizeUCode(vuln.code);
        row.getCell(3).value = vuln.title;
        row.getCell(4).value = getBaseline(vuln.code);
        row.getCell(5).value = vuln.currentState;
        row.getCell(6).value = vuln.status;
        row.getCell(7).value = "";
        row.getCell(8).value = "";

        row.height = 40;
        for (let c = 1; c <= 8; c++) {
          const cell = row.getCell(c);
          setCellStyle(cell, { bg: BG, center: c === 2 || c === 6 || c === 7 || c === 8 });
        }

        if (row.commit) row.commit();
        rowIdx++;
      }

      // =========================
      // (6) 점검영역 병합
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
      }

      console.log("엑셀 파일 생성 중...");

      // =========================
      // (7) 다운로드
      // =========================
      const buffer = await workbook.xlsx.writeBuffer();
      console.log("버퍼 생성 완료, 크기:", buffer.byteLength);
      
      const blob = new Blob([buffer], {
        type: "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
      });

      const url = URL.createObjectURL(blob);
      const link = document.createElement("a");
      link.href = url;
      link.download = `보안점검결과_${new Date().toISOString().split("T")[0]}.xlsx`;
      document.body.appendChild(link);
      link.click();
      
      console.log("다운로드 클릭 완료");
      
      // 정리
      setTimeout(() => {
        document.body.removeChild(link);
        URL.revokeObjectURL(url);
      }, 100);
      
      console.log("다운로드 성공!");
      
    } catch (error) {
      console.error("XLSX 다운로드 실패:", error);
      if (error instanceof Error) {
        console.error("에러 스택:", error.stack);
        alert(`다운로드 실패: ${error.message}`);
      } else {
        alert("다운로드 중 알 수 없는 오류가 발생했습니다.");
      }
    }
  };

  return (
    <div className={`h-screen ${bgColor} ${textPrimary} p-4 font-mono overflow-hidden flex flex-col`}>
      <div className="flex-1 flex flex-col gap-3 min-h-0">
        {/* Header */}
        <div className={`border ${borderColor} ${cardBg} ${panelShadow} p-3 shrink-0`}>
          <AppHeader
            isDarkMode={isDarkMode}
            onToggleDarkMode={() => setIsDarkMode(!isDarkMode)}
            currentTime={currentTime}
            isOnline={isOnline}
            scanStatus={scanStatus}
          />
        </div>

        {/* Main Content */}
        <div className="flex-1 grid grid-cols-12 gap-3 min-h-0">
          {/* Left Column */}
          <div className="col-span-4 flex flex-col gap-3 min-h-0">
            {/* Stats Grid */}
            <div className="grid grid-cols-2 gap-2 shrink-0">
              <div className={`border ${borderColor} ${cardBg} ${panelShadow} p-3`}>
                <div className={`text-xs ${textSecondary} mb-1`}>// 전체</div>
                <div className={`text-2xl ${textPrimary}`}>{showSkeleton ? <Skeleton className="h-8 w-16" /> : totalVulnerabilities}</div>
                <div className={`text-xs ${textSecondary}`}>검사 항목</div>
              </div>

              <div className={`border border-orange-800/70 ${cardBg} ${panelShadow} p-3 border-l-4 border-l-orange-500`}>
                <div className="text-xs text-orange-500 mb-1">// 긴급</div>
                <div className="text-2xl text-orange-500">{showSkeleton ? <Skeleton className="h-8 w-16" /> : criticalCount}</div>
                <div className="text-xs text-orange-400/60">즉시 조치</div>
              </div>

              <div className={`border ${borderColor} ${cardBg} ${panelShadow} p-3 border-l-4 border-l-red-500`}>
                <div className={`text-xs ${textSecondary} mb-1`}>// 취약</div>
                <div className="text-2xl text-red-500">{showSkeleton ? <Skeleton className="h-8 w-16" /> : vulnerableCount}</div>
                <div className={`text-xs ${textSecondary}`}>보안 위험</div>
              </div>

              <div className={`border ${borderColor} ${cardBg} ${panelShadow} p-3 border-l-4 border-l-green-500`}>
                <div className={`text-xs ${textSecondary} mb-1`}>// 양호</div>
                <div className="text-2xl text-green-500">{showSkeleton ? <Skeleton className="h-8 w-16" /> : goodCount}</div>
                <div className={`text-xs ${textSecondary}`}>정상</div>
              </div>
            </div>

            {/* Status Distribution Chart */}
            <div className={`border ${borderColor} ${cardBg} ${panelShadow} p-3 flex flex-col h-[240px]`}>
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
                      cy="50%"
                      labelLine={false}
                      label={({ name, value }) => `${name}: ${value}`}
                      outerRadius="70%"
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
                      contentStyle={{
                        backgroundColor: isDarkMode ? '#09090b' : '#ffffff',
                        border: `1px solid ${isDarkMode ? '#27272a' : '#e5e7eb'}`,
                        fontFamily: 'monospace',
                        fontSize: '11px',
                        color: isDarkMode ? '#d1d5db' : '#111827'
                      }}
                    />
                  </PieChart>
                </ResponsiveContainer>
                )}
              </div>
            </div>

            {/* Category Distribution Chart */}
            <div className={`border ${borderColor} ${cardBg} ${panelShadow} p-3 flex flex-col flex-1 min-h-0`}>
              <div className={`text-xs ${textSecondary} mb-2 flex items-center gap-2 shrink-0`}>
                <Activity className="size-3" />
                <span>카테고리별 분포</span>
              </div>
              <div className="flex-1 min-h-0">
                {showSkeleton ? (
                  <div className="h-full space-y-2">
                    <Skeleton className="h-4 w-full" />
                    <Skeleton className="h-4 w-5/6" />
                    <Skeleton className="h-4 w-3/4" />
                    <Skeleton className="h-4 w-2/3" />
                  </div>
                ) : (
                <ResponsiveContainer width="100%" height="100%">
                  <BarChart data={categoryData}>
                    <CartesianGrid strokeDasharray="3 3" stroke={isDarkMode ? "#27272a" : "#e5e7eb"} />
                    <XAxis
                      dataKey="category"
                      stroke={isDarkMode ? "#52525b" : "#9ca3af"}
                      style={{ fontSize: '10px', fontFamily: 'monospace' }}
                    />
                    <YAxis stroke={isDarkMode ? "#52525b" : "#9ca3af"} style={{ fontSize: '10px', fontFamily: 'monospace' }} />
                    <Tooltip
                      contentStyle={{
                        backgroundColor: isDarkMode ? '#09090b' : '#ffffff',
                        border: `1px solid ${isDarkMode ? '#27272a' : '#e5e7eb'}`,
                        fontFamily: 'monospace',
                        fontSize: '11px',
                        color: isDarkMode ? '#d1d5db' : '#111827'
                      }}
                    />
                    <Bar dataKey="count" fill="#f97316" />
                  </BarChart>
                </ResponsiveContainer>
                )}
              </div>
            </div>
          </div>

          {/* Right Column - Table and Chatbot */}
          <div className="col-span-8 flex flex-col gap-3 min-h-0">
            {/* Table */}
            <div className={`border ${borderColor} ${cardBg} ${panelShadow} flex flex-col h-[60%]`}>
              <div className={`p-3 border-b ${borderColor} shrink-0`}>
                <div className="flex items-center justify-between mb-3">
                  <div className={`text-xs ${textSecondary} flex items-center gap-2`}>
                    <Shield className="size-3" />
                    <span>상세 검사 결과</span>
                    <span className={isDarkMode ? "text-gray-600" : "text-gray-400"}>({filteredVulnerabilities.length}개 항목)</span>
                  </div>
                  <div className="flex items-center gap-2">
                    <button
                      onClick={() => setIsRemediationOpen(true)}
                      disabled={!historyId || remediationItems.length === 0}
                      className={`px-3 py-1 rounded border border-orange-900/50 bg-orange-500/10 text-orange-500 flex items-center gap-1 text-xs transition-colors disabled:opacity-50`}
                    >
                      조치하기
                    </button>
                    <button
                      onClick={downloadXLSX}
                      className={`px-3 py-1 rounded border ${borderColor} ${hoverBg} flex items-center gap-1 text-xs transition-colors`}
                    >
                      <Download className="size-3" />
                      XLSX 다운로드
                    </button>
                  </div>
                </div>
                <div className={`text-[11px] ${textSecondary} mb-2`}>
                  대상: <span className={textPrimary}>{historyDisplayName || historyServerName || resolveServerName()}</span>
                  <span className={isDarkMode ? "text-gray-600" : "text-gray-400"}> | </span>
                  이력: <span className={textPrimary}>{historyId || "-"}</span>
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

                  <div className="flex gap-2 text-xs">
                    <select
                      value={categoryFilter}
                      onChange={(e) => setCategoryFilter(e.target.value)}
                      className={`px-2 py-1 rounded border ${borderColor} ${cardBg} ${textPrimary}`}
                    >
                      {categories.map(cat => (
                        <option key={cat} value={cat}>{cat}</option>
                      ))}
                    </select>

                    <select
                      value={statusFilter}
                      onChange={(e) => setStatusFilter(e.target.value as Status | "전체")}
                      className={`px-2 py-1 rounded border ${borderColor} ${cardBg} ${textPrimary}`}
                    >
                      {statuses.map(status => (
                        <option key={status} value={status}>{status}</option>
                      ))}
                    </select>

                    <select
                      value={severityFilter}
                      onChange={(e) => setSeverityFilter(e.target.value as Severity | "전체")}
                      className={`px-2 py-1 rounded border ${borderColor} ${cardBg} ${textPrimary}`}
                    >
                      <option value="전체">전체 심각도</option>
                      <option value="critical">긴급</option>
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
                        className={`px-2 py-1 rounded border ${borderColor} ${hoverBg} flex items-center gap-1`}
                      >
                        <X className="size-3" />
                        초기화
                      </button>
                    )}
                  </div>
                </div>
              </div>

              <div className="flex-1 overflow-auto min-h-0">
                <table className="w-full text-xs">
                  <thead className={`sticky top-0 ${isDarkMode ? "bg-zinc-900" : "bg-slate-100"}`}>
                    <tr className={`border-b ${borderColor} ${textSecondary}`}>
                      <th className="text-left py-2 px-3 font-normal">코드</th>
                      <th className="text-left py-2 px-3 font-normal">검사항목</th>
                      <th className="text-left py-2 px-3 font-normal">카테고리</th>
                      <th className="text-left py-2 px-3 font-normal">상태</th>
                      <th className="text-left py-2 px-3 font-normal">심각도</th>
                      <th className="text-left py-2 px-3 font-normal">날짜</th>
                      <th className="text-left py-2 px-3 font-normal"></th>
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
                      <tr
                        key={vuln.id}
                        className={`border-b ${isDarkMode ? "border-zinc-900" : "border-gray-200"} ${hoverBg} transition-colors`}
                      >
                        <td className="py-2 px-3">
                          <span className="text-orange-500">{vuln.code}</span>
                        </td>
                        <td className="py-2 px-3">
                          <div className={textPrimary}>{vuln.title}</div>
                          <div className={`text-[10px] ${textSecondary}`}>{vuln.description}</div>
                        </td>
                        <td className={`py-2 px-3 ${textSecondary}`}>{vuln.category}</td>
                        <td className="py-2 px-3">
                          <span className={getStatusColor(vuln.status, isDarkMode)}>
                            [{vuln.status}]
                          </span>
                        </td>
                        <td className="py-2 px-3">
                          <span className={`${getSeverityColor(vuln.severity, isDarkMode)} flex items-center gap-1`}>
                            ● {getSeverityLabel(vuln.severity)}
                          </span>
                        </td>
                        <td className={`py-2 px-3 ${textSecondary}`}>{vuln.discoveredDate}</td>
                        <td className="py-2 px-3">
                          <button
                            onClick={() => openDetail(vuln)}
                            className={`px-2 py-1 rounded border ${borderColor} ${hoverBg} flex items-center gap-1 text-[10px]`}
                          >
                            <Eye className="size-3" />
                            상세
                          </button>
                        </td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
            </div>

            {/* Chatbot */}
            <div className="flex-1 min-h-0">
              <SecurityChatbot isDarkMode={isDarkMode} vulnerabilities={sourceVulnerabilities} />
            </div>
          </div>
        </div>

        {/* Footer */}
        <div className={`border ${borderColor} ${cardBg} p-2 text-[10px] ${textSecondary} shrink-0`}>
          <div className="flex items-center justify-between">
            <div>
              <span className={textSecondary}>스캐너@로컬호스트</span>
              <span className={`${isDarkMode ? "text-gray-700" : "text-gray-400"} mx-2`}>~</span>
              <span>자동화된 보안 스캔 보고서</span>
            </div>
            <div className="flex items-center gap-3">
              <span>v2.4.1</span>
              <span className={isDarkMode ? "text-gray-700" : "text-gray-400"}>|</span>
              <span className="text-green-500">● 실행중</span>
            </div>
          </div>
        </div>
      </div>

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
        <DialogContent className={`max-w-2xl ${isDarkMode ? "bg-zinc-950 border-zinc-800 text-gray-300" : "bg-white border-gray-200 text-gray-900"} font-mono`}>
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
                      {selectedVuln.status}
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

                <div>
                  <div className={`text-xs ${textSecondary} mb-1`}>점검 명령어</div>
                  <div className={`text-xs text-orange-500 p-2 rounded border ${borderColor} ${cardBg} font-mono`}>
                    $ {selectedVuln.inspectionCode}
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
          if (!open) setAutoRecheckTriggered(false);
          setPostActionOpen(open);
        }}
      >
        <AlertDialogContent className={isDarkMode ? "bg-zinc-950 border-zinc-800 text-gray-200" : ""}>
          <AlertDialogHeader>
            <AlertDialogTitle>조치가 완료되었습니다.</AlertDialogTitle>
            <AlertDialogDescription>
              선택한 조치 항목만 재점검해서 현재 상태(취약 → 양호)를 확인하세요.
            </AlertDialogDescription>
          </AlertDialogHeader>

          <div className="text-xs space-y-2">
            <div className="flex items-center justify-between rounded border border-white/10 p-2">
              <div>조치 후 자동 재점검</div>
              <button
                type="button"
                className={`px-2 py-1 rounded border ${autoRecheckEnabled ? "text-green-500 border-green-500/40" : "text-gray-400 border-gray-500/40"}`}
                onClick={() => setAutoRecheckEnabled((v) => !v)}
                disabled={recheckRunning}
              >
                {autoRecheckEnabled ? "ON" : "OFF"}
              </button>
            </div>
            <div>
              <span className="text-cyan-400">재점검 대상 {postActionRecheckCodes.length}개</span>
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
                setAutoRecheckTriggered(false);
                setPostActionOpen(false);
              }}
              disabled={recheckRunning}
            >
              나중에
            </Button>
            <Button type="button" onClick={handleRunRecheck} disabled={recheckRunning}>
              {recheckRunning ? <Loader2 className="size-4 animate-spin" /> : null}
              {recheckRunning ? "재점검 실행 중..." : "지금 재점검"}
            </Button>
          </AlertDialogFooter>
        </AlertDialogContent>
      </AlertDialog>
    </div>
  );
}
