from fastapi import APIRouter, Depends, HTTPException
from typing import List

from core.auth import get_current_user
from models.schemas import Vulnerability, HistoryStatistics, CategoryStat
from services.data.results_repo import ResultRepository

router = APIRouter(
    prefix="/api/v1",
    tags=["dashboard"],
    dependencies=[Depends(get_current_user)],
)

result_repo = ResultRepository()


@router.get("/dashboard/{history_id}/all", response_model=List[Vulnerability])
def get_report_detail(history_id: str):
    """
    특정 History ID에 해당하는 전체 취약점 목록 조회
    """
    vulnerabilities = result_repo.get_all(history_id)
    return vulnerabilities


@router.get("/dashboard/{history_id}/stats", response_model=HistoryStatistics)
def get_history_stats(history_id: str):
    stats_dict = result_repo.get_stats(history_id)
    return stats_dict


@router.get("/dashboard/{history_id}/category", response_model=List[CategoryStat])
def get_category_distribution(history_id: str):
    category_stats = result_repo.get_category(history_id)
    return category_stats

@router.get("/stats/{history_id}/category", response_model=List[CategoryStat])
def get_category_distribution_legacy(history_id: str):
    """FE 구버전 경로 호환용"""
    category_stats = result_repo.get_category(history_id)
    return category_stats


@router.get("/dashboard/{history_id}/{code}", response_model=Vulnerability)
def get_specific_vulnerability_detail(history_id: str, code: str):
    detail = result_repo.get_code(history_id, code)
    if not detail:
        raise HTTPException(status_code=404, detail=f"Code '{code}' not found in history '{history_id}'")
    return detail
