"""
네이버 블로그 조회수 / 포스트 목록 조회 서비스
==============================================
네이버 블로그의 포스트 목록 및 특정 포스트 조회수를
내부 Web API / HTML 스크래핑으로 조회합니다.

인증: 네이버 세션 쿠키(NID_AUT, NID_SES)를 사용합니다.
      쿠키는 브라우저 개발자도구에서 추출하거나,
      NaverWebViewScreen(Flutter)으로 입력합니다.

참고: 게시(업로드) 기능은 이 파일에 포함되지 않습니다.
"""

import re
from typing import Any, Dict, List

import httpx
from bs4 import BeautifulSoup
from loguru import logger

_UA = (
    "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 "
    "(KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36"
)


# ─────────────────────────────────────────────
# 내부 Helper
# ─────────────────────────────────────────────

def _cookie_str_to_dict(cookie_str: str) -> Dict[str, str]:
    """'key=val; key2=val2' 형식의 쿠키 문자열을 dict로 변환."""
    out: Dict[str, str] = {}
    for part in cookie_str.split(";"):
        part = part.strip()
        if "=" in part:
            k, v = part.split("=", 1)
            out[k.strip()] = v.strip()
    return out


# ─────────────────────────────────────────────
# 조회수 조회
# ─────────────────────────────────────────────

async def get_blog_post_stats(
    blog_id: str,
    log_no: str,
    cookie_str: str,
) -> Dict[str, Any]:
    """
    네이버 블로그 특정 포스트의 조회수를 조회합니다.

    Args:
        blog_id:    네이버 블로그 ID (아이디)
        log_no:     포스트 번호 (URL: blog.naver.com/{id}/{log_no})
        cookie_str: 네이버 세션 쿠키 문자열 ('NID_AUT=xxx; NID_SES=yyy; ...')

    Returns:
        {
            "ok": bool,
            "log_no": str,
            "title": str,
            "view_count": int,
            "post_url": str,
            "published_at": str,
            "error": str | None
        }
    """
    cookies = _cookie_str_to_dict(cookie_str)
    post_url = f"https://blog.naver.com/{blog_id}/{log_no}"
    headers = {"User-Agent": _UA, "Referer": f"https://blog.naver.com/{blog_id}"}

    try:
        async with httpx.AsyncClient(timeout=20, follow_redirects=True) as _c:
            resp = await _c.get(post_url, headers=headers, cookies=cookies)

        if resp.status_code != 200:
            logger.warning(f"[NaverBlog] stats HTTP {resp.status_code} for logNo={log_no}")
            return {
                "ok": False, "log_no": log_no, "title": "", "view_count": 0,
                "post_url": post_url, "published_at": "", "error": f"HTTP {resp.status_code}",
            }

        html = resp.text

        # iframe 방식 포스트 처리 (mainFrame 내 HTML을 별도 요청)
        if "mainFrame" in html and "PostViewMain" not in html:
            iframe_url = (
                f"https://blog.naver.com/PostView.naver"
                f"?blogId={blog_id}&logNo={log_no}&redirect=Dlog&widgetTypeCall=true"
            )
            async with httpx.AsyncClient(timeout=20, follow_redirects=True) as _c:
                r2 = await _c.get(iframe_url, headers=headers, cookies=cookies)
            if r2.status_code == 200:
                html = r2.text

        soup = BeautifulSoup(html, "html.parser")

        # 제목 추출
        title = ""
        for mt in soup.find_all("meta", property="og:title"):
            title = (mt.get("content") or "").strip()
            if title:
                break
        if not title:
            t = soup.find("title")
            if t:
                title = t.get_text("", strip=True)

        # 조회수 추출 — 여러 선택자 시도
        view_count = 0
        for sel in [".se_viewCnt", ".pcol2", ".view_count"]:
            tag = soup.select_one(sel)
            if tag:
                raw = re.sub(r"[^\d]", "", tag.get_text("", strip=True))
                if raw:
                    view_count = int(raw)
                    break
        if view_count == 0:
            m = re.search(r'"viewCount"\s*:\s*(\d+)', html)
            if m:
                view_count = int(m.group(1))

        # 발행일 추출
        published_at = ""
        dt = soup.select_one(".se_publishDate, .date, time")
        if dt:
            published_at = (dt.get("datetime") or dt.get_text("", strip=True) or "").strip()
        if not published_at:
            m = re.search(r'"publishDate"\s*:\s*"([^"]+)"', html)
            if m:
                published_at = m.group(1)

        logger.info(f"[NaverBlog] stats: logNo={log_no}, view_count={view_count}, title={title!r}")
        return {
            "ok": True,
            "log_no": log_no,
            "title": title,
            "view_count": view_count,
            "post_url": post_url,
            "published_at": published_at,
            "error": None,
        }

    except Exception as e:
        logger.error(f"[NaverBlog] get_blog_post_stats 실패: {e}")
        return {
            "ok": False, "log_no": log_no, "title": "", "view_count": 0,
            "post_url": post_url, "published_at": "", "error": str(e),
        }


