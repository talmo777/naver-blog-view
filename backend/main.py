"""
네이버 블로그 조회수 기능 — FastAPI 메인 진입점
================================================
독립 실행 가능한 최소 FastAPI 서버.

실행 방법:
    pip install -r requirements.txt
    uvicorn main:app --reload --port 8000

API 문서:
    http://localhost:8000/docs
"""

from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware

from naver_router import router

app = FastAPI(
    title="네이버 블로그 조회수 API",
    description="네이버 블로그 포스트 목록 및 조회수를 확인하는 API",
    version="1.0.0",
)

# CORS — Flutter 앱 또는 로컬 테스트를 위해 전체 허용
app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)

# 라우터 등록
app.include_router(router, prefix="/api/v1")


@app.get("/")
async def root():
    return {
        "service": "네이버 블로그 조회수 API",
        "version": "1.0.0",
        "docs": "/docs",
        "endpoints": [
            "POST   /api/v1/naver/auth/cookie         - 쿠키 저장",
            "GET    /api/v1/naver/auth/check          - 연동 상태 확인",
            "DELETE /api/v1/naver/auth/{user_id}      - 연동 해제",
            "GET    /api/v1/naver/blog/posts          - 포스트 목록",
            "GET    /api/v1/naver/blog/stats/{log_no} - 조회수 조회",
        ],
    }
