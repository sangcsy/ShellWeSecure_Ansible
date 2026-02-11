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

from models.schemas import HistoryItem, Vulnerability, HistorySummary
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