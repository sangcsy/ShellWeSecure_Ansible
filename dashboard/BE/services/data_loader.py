import json
import sys
import uuid
from pathlib import Path
from typing import List, Tuple
from datetime import datetime

# --- 경로 설정 ---
CURRENT_FILE_PATH = Path(__file__).resolve()
BE_DIR = CURRENT_FILE_PATH.parent.parent
if str(BE_DIR) not in sys.path:
    sys.path.append(str(BE_DIR))
# ----------------

from models.schemas import HistoryItem, Vulnerability, HistorySummary, HistoryStatistics, CategoryStat
# [NEW] 메타데이터 로더 임포트
from services.metadata_loader import metadata_loader

# 데이터 파일 경로
BASE_DIR = BE_DIR.parent.parent
DATA_DIR = BASE_DIR / "docs" / "results"

def map_severity(korean_severity: str) -> str:
    """CSV의 '상/중/하'를 API 스펙의 'critical/high/medium/low'로 매핑"""
    mapping = {
        "상": "high",       # 혹은 critical
        "중": "medium",
        "하": "low"
    }
    return mapping.get(korean_severity, "low") # 기본값 low

def transform_raw_to_schema(file_name: str, raw_data: dict) -> Tuple[HistoryItem, List[Vulnerability]]:
    """
    Raw JSON + CSV Metadata -> API Schema 변환
    """
    vulnerability_list = []
    
    count_total = 0
    count_vulnerable = 0
    count_critical = 0

    raw_results = raw_data.get("RESULTS", [])
    timestamp = raw_data.get("TIMESTAMP", datetime.now().isoformat())
    
    for item in raw_results:
        code = item.get("CHECK_CODE", "UNKNOWN")
        raw_status = item.get("STATUS", "점검 불가")
        
        # [NEW] CSV에서 메타데이터 조회
        meta_info = metadata_loader.get_info(code)
        
        # 메타데이터에서 필드 추출 (없으면 기본값)
        title = meta_info.get("점검항목", f"{code} 점검 항목 (설명 없음)")
        category = meta_info.get("분류", "기타")
        severity_kor = meta_info.get("항목 중요도", "하")
        
        # 중요도 변환
        severity_val = map_severity(severity_kor)

        # 통계 집계
        count_total += 1
        if raw_status == "취약":
            count_vulnerable += 1
            if severity_val in ["critical", "high"]:
                count_critical += 1

        # 취약점 객체 생성
        vuln_obj = Vulnerability(
            id=str(uuid.uuid4()),
            code=code,
            title=title,                     # CSV "점검항목"
            severity=severity_val,           # CSV "항목 중요도" 변환
            category=category,               # CSV "분류"
            status=raw_status,
            discoveredDate=timestamp.split("T")[0],
            description=title,               # 상세 설명이 없으면 제목으로 대체
            currentState=item.get("CURRENT_STATE", ""),
            recommendedState="정보 없음",     # CSV에 있다면 meta_info.get("조치방안") 등으로 매핑 가능
            operationalMeaning="정보 없음",
            inspectionCode=""
        )
        vulnerability_list.append(vuln_obj)

    # History 객체 생성
    history_obj = HistoryItem(
        historyId=f"H-{file_name}",
        serverId=f"S-{raw_data.get('HOSTNAME', 'unknown')}",
        serverName=raw_data.get("HOSTNAME", "Unknown Server"),
        startedAt=timestamp,
        durationSec=0,
        status="완료",
        summary=HistorySummary(
            total=count_total,
            vulnerable=count_vulnerable,
            critical=count_critical
        )
    )

    return history_obj, vulnerability_list

def load_data_from_files() -> Tuple[List[HistoryItem], List[Vulnerability]]:
    history_list = []
    all_vulnerabilities = []

    if not DATA_DIR.exists():
        print(f"❌ 데이터 폴더 없음: {DATA_DIR}")
        return [], []

    json_files = list(DATA_DIR.glob("*.json"))
    
    for file_path in json_files:
        try:
            with open(file_path, "r", encoding="utf-8") as f:
                raw_data = json.load(f)
                
                if "RESULTS" in raw_data:
                    h_item, v_list = transform_raw_to_schema(file_path.stem, raw_data)
                    history_list.append(h_item)
                    all_vulnerabilities.extend(v_list)
                else:
                    print(f"⚠️ {file_path.name}: 결과 포맷이 맞지 않아 건너뜁니다.")
                    
        except Exception as e:
            print(f"❌ 파일 로드 에러 {file_path.name}: {e}")
            continue

    history_list.sort(key=lambda x: x.startedAt, reverse=True)
    return history_list, all_vulnerabilities

