import pandas as pd
from pathlib import Path
import sys

CURRENT_FILE_PATH = Path(__file__).resolve()
BE_DIR = CURRENT_FILE_PATH.parents[2]
# print(BE_DIR)
if str(BE_DIR) not in sys.path:
    sys.path.append(str(BE_DIR))
    
from core.config import settings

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
        csv_path = settings.METADATA_UNIX_CSV

        if not csv_path.exists():
            print(f"⚠️ [Metadata] CSV 파일을 찾을 수 없습니다: {csv_path}")
            return

        try:
            # 1. 인코딩 감지 및 읽기
            try:
                df = pd.read_csv(csv_path, encoding='utf-8-sig')
            except UnicodeDecodeError:
                df = pd.read_csv(csv_path, encoding='cp949')

            # 2. 전처리 (컬럼명 공백 제거)
            df.columns = df.columns.str.strip()
            
            # 컬럼명 유효성 검사 (최소한 '항목코드'는 있어야 함)
            if '항목코드' not in df.columns:
                print("⚠️ [Metadata] CSV에 '항목코드' 컬럼이 없습니다.")
                return

            # 3. 데이터 정제 및 딕셔너리 변환
            df = df.fillna("")  # NaN 값을 빈 문자열로 변환
            
            # to_dict('index')는 { 'U-01': {'항목명': '...', '중요도': '상'}, ... } 형태
            self._data_map = df.set_index('항목코드').to_dict(orient='index')
            
            print(f"✅ [Metadata] 보안 가이드 {len(self._data_map)}개 항목 로드 완료")

        except Exception as e:
            print(f"❌ [Metadata] CSV 로드 중 오류 발생: {e}")

    def get_info(self, code: str) -> dict:
        """항목코드로 상세 정보를 조회 (O(1) 속도)"""
        # 데이터가 로드되지 않았으면 재시도
        if not self._data_map:
            self.load_data()
            
        return self._data_map.get(code, {})
    
if __name__ == "__main__":
    loader = MetadataLoader()
    # sample_code = "U-01"
    # info = loader.get_info(sample_code)
    # print(f"Metadata for {sample_code}: {info}")
    # print(BE_DIR)

    prev_type = ""
    for key in range(68):
        sample_code = "U-" + f"{key:02d}"
        info = loader.get_info(sample_code)
        if(info.get('항목 중요도') == "상"):
            print(f'"{sample_code}",', end=' ')
            
            if prev_type != "" and prev_type != info.get('분류'):
                print( f"# {prev_type}" )
            prev_type = info.get('분류')