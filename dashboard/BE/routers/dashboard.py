from fastapi import APIRouter
from typing import List

# 서비스 로직 및 스키마 임포트
from services.data_loader import load_data_from_files
from models.schemas import HistoryItem, Vulnerability

# 라우터 설정 (prefix를 설정했으므로 URL은 /dashboard/history 형태가 됨)
router = APIRouter(
    prefix="/api/v1",
    tags=["dashboard"]
)

@router.get("/dashboard", response_model=List[HistoryItem])
def get_dashboard_history():
    """
    [HOME 화면용]
    점검 이력 목록(History Cards)을 반환합니다.
    """
    # 들여쓰기 주의 (4칸)
    history_list, _ = load_data_from_files()
    return history_list

@router.get("/dashboard/all", response_model=List[Vulnerability])
def get_all_vulnerabilities():
    """
    [상세 화면용 - 전체]
    모든 취약점 상세 데이터를 반환합니다.
    """
    _, vulnerability_list = load_data_from_files()
    return vulnerability_list

@router.get("/dashboard/{history_id}", response_model=List[Vulnerability])
def get_report_detail(history_id: str):
    """
    [상세 화면용 - 특정 이력]
    특정 History ID에 해당하는 취약점만 필터링해서 반환합니다.
    """
    # 1. 전체 데이터 로드
    _, all_vulns = load_data_from_files()
    
    # 2. (임시) 전체 데이터 반환 
    # 실제로는 여기서 history_id로 필터링 로직이 들어갑니다.
    # 현재는 파일 기반이라 전체를 리턴하지만, 추후 필터링을 추가할 수 있습니다.
    return all_vulns