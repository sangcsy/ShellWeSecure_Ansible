from fastapi import APIRouter, Depends
from typing import List

from core.auth import get_current_user
from models.schemas import DashboardGlobalStats, HistoryItem, JobType
from services.data.history_repo import HistoryRepository

router = APIRouter(
    prefix="/api/v1",
    tags=["home"],
    dependencies=[Depends(get_current_user)],
)

history_repo = HistoryRepository()


@router.get("/home", response_model=List[HistoryItem])
def get_dashboard_history():
    """
    HOME 화면용 이력 카드 리스트 반환
    """
    return history_repo.get_all(job_type=JobType.SCAN)

@router.get("/home/stats", response_model=DashboardGlobalStats)
def get_dashboard_stats():
    """
    HOME 화면용 통계 정보 반환
    """
    return history_repo.get_global_stats()

@router.get("/home/history", response_model=List[HistoryItem])
def get_server_history():
    """
    특정 서버의 진단 이력 리스트 반환
    """
    return history_repo.get_latest_per_server()
