from pydantic import BaseModel, Field
from typing import Any, List, Optional
from enum import Enum

# --- Enums (PDF의 Enum 정의 반영) ---
class HomeStatus(str, Enum):
    SUCCESS = "완료"
    RUNNING = "진행중"
    FAILED = "실패"

class Severity(str, Enum):
    HIGH = "high"
    MEDIUM = "medium"
    LOW = "low"
    NONE = "none"

class VulnStatus(str, Enum):
    SAFE = "양호"
    VULNERABLE = "취약"
    MANUAL_CHECK = "수동 확인 필요"
    IMPOSSIBLE = "점검 불가"
    SCRIPT_NOT_FOUND = "SCRIPT_NOT_FOUND"

class JobType(str, Enum):
    SCAN = "SCAN"       # 일반 진단
    ACTION = "ACTION"   # 조치 (및 이행점검)

# 진행률 정보를 담는 모델
class ActionProgress(BaseModel):
    current: int
    total: int
    percent: float

# 최종 응답 모델
class ActionStatusResponse(BaseModel):
    historyId: str
    status: str          # RUNNING, COMPLETED, FAIL
    serverName: str
    progress: ActionProgress
    results: List[Any] = [] # 현재까지 완료된 조치 결과 리스트


class ActionRecentSession(BaseModel):
    historyId: str
    serverName: str
    startedAt: str
    durationSec: int = 0
    status: str
    targetCount: int = 0
    completedCount: int = 0
    successCount: int = 0
    failedCount: int = 0
    rollbackCount: int = 0
    requestedCodes: List[str] = Field(default_factory=list)
    rollbackReady: bool = False
    rollbackReason: str = ""


class ActionRollbackRequest(BaseModel):
    action_history_id: str = Field(..., alias="actionHistoryId")
    server_name: Optional[str] = Field(default=None, alias="serverName")

    class Config:
        populate_by_name = True


class ActionRollbackResponse(BaseModel):
    status: str
    actionHistoryId: str
    rollbackHistoryId: Optional[str] = None
    serverName: str
    message: str

# --- Home Schema (페이지 1) ---
class HistorySummary(BaseModel):
    total: int
    vulnerable: int
    critical: int

class HistoryItem(BaseModel):
    historyId: str
    serverName: str
    displayName: str = ""
    jobType: JobType = JobType.SCAN
    startedAt: str
    durationSec: int
    status: HomeStatus
    summary: HistorySummary

class DashboardGlobalStats(BaseModel):
    totalHistory: int = Field(0, description="전체 진단 기록 수")
    successCount: int = Field(0, description="정상 종료(완료) 수")
    runningCount: int = Field(0, description="스캔 실행(진행중) 수")
    failCount: int    = Field(0, description="오류/중단(실패) 수")
    
    class Config:
        populate_by_name = True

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
    historyId: str = Field(..., alias="history_id")     # 이력 ID
    total: int          # 전체 점검 항목 수
    critical: int       # 긴급(상) 취약 항목 수
    vulnerable: int     # 취약 항목 수 (긴급 포함)
    good: int           # 양호 항목 수
    
    class Config:
        populate_by_name = True

class CategoryStat(BaseModel):
    category: str       # 카테고리 명 (예: 계정 관리)
    total: int          # 해당 카테고리 전체 항목 수
    vulnerable: int     # 취약 항목 수
    good: int           # 양호 항목 수


# ansible 스키마
class ActionRequest(BaseModel):
    target_codes: List[str]  # 예: ["U-01", "U-02"]
    
# [Sub Model] 결과 리스트 내부의 개별 항목
class AnsibleScanResultItem(BaseModel):
    check_code: str    = Field(..., alias="CHECK_CODE")
    current_state: str = Field(..., alias="CURRENT_STATE")
    status: str        = Field(..., alias="STATUS")

    class Config:
        populate_by_name = True

# [Main Model] Ansible이 보내주는 전체 JSON 구조
class AnsibleResultPayload(BaseModel):
    status: str = Field(..., alias="STATUS")
    check_count: int = Field(..., alias="CHECK_COUNT")
    hostname: str    = Field(..., alias="HOSTNAME")
    os_type: str     = Field(..., alias="OS_TYPE")
    os_version: str  = Field(..., alias="OS_VERSION")
    timestamp: str   = Field(..., alias="TIMESTAMP")
    
    # 리스트 내부 아이템도 위에서 정의한 모델을 따름
    results: List[AnsibleScanResultItem] = Field(..., alias="RESULTS")

    class Config:
        populate_by_name = True

class AnsibleScriptPayload(BaseModel):
    status: str = Field(..., alias="STATUS")
    result: AnsibleScanResultItem

    class Config:
        populate_by_name = True

class AnsibleTaskResult(BaseModel):
    # Ansible에서 보내주는 개별 항목 결과
    check_code: str    = Field(..., alias="CHECK_CODE")
    status: str        = Field(..., alias="STATUS")        # "조치완료", "실패" 등
    current_state: str = Field("", alias="CURRENT_STATE")  # "설정 변경됨: yes"
    timestamp: str     = Field("", alias="TIMESTAMP")
    results: List[Any] = Field(default_factory=list, alias="RESULTS")
    
    class Config:
        populate_by_name = True
