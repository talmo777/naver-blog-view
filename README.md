# 네이버 블로그 조회수 기능

> **makit-main** 프로젝트에서 분리된 코드입니다.
> 담당: 네이버 블로그 포스트 목록 조회 + 조회수 확인 기능

---

## 폴더 구조

```
조회수기능/
├── backend/                         # Python FastAPI 백엔드
│   ├── main.py                      # 서버 진입점
│   ├── naver_router.py              # API 엔드포인트
│   ├── naver_blog_service.py        # 스크래핑 서비스
│   ├── requirements.txt             # 의존성
│   └── .env.example                 # 환경변수 가이드
└── flutter/                         # Flutter 화면 코드
    ├── naver_blog_screen.dart       # 포스트 목록 + 조회수 UI
    └── naver_webview_screen.dart    # 네이버 쿠키 연동 화면
```

---

## 백엔드 실행 방법

```bash
cd backend

# 1. 가상환경 생성 (선택)
python -m venv venv
venv\Scripts\activate    # Windows

# 2. 의존성 설치
pip install -r requirements.txt

# 3. 환경변수 설정 (Firestore 없으면 건너뛰어도 됨)
copy .env.example .env

# 4. 서버 실행
uvicorn main:app --reload --port 8000
```

실행 후 API 문서: http://localhost:8000/docs

---

## API 엔드포인트

| Method | Path | 설명 |
|--------|------|------|
| `POST` | `/api/v1/naver/auth/cookie` | 쿠키 저장 (연동) |
| `GET` | `/api/v1/naver/auth/check` | 연동 상태 확인 |
| `DELETE` | `/api/v1/naver/auth/{user_id}` | 연동 해제 |
| `GET` | `/api/v1/naver/blog/posts` | 포스트 목록 조회 |
| `GET` | `/api/v1/naver/blog/stats/{log_no}` | 조회수 조회 |

---

## Flutter 코드 사용 방법

### 1. 파일 복사

아래 파일을 프로젝트의 기능 폴더에 복사하세요:

```
flutter/naver_blog_screen.dart     → lib/features/menu/presentation/
flutter/naver_webview_screen.dart  → lib/features/menu/presentation/
```

### 2. `makit_api.dart` 연결

`naver_blog_screen.dart`와 `naver_webview_screen.dart` 상단의 import를 실제 경로에 맞게 수정하세요:

```dart
// 예시
import '../../../core/api/makit_api.dart';
```

### 3. `MakitApi` 메서드 확인

메인 앱의 `MakitApi` 클래스에 아래 메서드가 있어야 합니다:

```dart
// 쿠키 저장
saveNaverSessionCookie({required String userId, required String cookieStr, required String blogId})

// 연동 상태 확인
checkNaverConnection(String userId)

// 포스트 목록 조회
getNaverPosts({required String userId, int limit})

// 포스트 조회수 조회
getNaverPostStats({required String userId, required String logNo})
```

### 4. 라우터 등록 (GoRouter 사용 시)

```dart
GoRoute(
  path: '/naver-blog',
  builder: (context, state) => const NaverBlogScreen(),
),
GoRoute(
  path: '/naver-connect',
  builder: (context, state) => const NaverWebViewScreen(),
),
```

---

## 기능 흐름

```
메뉴 화면
  └──  "네이버 블로그 조회수" 탭 → /naver-blog
          ├── [미연동] "연동하기" 버튼 → /naver-connect (쿠키 입력)
          └── [연동됨] 포스트 목록 카드
                       └── 카드 탭 → 조회수 바텀시트 표시
                                       └── "블로그에서 보기" → 외부 브라우저
```

---

## 인증 방식

네이버 공식 Open API 대신 **세션 쿠키 방식**을 사용합니다.

- 브라우저에서 네이버 로그인 후 `document.cookie`로 `NID_AUT`, `NID_SES` 쿠키 추출
- `NaverWebViewScreen`에서 쿠키 + 블로그 ID를 입력하면 백엔드에 저장
- 이후 API 호출 시 저장된 쿠키로 네이버 내부 API에 인증

> **주의**: 네이버 쿠키는 일정 기간 후 만료됩니다.
> 조회수가 로드되지 않으면 쿠키를 다시 등록하세요.

---

## 제외된 기능

- 블로그 게시(업로드) 자동화 — 다른 팀원 담당
