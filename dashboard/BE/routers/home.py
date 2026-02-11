from fastapi import APIRouter
from typing import List

# 서비스 로직 및 스키마 임포트
from services.data_loader import load_data_from_files
from models.schemas import HistoryItem, Vulnerability

# 라우터 설정 (prefix를 설정했으므로 URL은 /dashboard/history 형태가 됨)
router = APIRouter(
    prefix="/api/v1",
    tags=["home"]
)

@router.get("/home", response_model=List[HistoryItem])
def get_dashboard_history():
    """
    [HOME 화면용]
    점검 이력 목록(History Cards)을 반환합니다.
    """
    # 들여쓰기 주의 (4칸)
    history_list, _ = load_data_from_files()
    return history_list