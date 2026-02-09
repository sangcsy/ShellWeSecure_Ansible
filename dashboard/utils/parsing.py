import pandas as pd
import json
import os

# Unix 서버 파일 경로 상수 지정
UNIX_FILE_PATH = "../../docs/requirements/UNIX.csv"

def search_unix_item(target_code):
    """
    Unix 서버 점검 항목 파일만 단독으로 읽어 빠르게 검색합니다.
    """
    # 1. 파일 존재 여부 확인
    if not os.path.exists(UNIX_FILE_PATH):
        return json.dumps({"error": f"파일을 찾을 수 없습니다: {UNIX_FILE_PATH}"}, ensure_ascii=False)

    try:
        # 2. CSV 파일 읽기 (인코딩 자동 감지 로직 추가)
        try:
            # 먼저 utf-8로 시도 (리눅스/맥 표준)
            df = pd.read_csv(UNIX_FILE_PATH, encoding='utf-8')
        except UnicodeDecodeError:
            # 실패 시 cp949로 재시도 (윈도우/엑셀 표준)
            df = pd.read_csv(UNIX_FILE_PATH, encoding='cp949')
        
        # 3. 데이터 전처리
        # 컬럼명 앞뒤 공백 제거
        df.columns = df.columns.str.strip()
        
        # '항목코드' 컬럼이 있는지 검증
        if '항목코드' not in df.columns:
            return json.dumps({"error": "데이터에 '항목코드' 컬럼이 존재하지 않습니다."}, ensure_ascii=False)

        # 4. 검색 (Boolean Indexing)
        result_df = df[df['항목코드'] == target_code]

        # 결과가 없는 경우 처리
        if result_df.empty:
            return json.dumps({"message": f"항목코드 '{target_code}'에 대한 검색 결과가 없습니다."}, ensure_ascii=False, indent=4)

        # 5. JSON 변환 및 반환
        # 대괄호([]) 없이 단일 객체({})로 출력하기 위해 첫 번째 결과만 dict로 변환 후 JSON 생성
        return json.dumps(result_df.iloc[0].to_dict(), ensure_ascii=False, indent=4)

    except Exception as e:
        return json.dumps({"error": f"처리 중 오류 발생: {str(e)}"}, ensure_ascii=False)

# --- 실행부 ---
if __name__ == "__main__":
    print(f"--- Unix 서버 보안 항목 검색기 (대상 파일: {UNIX_FILE_PATH}) ---")
    
    # 사용자 입력
    input_code = input("검색할 항목코드를 입력하세요 (예: U-01): ").strip()

    # 검색 실행
    result_json = search_unix_item(input_code)
    
    # 결과 출력
    print("\n[검색 결과]")
    print(result_json)