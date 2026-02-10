from fastapi import APIRouter
from typing import List
from models.schemas import HistoryItem, Vulnerability, HomeStatus, Severity, VulnStatus

router = APIRouter(
    prefix="/api/v1",
    tags=["dashboard"]
)

# --- Mock Data (PDF 예시 데이터) ---
mock_history = [
    {
        "historyId": "H-20260209-001",
        "serverId": "server-01",
        "serverName": "Rocky9-01",
        "startedAt": "2026-02-09T18:42:10",
        "durationSec": 37,
        "status": HomeStatus.COMPLETED,
        "summary": {
            "total": 67,
            "vulnerable": 9,
            "critical": 2
        }
    }
]

mock_vulnerabilities = [
    {
        "id": "1",
        "code": "U-01",
        "title": "root 계정 원격 접속 제한",
        "severity": Severity.CRITICAL,
        "category": "계정 관리",
        "status": VulnStatus.VULNERABLE,
        "discoveredDate": "2024-02-01",
        "description": "root 계정의 원격 접속이 허용되어 있음",
        "currentState": "PermitRootLogin yes",
        "recommendedState": "PermitRootLogin no",
        "operationalMeaning": "시스템 최고 관리자 계정이 원격에서 접속 가능",
        "inspectionCode": "grep PermitRootLogin /etc/ssh/sshd_config"
    }
]

# --- Endpoints ---

@router.get("/history", response_model=List[HistoryItem])
def get_history():
    """홈 화면 점검 이력 조회"""
    return mock_history

@router.get("/vulnerabilities", response_model=List[Vulnerability])
def get_vulnerabilities():
    """대시보드 취약점 상세 조회"""
    return mock_vulnerabilities