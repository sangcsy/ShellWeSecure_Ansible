from fastapi import APIRouter, HTTPException
from typing import List

# 서비스 로직 및 스키마 임포트
from services.data_loader import load_data_from_files, get_report_by_id, get_vulnerability_detail, calculate_history_statistics, calculate_category_stats
from models.schemas import HistoryItem, Vulnerability, HistoryStatistics, CategoryStat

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

@router.get("/dashboard/{history_id}/stats", response_model=HistoryStatistics)
def get_dashboard_stats(history_id: str):
    """
    [통계 위젯용] 특정 이력의 전체/긴급/취약/양호 카운트를 반환합니다.
    예: /dashboard/stats/H-rocky9-server1_2026-02-10
    """
    stats = calculate_history_statistics(history_id)
    
    # 데이터가 아예 없는 경우(Total=0) 404 처리를 할지, 그냥 0을 줄지 결정
    if stats.total == 0:
        # 파일이 실제로 없는 경우를 구분하려면 get_report_by_id 내부 로직 보강 필요하지만,
        # 여기서는 Total 0이면 데이터를 못 찾은 것으로 간주해 404 리턴 예시
        # raise HTTPException(status_code=404, detail="해당 이력 데이터를 찾을 수 없습니다.")
        pass # 일단 0으로 된 통계 리턴
        
    return stats

@router.get("/stats/{history_id}/category", response_model=List[CategoryStat])
def get_category_distribution(history_id: str):
    """
    [차트용] 특정 이력의 카테고리별(계정관리, 파일관리 등) 점검 현황 분포를 반환합니다.
    예: /dashboard/stats/H-rocky9-server1_2026-02-10/category
    """
    return calculate_category_stats(history_id)

@router.get("/dashboard/{history_id}/{code}", response_model=Vulnerability)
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