import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:url_launcher/url_launcher.dart';

import 'makit_api.dart'; // MakitApi 클래스 — 메인 앱의 API 클라이언트

// ─────────────────────────────────────────────
// Provider
// ─────────────────────────────────────────────

/// 네이버 연동 상태를 확인하는 Provider
final naverConnectionProvider = FutureProvider<Map<String, dynamic>>((ref) async {
  final user = FirebaseAuth.instance.currentUser;
  if (user == null) return {'is_connected': false};
  final api = MakitApi();
  try {
    return await api.checkNaverConnection(user.uid);
  } catch (_) {
    return {'is_connected': false};
  }
});

/// 네이버 블로그 포스트 목록을 가져오는 Provider
final naverPostsProvider = FutureProvider<List<Map<String, dynamic>>>((ref) async {
  final user = FirebaseAuth.instance.currentUser;
  if (user == null) return [];
  final api = MakitApi();
  try {
    final result = await api.getNaverPosts(userId: user.uid, limit: 30);
    final raw = result['posts'] as List<dynamic>? ?? [];
    return raw.map((e) => Map<String, dynamic>.from(e as Map)).toList();
  } catch (_) {
    return [];
  }
});

// ─────────────────────────────────────────────
// 메인 화면: 포스트 목록 + 조회수 확인
// ─────────────────────────────────────────────

/// 네이버 블로그 포스트 목록 화면.
///
/// - 연동 상태 배너 표시
/// - 포스트 카드 목록 (탭 → 조회수 바텀시트)
class NaverBlogScreen extends ConsumerWidget {
  const NaverBlogScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final connAsync = ref.watch(naverConnectionProvider);
    final postsAsync = ref.watch(naverPostsProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('네이버 블로그 조회수'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            tooltip: '새로고침',
            onPressed: () {
              ref.invalidate(naverConnectionProvider);
              ref.invalidate(naverPostsProvider);
            },
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            // 연동 상태 배너
            connAsync.when(
              data: (conn) => _ConnectionBanner(conn: conn, ref: ref),
              loading: () => const LinearProgressIndicator(),
              error: (_, __) => _ConnectionBanner(
                conn: const {'is_connected': false},
                ref: ref,
              ),
            ),

            // 포스트 목록
            Expanded(
              child: postsAsync.when(
                data: (posts) {
                  if (posts.isEmpty) {
                    return const Center(
                      child: Padding(
                        padding: EdgeInsets.all(24),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.article_outlined, size: 64, color: Colors.grey),
                            SizedBox(height: 16),
                            Text(
                              '포스트가 없습니다',
                              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                            ),
                            SizedBox(height: 8),
                            Text(
                              '네이버 블로그에 포스트가 없거나\n연동이 필요합니다.',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: Colors.grey),
                            ),
                          ],
                        ),
                      ),
                    );
                  }
                  return RefreshIndicator(
                    onRefresh: () async => ref.invalidate(naverPostsProvider),
                    child: ListView.separated(
                      padding: const EdgeInsets.all(16),
                      itemCount: posts.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (context, i) => _PostCard(
                        post: posts[i],
                        onTap: () => _showStats(context, posts[i]),
                      ),
                    ),
                  );
                },
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (e, _) => Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(Icons.error_outline, size: 48, color: Colors.redAccent),
                        const SizedBox(height: 12),
                        const Text('포스트를 불러오지 못했습니다', style: TextStyle(fontSize: 16)),
                        const SizedBox(height: 8),
                        const Text(
                          '네이버 블로그가 연동되었는지 확인해 주세요.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Colors.grey),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showStats(BuildContext context, Map<String, dynamic> post) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (_) => _StatsSheet(post: post),
    );
  }
}

// ─────────────────────────────────────────────
// 연동 상태 배너
// ─────────────────────────────────────────────

class _ConnectionBanner extends StatelessWidget {
  final Map<String, dynamic> conn;
  final WidgetRef ref;

  const _ConnectionBanner({required this.conn, required this.ref});

