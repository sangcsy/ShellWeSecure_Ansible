import pandas as pd
import os
import sys
from pathlib import Path

# 경로 설정
CURRENT_FILE_PATH = Path(__file__).resolve()
BE_DIR = CURRENT_FILE_PATH.parent.parent
# CSV 파일 위치: dashboard/docs/requirements/UNIX.csv
CSV_PATH = BE_DIR.parent.parent / "docs" / "requirements" / "UNIX.csv"

class MetadataLoader:
    _instance = None
    _data_map = {}

    def __new__(cls):
        """싱글톤 패턴: 인스턴스가 하나만 생성되도록 함"""
        if cls._instance is None:
            cls._instance = super(MetadataLoader, cls).__new__(cls)
            cls._instance.load_data()
        return cls._instance

    def load_data(self):
        """CSV 파일을 읽어서 메모리(Dict)에 적재"""
        if not CSV_PATH.exists():
            print(f"⚠️ [Metadata] CSV 파일을 찾을 수 없습니다: {CSV_PATH}")
            return

        try:
            # 1. 인코딩 감지 및 읽기 (사용자 코드 반영)
            try:
                df = pd.read_csv(CSV_PATH, encoding='utf-8')
            except UnicodeDecodeError:
                df = pd.read_csv(CSV_PATH, encoding='cp949')

            # 2. 전처리
            df.columns = df.columns.str.strip()
            
            if '항목코드' not in df.columns:
                print("⚠️ [Metadata] CSV에 '항목코드' 컬럼이 없습니다.")
                return

            # 3. 검색 속도 향상을 위해 '항목코드'를 Key로 하는 딕셔너리로 변환
            # 예: {'U-01': {'분류': '계정관리', '점검항목': 'root...', ...}, ...}
            df = df.fillna("") # NaN 값을 빈 문자열로 변환
            self._data_map = df.set_index('항목코드').to_dict(orient='index')
            
            print(f"✅ [Metadata] 보안 가이드 {len(self._data_map)}개 항목 로드 완료 ({CSV_PATH.name})")

        except Exception as e:
            print(f"❌ [Metadata] CSV 로드 중 오류 발생: {e}")

    def get_info(self, code: str) -> dict:
        """항목코드로 상세 정보를 조회 (O(1) 속도)"""
        return self._data_map.get(code, {})

# 전역 인스턴스 생성 (import 시점에 자동 로드)
metadata_loader = MetadataLoader()