# ─────────────────────────────────────────────
# 포스트 목록 조회
# ─────────────────────────────────────────────

async def get_recent_posts(
    blog_id: str,
    cookie_str: str,
    limit: int = 10,
) -> Dict[str, Any]:
    """
    네이버 블로그의 최근 포스트 목록을 조회합니다.

    Args:
        blog_id:    네이버 블로그 ID
        cookie_str: 네이버 세션 쿠키 문자열
        limit:      조회할 포스트 수 (기본 10, 최대 50)

    Returns:
        {
            "ok": bool,
            "posts": [
                {"log_no", "title", "post_url", "thumbnail", "summary", "date"},
                ...
            ],
            "error": str | None
        }
    """
    cookies = _cookie_str_to_dict(cookie_str)
    headers = {"User-Agent": _UA, "Referer": f"https://blog.naver.com/{blog_id}"}

    try:
        # 1차: 내부 JSON API 시도
        api_url = (
            f"https://blog.naver.com/PostTitleListAsync.naver"
            f"?blogId={blog_id}&viewdate=&currentPage=1&categoryNo=&postListType=sy&isLoadMore=true"
        )
        async with httpx.AsyncClient(timeout=20) as _c:
            resp = await _c.get(api_url, headers=headers, cookies=cookies)

        posts: List[Dict[str, Any]] = []
        if resp.status_code == 200:
            try:
                data = resp.json()
                for item in (data.get("postList") or [])[:limit]:
                    log_no = str(item.get("logNo", "") or "").strip()
                    if not log_no:
                        continue
                    posts.append({
                        "log_no": log_no,
                        "title": str(item.get("title", "") or "").strip(),
                        "post_url": f"https://blog.naver.com/{blog_id}/{log_no}",
                        "thumbnail": str(item.get("thumbnailUrl", "") or "").strip(),
                        "summary": str(item.get("briefContents", "") or "").strip(),
                        "date": str(item.get("addDate", "") or "").strip(),
                    })
            except Exception:
                pass

        # 2차 fallback: 블로그 홈 HTML 파싱
        if not posts:
            async with httpx.AsyncClient(timeout=20, follow_redirects=True) as _c:
                hr = await _c.get(f"https://blog.naver.com/{blog_id}", headers=headers, cookies=cookies)
            if hr.status_code == 200:
                soup = BeautifulSoup(hr.text, "html.parser")
                for a in soup.select("a[href]"):
                    href = str(a.get("href", "")).strip()
                    m = re.search(rf"blog\.naver\.com/{re.escape(blog_id)}/(\d+)", href)
                    if m:
                        ln = m.group(1)
                        if any(p["log_no"] == ln for p in posts):
                            continue
                        posts.append({
                            "log_no": ln,
                            "title": a.get_text(" ", strip=True),
                            "post_url": f"https://blog.naver.com/{blog_id}/{ln}",
                            "thumbnail": "", "summary": "", "date": "",
                        })
                    if len(posts) >= limit:
                        break

        logger.info(f"[NaverBlog] get_recent_posts: blog_id={blog_id}, count={len(posts)}")
        return {"ok": True, "posts": posts, "error": None}

    except Exception as e:
        logger.error(f"[NaverBlog] get_recent_posts 실패: {e}")
        return {"ok": False, "posts": [], "error": str(e)}
