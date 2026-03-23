"""
네이버 블로그 조회수 기능 — FastAPI 라우터
==========================================
조회수 확인 + 포스트 목록 조회 엔드포인트.

엔드포인트:
  POST   /api/v1/naver/auth/cookie         - 쿠키 저장 (네이버 연동)
  GET    /api/v1/naver/auth/check          - 연동 상태 확인
  DELETE /api/v1/naver/auth/{user_id}      - 연동 해제
  GET    /api/v1/naver/blog/posts          - 최근 포스트 목록
  GET    /api/v1/naver/blog/stats/{log_no} - 특정 포스트 조회수

참고: 게시(publish) 기능은 포함되지 않습니다.
"""

import os
from datetime import datetime
from typing import List, Optional

from fastapi import APIRouter, HTTPException, Query, status
from pydantic import BaseModel
from loguru import logger

from naver_blog_service import get_blog_post_stats, get_recent_posts

router = APIRouter()

# ─────────────────────────────────────────────
# Firestore 클라이언트 (선택적 — 없으면 메모리 딕셔너리 사용)
# ─────────────────────────────────────────────

_MEMORY_STORE: dict = {}   # Firestore 없는 환경용 인메모리 임시 저장소


def _get_user_tokens(user_id: str) -> dict:
    """사용자 토큰을 가져옵니다. Firestore 또는 메모리 저장소에서 조회."""
    # Firestore 사용 가능한 경우
    firestore_project = os.getenv("GOOGLE_CLOUD_PROJECT", "")
    if firestore_project:
        try:
            from google.cloud import firestore
            db = firestore.Client()
            doc = db.collection("users").document(user_id).get()
            if not doc.exists:
                raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="사용자를 찾을 수 없습니다.")
            return (doc.to_dict() or {}).get("tokens", {})
        except ImportError:
            pass
        except HTTPException:
            raise

    # 메모리 저장소 fallback
    user_data = _MEMORY_STORE.get(user_id, {})
    return user_data.get("tokens", {})


def _save_user_tokens(user_id: str, token_updates: dict) -> None:
    """사용자 토큰을 저장합니다. Firestore 또는 메모리 저장소에 저장."""
    firestore_project = os.getenv("GOOGLE_CLOUD_PROJECT", "")
    if firestore_project:
        try:
            from google.cloud import firestore
            db = firestore.Client()
            db.collection("users").document(user_id).set(
                {"tokens": token_updates}, merge=True
            )
            return
        except ImportError:
            pass

    # 메모리 저장소 fallback
    if user_id not in _MEMORY_STORE:
        _MEMORY_STORE[user_id] = {"tokens": {}}
    _MEMORY_STORE[user_id]["tokens"].update(token_updates)


def _get_naver_tokens(user_id: str) -> dict:
    """Firestore(또는 메모리)에서 네이버 연동 쿠키/blog_id를 조회합니다."""
    tokens = _get_user_tokens(user_id)
    cookie_str = tokens.get("naver_cookie_str", "")
    blog_id = tokens.get("naver_blog_id", "")

    if not cookie_str or not blog_id:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="네이버 블로그가 연동되지 않았습니다. 먼저 /api/v1/naver/auth/cookie로 쿠키를 등록해주세요.",
        )
    return {"cookie_str": cookie_str, "blog_id": blog_id}


# ─────────────────────────────────────────────
# 요청/응답 모델
# ─────────────────────────────────────────────

class NaverCookieRequest(BaseModel):
    user_id: str
    cookie_str: str       # "NID_AUT=xxx; NID_SES=yyy; ..."
    blog_id: str          # 네이버 블로그 ID (아이디)


class NaverCookieResponse(BaseModel):
    success: bool
    message: str


class NaverAuthCheckResponse(BaseModel):
    is_connected: bool
    blog_id: Optional[str] = None
    saved_at: Optional[str] = None


class NaverPostItem(BaseModel):
    log_no: str
    title: str
    post_url: str
    thumbnail: str = ""
    summary: str = ""
    date: str = ""


class NaverPostsResponse(BaseModel):
    ok: bool
    posts: List[NaverPostItem]
    error: Optional[str] = None


class NaverStatsResponse(BaseModel):
    ok: bool
    log_no: str
    title: str
    view_count: int
    post_url: str
    published_at: str
    error: Optional[str] = None


# ─────────────────────────────────────────────
# 인증 엔드포인트
# ─────────────────────────────────────────────

