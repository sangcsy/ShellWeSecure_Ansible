from fastapi import APIRouter, HTTPException
from typing import List

# 서비스 로직 및 스키마 임포트
from services.data_loader import load_data_from_files, get_report_by_id, get_vulnerability_detail
from models.schemas import HistoryItem, Vulnerability

# 라우터 설정 (prefix를 설정했으므로 URL은 /dashboard/history 형태가 됨)
router = APIRouter(
    prefix="/api/v1",
    tags=["dashboard"]
)

@router.get("/dashboard/{history_id}/all", response_model=List[Vulnerability])
def get_report_detail(history_id: str):
    """
    [상세 화면] 특정 History ID에 해당하는 진단 결과만 조회
    예: /dashboard/report/H-rocky9-server1_2026-02-10
    """
    # 1. 해당 ID의 파일만 읽어서 결과 가져오기
    vulnerabilities = get_report_by_id(history_id)
    
    # 2. 결과가 없으면 404 에러 처리 (선택사항)
    if not vulnerabilities:
        pass 
        
    return vulnerabilities

@router.get("/report/{history_id}/{code}", response_model=Vulnerability)
def get_specific_vulnerability_detail(history_id: str, code: str):
    """
    [항목 상세 화면] 특정 이력 내 특정 점검 항목의 상세 정보 조회
    예: /dashboard/report/H-rocky9-server1_2026-02-10/U-01
    """
    detail = get_vulnerability_detail(history_id, code)
    
    if not detail:
        raise HTTPException(
            status_code=404, 
            detail=f"항목 {code}을(를) {history_id}에서 찾을 수 없습니다."
        )
        
    return detail