  @override
  Widget build(BuildContext context) {
    final isConnected = conn['is_connected'] == true;
    final blogId = conn['blog_id'] as String? ?? '';

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      decoration: BoxDecoration(
        color: isConnected
            ? Colors.green.withOpacity(0.08)
            : Colors.orange.withOpacity(0.08),
        border: Border(
          bottom: BorderSide(
            color: isConnected
                ? Colors.green.withOpacity(0.2)
                : Colors.orange.withOpacity(0.2),
          ),
        ),
      ),
      child: Row(
        children: [
          Icon(
            isConnected ? Icons.check_circle_rounded : Icons.warning_amber_rounded,
            size: 20,
            color: isConnected ? Colors.green : Colors.orange,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              isConnected
                  ? '네이버 블로그 연동됨 (${blogId.isNotEmpty ? blogId : "아이디 확인 중"})'
                  : '네이버 블로그가 연동되지 않았습니다',
              style: TextStyle(
                color: isConnected ? Colors.green.shade700 : Colors.orange.shade800,
                fontWeight: FontWeight.w600,
                fontSize: 13,
              ),
            ),
          ),
          if (!isConnected)
            TextButton(
              onPressed: () {
                // /naver-connect 화면으로 이동 후 상태 갱신
                Navigator.of(context).pushNamed('/naver-connect').then((_) {
                  ref.invalidate(naverConnectionProvider);
                  ref.invalidate(naverPostsProvider);
                });
              },
              child: const Text('연동하기'),
            ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────
// 포스트 카드
// ─────────────────────────────────────────────

class _PostCard extends StatelessWidget {
  final Map<String, dynamic> post;
  final VoidCallback onTap;

  const _PostCard({required this.post, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final title = post['title'] as String? ?? '제목 없음';
    final date = post['date'] as String? ?? '';
    final thumbnail = post['thumbnail'] as String? ?? '';
    final summary = post['summary'] as String? ?? '';

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        decoration: BoxDecoration(
          color: Theme.of(context).cardColor,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Colors.grey.withOpacity(0.2)),
        ),
        child: Row(
          children: [
            // 썸네일
            thumbnail.isNotEmpty
                ? ClipRRect(
                    borderRadius: const BorderRadius.only(
                      topLeft: Radius.circular(12),
                      bottomLeft: Radius.circular(12),
                    ),
                    child: Image.network(
                      thumbnail,
                      width: 88,
                      height: 88,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => _PlaceholderThumb(),
                    ),
                  )
                : _PlaceholderThumb(),

            // 내용
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
                    ),
                    if (summary.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        summary,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.grey, fontSize: 12),
                      ),
                    ],
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        if (date.isNotEmpty)
                          Text(
                            date,
                            style: const TextStyle(color: Colors.grey, fontSize: 11),
                          ),
                        const Spacer(),
                        const Icon(Icons.bar_chart_rounded, size: 14, color: Colors.blue),
                        const SizedBox(width: 4),
                        const Text(
                          '조회수 보기',
                          style: TextStyle(color: Colors.blue, fontSize: 11),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PlaceholderThumb extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      width: 88,
      height: 88,
      decoration: BoxDecoration(
        color: Colors.grey.withOpacity(0.15),
        borderRadius: const BorderRadius.only(
          topLeft: Radius.circular(12),
          bottomLeft: Radius.circular(12),
        ),
      ),
      child: const Icon(Icons.article_rounded, size: 32, color: Colors.grey),
    );
  }
}

// ─────────────────────────────────────────────
// 조회수 바텀시트
// ─────────────────────────────────────────────

/// 포스트 카드를 탭하면 표시되는 조회수 상세 바텀시트.
class _StatsSheet extends ConsumerStatefulWidget {
  final Map<String, dynamic> post;

  const _StatsSheet({required this.post});

  @override
  ConsumerState<_StatsSheet> createState() => _StatsSheetState();
}

class _StatsSheetState extends ConsumerState<_StatsSheet> {
  bool _loading = true;
  int _viewCount = 0;
  String _publishedAt = '';
  String _error = '';

  @override
  void initState() {
    super.initState();
    _loadStats();
  }

  Future<void> _loadStats() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      setState(() { _error = '로그인 정보 없음'; _loading = false; });
      return;
    }
    final logNo = widget.post['log_no'] as String? ?? '';
    if (logNo.isEmpty) {
      setState(() { _error = '포스트 번호를 찾을 수 없습니다.'; _loading = false; });
      return;
    }
    try {
      final api = MakitApi();
      final result = await api.getNaverPostStats(userId: user.uid, logNo: logNo);
      if (mounted) {
        setState(() {
          _viewCount = (result['view_count'] as num?)?.toInt() ?? 0;
          _publishedAt = result['published_at'] as String? ?? '';
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) setState(() { _error = e.toString(); _loading = false; });
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.post['title'] as String? ?? '제목 없음';
    final postUrl = widget.post['post_url'] as String? ?? '';

    return Container(
      decoration: BoxDecoration(
        color: Theme.of(context).scaffoldBackgroundColor,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
      ),
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 32),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // 드래그 핸들
            Container(
              width: 40, height: 4,
              margin: const EdgeInsets.only(bottom: 20),
              decoration: BoxDecoration(
                color: Colors.grey.withOpacity(0.3),
                borderRadius: BorderRadius.circular(2),
              ),
            ),

            // 제목
            Text(
              title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 24),

            // 조회수 영역
            if (_loading)
              const Padding(
                padding: EdgeInsets.all(24),
                child: CircularProgressIndicator(),
              )
            else if (_error.isNotEmpty)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  '조회수를 불러오지 못했습니다.\n($_error)',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.red),
                ),
              )
            else
              Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(Icons.visibility_rounded, size: 28, color: Colors.blue),
                      const SizedBox(width: 10),
                      Text(
                        '$_viewCount',
                        style: const TextStyle(
                          fontSize: 48,
                          fontWeight: FontWeight.bold,
                          color: Colors.blue,
                        ),
                      ),
                      const SizedBox(width: 6),
                      const Text('회', style: TextStyle(fontSize: 20)),
                    ],
                  ),
                  if (_publishedAt.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(
                      '발행일: $_publishedAt',
                      style: const TextStyle(color: Colors.grey, fontSize: 12),
                    ),
                  ],
                ],
              ),

            const SizedBox(height: 24),

            // 블로그에서 보기
            if (postUrl.isNotEmpty)
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: () async {
                    final uri = Uri.parse(postUrl);
                    if (await canLaunchUrl(uri)) {
                      await launchUrl(uri, mode: LaunchMode.externalApplication);
                    }
                  },
                  icon: const Icon(Icons.open_in_new_rounded, size: 18),
                  label: const Text('블로그에서 보기'),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