if __name__ == "__main__":
    print("🔄 데이터 변환 로더 테스트 (다중 파일)...")
    
    # 1. 모든 파일 로드
    h_list, v_list = load_data_from_files()
    
    print(f"\n📂 총 발견된 결과 파일: {len(h_list)}개")
    
    # 2. History 전체 리스트 출력 (JSON 배열 형태)
    if h_list:
        print("\n[검증] 전체 History List JSON 출력:")
        
        # 리스트 컴프리헨션으로 모든 객체를 dict로 변환
        all_data = [item.model_dump() for item in h_list]
        
        # 전체 리스트를 JSON으로 변환하여 출력
        print(json.dumps(all_data, indent=4, ensure_ascii=False))
        
    else:
        print("❌ 데이터가 없습니다.")

def get_report_by_id(history_id: str) -> List[Vulnerability]:
    """
    특정 History ID(예: H-rocky9-server1_2026-02-10)에 해당하는 
    파일만 찾아서 취약점 리스트를 반환합니다.
    """
    # 1. ID 포맷에서 파일명 추출 (H- 접두사 제거)
    if history_id.startswith("H-"):
        target_filename = history_id[2:]  # "H-" 이후가 파일명
    else:
        target_filename = history_id

    # 2. 파일 경로 구성
    target_file_path = DATA_DIR / f"{target_filename}.json"

    # 3. 파일 존재 여부 확인
    if not target_file_path.exists():
        print(f"❌ 해당 ID의 파일을 찾을 수 없음: {target_file_path}")
        return []

    try:
        with open(target_file_path, "r", encoding="utf-8") as f:
            raw_data = json.load(f)
            
            # 변환 로직 재사용 (파일명, Raw데이터)
            _, v_list = transform_raw_to_schema(target_filename, raw_data)
            return v_list

    except Exception as e:
        print(f"❌ 파일 읽기 실패 ({history_id}): {e}")
        return []

def get_vulnerability_detail(history_id: str, code: str) -> Vulnerability:
    """
    특정 이력(history_id) 내의 특정 점검 코드(code) 상세 정보를 반환합니다.
    """
    # 1. 해당 history_id의 모든 결과 가져오기
    vulnerabilities = get_report_by_id(history_id)
    
    # 2. 코드(U-01 등)가 일치하는 첫 번째 항목 찾기
    detail = next((v for v in vulnerabilities if v.code == code), None)
    
    return detail

def calculate_history_statistics(history_id: str) -> HistoryStatistics:
    """
    특정 History ID의 진단 결과를 분석하여 통계(전체/긴급/취약/양호)를 반환합니다.
    """
    # 1. 해당 ID의 모든 진단 결과 가져오기 (기존 함수 재사용)
    vulnerabilities = get_report_by_id(history_id)
    
    if not vulnerabilities:
        # 데이터가 없으면 0으로 채워서 반환
        return HistoryStatistics(
            historyId=history_id,
            total=0,
            critical=0,
            vulnerable=0,
            good=0
        )

    # 2. 카운트 계산
    count_total = len(vulnerabilities)
    count_vulnerable = 0
    count_critical = 0
    count_good = 0

    for item in vulnerabilities:
        # 상태 확인 (양호 vs 취약)
        if item.status == "양호":
            count_good += 1
        elif item.status == "취약":
            count_vulnerable += 1
            # 중요도 확인 (상/critical/high 인 경우)
            # CSV 매핑 로직에서 'high'로 변환했으므로 이를 체크
            if item.severity in ["critical", "high", "상"]:
                count_critical += 1
        else:
            # "점검 불가" 등의 상태는 Total에는 포함되지만 Good/Vuln에는 안 들어갈 수 있음
            # 필요 시 기타 카운트로 처리 가능
            pass

    # 3. 결과 객체 생성 및 반환
    return HistoryStatistics(
        historyId=history_id,
        total=count_total,
        critical=count_critical,
        vulnerable=count_vulnerable,
        good=count_good
    )

def calculate_category_stats(history_id: str) -> List[CategoryStat]:
    """
    특정 이력의 취약점 데이터를 카테고리별로 그룹화하여 통계를 반환합니다.
    """
    # 1. 데이터 가져오기
    vulnerabilities = get_report_by_id(history_id)
    
    if not vulnerabilities:
        return []

    # 2. 카테고리별 집계용 딕셔너리 생성
    # 구조: { "계정 관리": {"total": 0, "vuln": 0, "good": 0}, ... }
    stats_map = {}

    for item in vulnerabilities:
        # 카테고리가 없으면 '기타'로 분류
        cat = item.category if item.category else "기타"
        
        if cat not in stats_map:
            stats_map[cat] = {"total": 0, "vulnerable": 0, "good": 0}
        
        # 카운트 증가
        stats_map[cat]["total"] += 1
        
        if item.status == "취약":
            stats_map[cat]["vulnerable"] += 1
        elif item.status == "양호":
            stats_map[cat]["good"] += 1
    
    # 3. 리스트 형태로 변환 (API 반환용)
    result_list = []
    for cat_name, counts in stats_map.items():
        stat_obj = CategoryStat(
            category=cat_name,
            total=counts["total"],
            vulnerable=counts["vulnerable"],
            good=counts["good"]
        )
        result_list.append(stat_obj)
    
    # (선택) 카테고리 이름순 정렬
    result_list.sort(key=lambda x: x.category)
    
    return result_list