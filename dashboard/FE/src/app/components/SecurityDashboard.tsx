import { Link, useParams  } from "react-router-dom";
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
  Play,  
  WifiOff,
  Send,
  Bot,
  Loader2
} from "lucide-react";
import { PieChart, Pie, Cell, BarChart, Bar, XAxis, YAxis, CartesianGrid, Tooltip, ResponsiveContainer } from "recharts";
import { Dialog, DialogContent, DialogHeader, DialogTitle, DialogDescription } from "./ui/dialog";
import { Button } from "./ui/button";
import { Input } from "./ui/input";
import { SecurityChatbot } from "./SecurityChatbot";
import { AppHeader } from "./Header";
import ExcelJS from "exceljs";
//import { RemediationModal } from "./RemediationModal";
import { RemediationModal, type RemediationState } from "./RemediationModal";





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

export function SecurityDashboard() {
  const [isDarkMode, setIsDarkMode] = useState(true);
  const [selectedVuln, setSelectedVuln] = useState<Vulnerability | null>(null);
  const [searchQuery, setSearchQuery] = useState("");
  const [categoryFilter, setCategoryFilter] = useState<string>("전체");
  const [statusFilter, setStatusFilter] = useState<Status | "전체">("전체");
  const [severityFilter, setSeverityFilter] = useState<Severity | "전체">("전체");
  const [currentTime, setCurrentTime] = useState(new Date());
  const [isOnline, setIsOnline] = useState(navigator.onLine);
  const [scanStatus, setScanStatus] = useState<"완료" | "진행중" | "대기중">("완료");
  const [selectedServer, setSelectedServer] = useState<string>("rocky9-server1");
  const [isRemediationOpen, setIsRemediationOpen] = useState(false);



  const [remStateByCode, setRemStateByCode] = useState<Record<string, RemediationState>>({});
  const [remErrorByCode, setRemErrorByCode] = useState<Record<string, string | undefined>>({});
  const [bulkRunning, setBulkRunning] = useState(false);




  const [detailLoading, setDetailLoading] = useState(false);
  const [detailError, setDetailError] = useState<string | null>(null);
  const toDetailHistoryId = (hid: string) => hid; // ✅ 그냥 그대로





  type DashboardStats = {
    history_id: string; // ✅ API 스펙
    total: number;
    critical: number;
    vulnerable: number;
    good: number;
  };


  const [stats, setStats] = useState<DashboardStats | null>(null);
  const [statsLoading, setStatsLoading] = useState(false);
  const [statsError, setStatsError] = useState<string | null>(null);

  type CategoryDist = {
    category: string;
    total: number;
    vulnerable: number;
    good: number;
  };

  const [categoryDist, setCategoryDist] = useState<CategoryDist[]>([]);
  const [catLoading, setCatLoading] = useState(false);
  const [catError, setCatError] = useState<string | null>(null);



  const [vulnerabilities, setVulnerabilities] = useState<Vulnerability[]>([]);
  const [vulnLoading, setVulnLoading] = useState(false);
  const [vulnError, setVulnError] = useState<string | null>(null);



  const servers = [
    { id: "rocky9-server1", name: "rocky9-server1", ip: "192.168.1.101", os: "Rocky9" },
    { id: "rocky9-server2", name: "rocky9-server2", ip: "192.168.1.102", os: "Rocky9" },
    { id: "rocky10-server1", name: "rocky10-server1", ip: "192.168.1.201", os: "Rocky10" },
    { id: "rocky10-server2", name: "rocky10-server2", ip: "192.168.1.202", os: "Rocky10" },
    { id: "ubuntu24-server1", name: "ubuntu24-server1", ip: "192.168.1.301", os: "Ubuntu24" },
    { id: "ubuntu24-server2", name: "ubuntu24-server2", ip: "192.168.1.302", os: "Ubuntu24" },
  ];

  const currentServer = servers.find(s => s.id === selectedServer);

  // 실시간 시계 업데이트
  useEffect(() => {
    const timer = setInterval(() => {
      setCurrentTime(new Date());
    }, 1000);
    return () => clearInterval(timer);
  }, []);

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

  const { historyId } = useParams<{ historyId: string }>();

  useEffect(() => {
    if (!historyId) return;

    const fetchAll = async () => {
      setVulnLoading(true);
      setVulnError(null);
      try {
        const res = await fetch(`/api/v1/dashboard/${historyId}/all`, {
          headers: { accept: "application/json" },
        });
        if (!res.ok) throw new Error(`API ${res.status}`);
        const data: Vulnerability[] = await res.json();
        setVulnerabilities(data);
      } catch (e: any) {
        setVulnError(e?.message ?? "API error");
        setVulnerabilities([]);
      } finally {
        setVulnLoading(false);
      }
    };

    fetchAll();
  }, [historyId]);



  useEffect(() => {
    if (!historyId) return;

    const fetchStats = async () => {
      setStatsLoading(true);
      setStatsError(null);
      try {
        const res = await fetch(`/api/v1/dashboard/${historyId}/stats`, {
          headers: { accept: "application/json" },
        });
        if (!res.ok) throw new Error(`API ${res.status}`);
        const data: DashboardStats = await res.json();
        setStats(data);
      } catch (e: any) {
        setStatsError(e?.message ?? "API error");
        setStats(null);
      } finally {
        setStatsLoading(false);
      }
    };

    fetchStats();
  }, [historyId]);

  useEffect(() => {
    if (!historyId) return;

    const fetchCategory = async () => {
      setCatLoading(true);
      setCatError(null);
      try {
        const res = await fetch(`/api/v1/dashboard/${historyId}/category`, {
          headers: { accept: "application/json" },
        });
        if (!res.ok) throw new Error(`API ${res.status}`);
        const data: CategoryDist[] = await res.json();
        setCategoryDist(data);
      } catch (e: any) {
        setCatError(e?.message ?? "API error");
        setCategoryDist([]);
      } finally {
        setCatLoading(false);
      }
    };

    fetchCategory();
  }, [historyId]);

  // ✅ 조치 대상: 취약만 (컴포넌트 스코프)
  const remediationItems = vulnerabilities.filter(v => v.status === "취약");

  
  const runAction = async (serverName: string, targetCodes: string[]) => {
    const url = `/api/v1/action/run?server_name=${encodeURIComponent(serverName)}`;

    const res = await fetch(url, {
      method: "POST",
      headers: {
        accept: "application/json",
        "Content-Type": "application/json",
      },
      body: JSON.stringify({ target_codes: targetCodes }),
    });

    if (!res.ok) {
      const text = await res.text().catch(() => "");
      throw new Error(`POST ${url} 실패: ${res.status} ${text}`);
    }
    return res.json();
  };

  
  
  
  
  
  const handleRemediateAll = async () => {
    setBulkRunning(true);
    setRemErrorByCode({}); // 에러 초기화

    setRemStateByCode(prev => {
      const next = { ...prev };
      remediationItems.forEach(v => (next[v.code] = "running"));
      return next;
    });

    await new Promise(r => setTimeout(r, 800));

    setRemStateByCode(prev => {
      const next = { ...prev };
      remediationItems.forEach(v => (next[v.code] = "success"));
      return next;
    });

    setBulkRunning(false);
  };

  const handleRemediateOne = async (code: string) => {
    const serverName = currentServer?.id ?? "rocky9-server1"; // ✅ 테스트용 fallback

    setRemStateByCode(prev => ({ ...prev, [code]: "running" }));
    setRemErrorByCode(prev => ({ ...prev, [code]: undefined }));

    try {
      await runAction(serverName, [code]); // ✅ 여기서 API 호출
      setRemStateByCode(prev => ({ ...prev, [code]: "success" }));
    } catch (e: any) {
      setRemStateByCode(prev => ({ ...prev, [code]: "failed" }));
      setRemErrorByCode(prev => ({ ...prev, [code]: e?.message ?? "조치 API 실패" }));
    }
  };


  const handleOpenDetailFromRemediation = async (code: string) => {
    const found = vulnerabilities.find(v => normalizeUCode(v.code) === normalizeUCode(code));
    if (found) setSelectedVuln(found);
  };



//XLSX 다운로드 
const downloadXLSX = async () => {
  const workbook = new ExcelJS.Workbook();
  const worksheet = workbook.addWorksheet("보안점검결과", {
    views: [{ state: "frozen", ySplit: 1 }], // ✅ 1행 헤더 고정
  });

  //컬럼 정의(헤더 + key + 너비)
  worksheet.columns = [
    { header: "분류", key: "category", width: 10 },
    { header: "코드", key: "code", width: 7 },
    { header: "항목명", key: "title", width: 22 },
    { header: "기준상태", key: "baseline", width: 38 }, 
    { header: "현재상태", key: "current", width: 28 },
    { header: "결과", key: "status", width: 8 },
    { header: "협의결과", key: "agreement", width: 15 },
  ];
 //인쇄 고려 
  worksheet.pageSetup = {
  paperSize: 9,            // A4
  orientation: "landscape",
  fitToPage: true,
  fitToWidth: 1,
  fitToHeight: 1,
};

  //헤더 스타일
const headerRow = worksheet.getRow(1);
headerRow.eachCell((cell) => {
  // 글자: 흰색
  cell.font = {
    bold: true,
    color: { argb: "FFFFFFFF" }, // 흰색
  };

  cell.alignment = {
    vertical: "middle",
    horizontal: "center",
    wrapText: true,
  };

  // 배경: 검정색
  cell.fill = {
    type: "pattern",
    pattern: "solid",
    fgColor: { argb: "FF000000" }, // 검정색
  };

  // 테두리
  cell.border = {
    top: { style: "medium" },
    left: { style: "medium" },
    bottom: { style: "medium" },
    right: { style: "medium" },
  };
});




  //데이터 추가
  filteredVulnerabilities.forEach((v: any) => {
    worksheet.addRow({
      category: v.category ?? "",
      code: normalizeUCode(v.code),
      title: v.title ?? "",
      baseline: getBaseline(v.code),      // 하드코딩 기준상태 강제
      current: v.currentState ?? "",
      status: v.status ?? "",
      agreement: "",                      // 협의결과는 비워둠
    });
  });


 



  //  자동 필터 (헤더 행 기준)
  worksheet.autoFilter = {
    from: "A1",
    to: "G1",
  };

  worksheet.eachRow((row, rowNumber) => {
    if (rowNumber === 1) return;

    row.height = 40;
    row.eachCell((cell, colNumber) => {
      // 기본 테두리
      cell.border = {
        top: { style: "medium" },
        left: { style: "medium" },
        bottom: { style: "medium" },
        right: { style: "medium" },
      };

      // 기본 정렬
      cell.alignment = { vertical: "top", wrapText: true };

      // 항목코드(2), 점검결과(6) 가운데 정렬
      if (colNumber===1 ||colNumber === 2 || colNumber === 6) {
        cell.alignment = {
          vertical: "middle",
          horizontal: "center",
          wrapText: true,
        };
      }
    });
  });



  

  //다운로드
  const buffer = await workbook.xlsx.writeBuffer();
  const blob = new Blob([buffer], {
    type: "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
  });

  const url = URL.createObjectURL(blob);
  const link = document.createElement("a");
  link.href = url;
  link.download = `보안점검결과_${new Date().toISOString().split("T")[0]}.xlsx`;
  document.body.appendChild(link);
  link.click();
  document.body.removeChild(link);
  URL.revokeObjectURL(url);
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


  // 필터링된 데이터
  // 필터링된 데이터
  const q = searchQuery.toLowerCase();

  const filteredVulnerabilities = vulnerabilities.filter((vuln) => {
    const title = (vuln.title ?? "").toLowerCase();
    const code = (vuln.code ?? "").toLowerCase();
    const desc = (vuln.description ?? "").toLowerCase();

    const matchesSearch =
      title.includes(q) || code.includes(q) || desc.includes(q);

    const matchesCategory = categoryFilter === "전체" || vuln.category === categoryFilter;
    const matchesStatus = statusFilter === "전체" || vuln.status === statusFilter;
    const matchesSeverity = severityFilter === "전체" || vuln.severity === severityFilter;

    return matchesSearch && matchesCategory && matchesStatus && matchesSeverity;
  });


  // 통계 계산 (전체 데이터 기준으로 고정)
  const totalVulnerabilities = stats?.total ?? 0;
  const vulnerableCount = stats?.vulnerable ?? 0;
  const goodCount = stats?.good ?? 0;

  // ✅ "긴급" 대신 "수동 확인 필요"로 쓸 값
  const manualCount =
    vulnerabilities.filter(v => v.status === "수동 확인 필요").length;



  // 카테고리 목록
  const categories = ["전체", ...Array.from(new Set(vulnerabilities.map(v => v.category)))];
  const statuses: (Status | "전체")[] = ["전체", "양호", "취약", "수동 확인 필요", "점검 불가"];

  // 상태별 데이터
  const statusDataRaw = [
    { name: "양호", value: vulnerabilities.filter(v => v.status === "양호").length, color: "#22c55e" },
    { name: "취약", value: vulnerabilities.filter(v => v.status === "취약").length, color: "#ef4444" },
    { name: "수동 확인", value: vulnerabilities.filter(v => v.status === "수동 확인 필요").length, color: "#eab308" },
    { name: "점검 불가", value: vulnerabilities.filter(v => v.status === "점검 불가").length, color: "#6b7280" },
  ];

  const statusData = statusDataRaw.filter(d => d.value > 0);


  // 카테고리별 데이터
  const categoryData = categoryDist.map((x) => ({
    category: x.category,
    count: x.total,        // 전체 항목 수 기준 막대
    vulnerable: x.vulnerable,
    good: x.good,
  }));


  const bgColor = isDarkMode ? "bg-black" : "bg-white";
  const cardBg = isDarkMode ? "bg-zinc-950" : "bg-gray-50";
  const borderColor = isDarkMode ? "border-zinc-800" : "border-gray-200";
  const textPrimary = isDarkMode ? "text-gray-300" : "text-gray-900";
  const textSecondary = isDarkMode ? "text-gray-500" : "text-gray-600";
  const hoverBg = isDarkMode ? "hover:bg-zinc-900/50" : "hover:bg-gray-100";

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
            scanStatus={scanStatus}
          />
        </div>

        {/* Main Content */}
        <div className="flex-1 grid grid-cols-12 gap-3 min-h-0">
          {/* Left Column */}
          <div className="col-span-4 flex flex-col gap-3 min-h-0">
            {/* Stats Grid */}
            <div className="grid grid-cols-2 gap-2 shrink-0">
              <div className={`border ${borderColor} ${cardBg} p-3`}>
                <div className={`text-xs ${textSecondary} mb-1`}>// 전체</div>
                <div className={`text-2xl ${textPrimary}`}>{totalVulnerabilities}</div>
                <div className={`text-xs ${textSecondary}`}>검사 항목</div>
              </div>

              <div className={`border ${borderColor} ${cardBg} p-3`}>
                <div className={`text-xs ${textSecondary} mb-1`}>// 수동 확인</div>
                <div className="text-2xl text-yellow-500">{manualCount}</div>
                <div className={`text-xs ${textSecondary}`}>즉시 조치</div>
              </div>

              <div className={`border ${borderColor} ${cardBg} p-3`}>
                <div className={`text-xs ${textSecondary} mb-1`}>// 취약</div>
                <div className="text-2xl text-red-500">{vulnerableCount}</div>
                <div className={`text-xs ${textSecondary}`}>보안 위험</div>
              </div>

              <div className={`border ${borderColor} ${cardBg} p-3`}>
                <div className={`text-xs ${textSecondary} mb-1`}>// 양호</div>
                <div className="text-2xl text-green-500">{goodCount}</div>
                <div className={`text-xs ${textSecondary}`}>정상</div>
              </div>
            </div>

            {/* Status Distribution Chart */}
            <div className={`border ${borderColor} ${cardBg} p-3 flex flex-col h-[240px]`}>
              <div className={`text-xs ${textSecondary} mb-2 flex items-center gap-2 shrink-0`}>
                <Database className="size-3" />
                <span>상태별 분포</span>
              </div>
              <div className="flex-1 min-h-0">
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
                      isAnimationActive={true}
                      animationDuration={700}
                      animationBegin={0}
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
              </div>
            </div>

            {/* Category Distribution Chart */}
            <div className={`border ${borderColor} ${cardBg} p-3 flex flex-col flex-1 min-h-0`}>
              <div className={`text-xs ${textSecondary} mb-2 flex items-center gap-2 shrink-0`}>
                <Activity className="size-3" />
                <span>카테고리별 분포</span>
              </div>
              <div className="flex-1 min-h-0">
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
              </div>
            </div>
          </div>

          {/* Right Column - Table and Chatbot */}
          <div className="col-span-8 flex flex-col gap-3 min-h-0">
            {/* Table */}
            <div className={`border ${borderColor} ${cardBg} flex flex-col h-[60%]`}>
              <div className={`p-3 border-b ${borderColor} shrink-0`}>
                <div className="flex items-center justify-between mb-3">
                <div className={`text-xs ${textSecondary} flex items-center gap-2`}>
                  <Shield className="size-3" />
                  <span>상세 검사 결과</span>
                  <span className={isDarkMode ? "text-gray-600" : "text-gray-400"}>
                    ({filteredVulnerabilities.length}개 항목)
                  </span>
                </div>

                {/* ✅ 오른쪽 버튼들 */}
                <div className="flex items-center gap-2">
                  <button
                    onClick={() => setIsRemediationOpen(true)}
                    disabled={false}
                    className={`px-3 py-2 rounded border 
                      border-orange-900/50 bg-orange-500/10 text-orange-500
                      hover:bg-orange-500/20 transition-colors
                      flex items-center justify-center gap-2 text-xs`}
                  >
                    <Play className="size-4" />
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



                  {vulnLoading && (
                    <div className="text-xs text-gray-400 px-1 pb-2">
                      불러오는 중...
                    </div>
                  )}

                  {vulnError && (
                    <div className="text-xs text-red-500 px-1 pb-2">
                      에러: {vulnError}
                    </div>
                  )}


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
                  <thead className={`sticky top-0 ${cardBg}`}>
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
                    {filteredVulnerabilities.map((vuln) => (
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
                            //onClick={() => setSelectedVuln(vuln)}
                            onClick={async () => {
                              if (!historyId) return;
                              setDetailLoading(true);
                              setDetailError(null);
                              try {
                                const hid = toDetailHistoryId(historyId);
                                const code = normalizeUCode(vuln.code);

                                const res = await fetch(`/api/v1/dashboard/${hid}/${code}`, {
                                  headers: { accept: "application/json" },
                                });
                                if (!res.ok) throw new Error(`API ${res.status}`);

                                const detail: Vulnerability = await res.json();
                                setSelectedVuln(detail); // ✅ 모달에 “상세 데이터”로 세팅
                              } catch (e: any) {
                                setDetailError(e?.message ?? "API error");
                                // 실패해도 일단 기존 데이터로 모달을 열고 싶으면 아래 주석 해제
                                // setSelectedVuln(vuln);
                              } finally {
                                setDetailLoading(false);
                              }
                            }}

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
              <SecurityChatbot isDarkMode={isDarkMode} vulnerabilities={vulnerabilities} />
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
      <Dialog open={selectedVuln !== null} onOpenChange={() => setSelectedVuln(null)}>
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
        serverName={currentServer?.id ?? "rocky9-server1"}   // ✅ 일단 임시값이라도 넣기
        items={remediationItems}
        stateByCode={remStateByCode}
        errorByCode={remErrorByCode}
        bulkRunning={bulkRunning}
        onRemediateAll={handleRemediateAll}
        onRemediateOne={handleRemediateOne}
        onOpenDetail={handleOpenDetailFromRemediation}
      />




    </div>
  );
}
