from pydantic import BaseModel
from typing import List
from enum import Enum

# --- Enums (PDF의 Enum 정의 반영) ---
class HomeStatus(str, Enum):
    COMPLETED = "완료"
    IN_PROGRESS = "진행중"
    FAILED = "실패"

class Severity(str, Enum):
    CRITICAL = "critical"
    HIGH = "high"
    MEDIUM = "medium"
    LOW = "low"

class VulnStatus(str, Enum):
    SAFE = "양호"
    VULNERABLE = "취약"
    MANUAL_CHECK = "수동 확인 필요"
    IMPOSSIBLE = "점검 불가"
    SCRIPT_NOT_FOUND = "SCRIPT_NOT_FOUND"

# --- Home Schema (페이지 1) ---
class HistorySummary(BaseModel):
    total: int
    vulnerable: int
    critical: int

class HistoryItem(BaseModel):
    historyId: str
    serverId: str
    serverName: str
    startedAt: str
    durationSec: int
    status: HomeStatus
    summary: HistorySummary

# --- Dashboard Schema (페이지 1, 2) ---
class Vulnerability(BaseModel):
    id: str
    code: str
    title: str
    severity: Severity
    category: str
    status: VulnStatus
    discoveredDate: str
    description: str
    currentState: str
    recommendedState: str
    operationalMeaning: str  # PDF의 'operational Meaning'
    inspectionCode: str

class HistoryStatistics(BaseModel):
    historyId: str      # 이력 ID
    total: int          # 전체 점검 항목 수
    critical: int       # 긴급(상) 취약 항목 수
    vulnerable: int     # 취약 항목 수 (긴급 포함)
    good: int           # 양호 항목 수

class CategoryStat(BaseModel):
    category: str       # 카테고리 명 (예: 계정 관리)
    total: int          # 해당 카테고리 전체 항목 수
    vulnerable: int     # 취약 항목 수
    good: int           # 양호 항목 수