@router.post("/naver/auth/cookie", response_model=NaverCookieResponse)
async def save_naver_cookie(request: NaverCookieRequest):
    """
    네이버 로그인 세션 쿠키를 저장합니다.

    Flutter NaverWebViewScreen에서 추출한 NID_AUT, NID_SES 쿠키를 전달하세요.
    """
    if not request.cookie_str.strip():
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="cookie_str이 비어있습니다. NID_AUT와 NID_SES가 포함되어야 합니다.",
        )
    if "NID_AUT" not in request.cookie_str and "NID_SES" not in request.cookie_str:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="cookie_str에 NID_AUT 또는 NID_SES가 없습니다.",
        )

    try:
        _save_user_tokens(request.user_id, {
            "naver_cookie_str": request.cookie_str,
            "naver_blog_id": request.blog_id,
            "naver_cookie_saved_at": datetime.utcnow().isoformat(),
        })
        logger.info(f"[Naver] 쿠키 저장 완료 (User: {request.user_id}, Blog: {request.blog_id})")
        return NaverCookieResponse(success=True, message="네이버 블로그 연동이 완료되었습니다.")

    except HTTPException:
        raise
    except Exception as e:
        logger.error(f"[Naver] 쿠키 저장 실패: {e}")
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail=f"쿠키 저장 중 오류: {str(e)}",
        )


@router.get("/naver/auth/check", response_model=NaverAuthCheckResponse)
async def check_naver_connection(user_id: str = Query(..., description="사용자 ID")):
    """네이버 블로그 연동 상태를 확인합니다."""
    try:
        tokens = _get_user_tokens(user_id)
        cookie_str = tokens.get("naver_cookie_str", "")
        blog_id = tokens.get("naver_blog_id", "")
        saved_at = tokens.get("naver_cookie_saved_at", "")
        is_connected = bool(cookie_str and blog_id)
        return NaverAuthCheckResponse(
            is_connected=is_connected,
            blog_id=blog_id if is_connected else None,
            saved_at=saved_at if is_connected else None,
        )
    except Exception as e:
        logger.error(f"[Naver] 연동 확인 실패: {e}")
        return NaverAuthCheckResponse(is_connected=False)


@router.delete("/naver/auth/{user_id}", response_model=NaverCookieResponse)
async def disconnect_naver(user_id: str):
    """네이버 블로그 연동을 해제합니다."""
    try:
        firestore_project = os.getenv("GOOGLE_CLOUD_PROJECT", "")
        if firestore_project:
            try:
                from google.cloud import firestore
                from google.cloud.firestore import DELETE_FIELD
                db = firestore.Client()
                db.collection("users").document(user_id).update({
                    "tokens.naver_cookie_str": DELETE_FIELD,
                    "tokens.naver_blog_id": DELETE_FIELD,
                    "tokens.naver_cookie_saved_at": DELETE_FIELD,
                })
            except ImportError:
                pass
        else:
            # 메모리 저장소에서 삭제
            if user_id in _MEMORY_STORE:
                for key in ["naver_cookie_str", "naver_blog_id", "naver_cookie_saved_at"]:
                    _MEMORY_STORE[user_id].get("tokens", {}).pop(key, None)

        logger.info(f"[Naver] 연동 해제 완료 (User: {user_id})")
        return NaverCookieResponse(success=True, message="네이버 블로그 연동이 해제되었습니다.")

    except HTTPException:
        raise
    except Exception as e:
        logger.error(f"[Naver] 연동 해제 실패: {e}")
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail=f"연동 해제 중 오류: {str(e)}",
        )


# ─────────────────────────────────────────────
# 블로그 조회 엔드포인트
# ─────────────────────────────────────────────

@router.get("/naver/blog/posts", response_model=NaverPostsResponse)
async def list_recent_posts(
    user_id: str = Query(..., description="사용자 ID"),
    limit: int = Query(10, ge=1, le=50, description="조회할 포스트 수"),
):
    """네이버 블로그의 최근 포스트 목록을 조회합니다."""
    try:
        tokens = _get_naver_tokens(user_id)
        result = await get_recent_posts(
            blog_id=tokens["blog_id"],
            cookie_str=tokens["cookie_str"],
            limit=limit,
        )
        return NaverPostsResponse(
            ok=result.get("ok", False),
            posts=[NaverPostItem(**p) for p in result.get("posts", [])],
            error=result.get("error"),
        )
    except HTTPException:
        raise
    except Exception as e:
        logger.error(f"[Naver] 포스트 목록 조회 오류: {e}")
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail=f"포스트 목록 조회 오류: {str(e)}",
        )


@router.get("/naver/blog/stats/{log_no}", response_model=NaverStatsResponse)
async def get_post_stats(
    log_no: str,
    user_id: str = Query(..., description="사용자 ID"),
):
    """
    네이버 블로그 특정 포스트의 조회수를 조회합니다.

    log_no: 포스트 번호 (URL에서 확인: blog.naver.com/{블로그ID}/[log_no])
    """
    try:
        tokens = _get_naver_tokens(user_id)
        result = await get_blog_post_stats(
            blog_id=tokens["blog_id"],
            log_no=log_no,
            cookie_str=tokens["cookie_str"],
        )
        return NaverStatsResponse(
            ok=result.get("ok", False),
            log_no=result.get("log_no", log_no),
            title=result.get("title", ""),
            view_count=result.get("view_count", 0),
            post_url=result.get("post_url", ""),
            published_at=result.get("published_at", ""),
            error=result.get("error"),
        )
    except HTTPException:
        raise
    except Exception as e:
        logger.error(f"[Naver] 조회수 조회 오류: {e}")
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail=f"조회수 조회 오류: {str(e)}",
        )
