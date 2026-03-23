import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:url_launcher/url_launcher.dart';

import 'makit_api.dart'; // MakitApi 클래스

/// 네이버 블로그 세션 쿠키 연동 화면.
///
/// 조회수 기능을 사용하려면 네이버 로그인 세션 쿠키(NID_AUT, NID_SES)를
/// 이 화면에서 등록해야 합니다.
///
/// 사용 순서:
///   1. 네이버 로그인 버튼 탭 → 브라우저에서 로그인
///   2. 개발자도구(F12) > Console > document.cookie 입력 후 복사
///   3. 쿠키 붙여넣기 + 블로그 ID 입력
///   4. 저장하기 버튼 탭
class NaverWebViewScreen extends ConsumerStatefulWidget {
  const NaverWebViewScreen({super.key});

  @override
  ConsumerState<NaverWebViewScreen> createState() => _NaverWebViewScreenState();
}

class _NaverWebViewScreenState extends ConsumerState<NaverWebViewScreen> {
  final _cookieController = TextEditingController();
  final _blogIdController = TextEditingController();
  bool _isSaving = false;
  String _statusMessage = '';

  @override
  void dispose() {
    _cookieController.dispose();
    _blogIdController.dispose();
    super.dispose();
  }

  Future<void> _openNaverLogin() async {
    final uri = Uri.parse(
      'https://nid.naver.com/nidlogin.login?url=https://section.blog.naver.com/',
    );
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  Future<void> _save() async {
    final cookieStr = _cookieController.text.trim();
    final blogId = _blogIdController.text.trim();

    if (cookieStr.isEmpty) {
      setState(() => _statusMessage = '쿠키 값을 입력해주세요.');
      return;
    }
    if (!cookieStr.contains('NID_AUT') && !cookieStr.contains('NID_SES')) {
      setState(() => _statusMessage = 'NID_AUT 또는 NID_SES 쿠키가 포함되어야 합니다.');
      return;
    }
    if (blogId.isEmpty) {
      setState(() => _statusMessage = '블로그 ID를 입력해주세요.');
      return;
    }

    setState(() {
      _isSaving = true;
      _statusMessage = '저장 중...';
    });

    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) throw Exception('로그인 정보 없음');

      final api = MakitApi();
      await api.saveNaverSessionCookie(
        userId: user.uid,
        cookieStr: cookieStr,
        blogId: blogId,
      );

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('네이버 블로그 연동 완료!')),
        );
        Navigator.of(context).pop(true);
      }
    } catch (e) {
      setState(() {
        _statusMessage = '저장 실패: $e';
        _isSaving = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('네이버 블로그 연동')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '조회수 확인을 위해 네이버 세션 쿠키를 등록합니다.',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 20),

            // Step 1 — 로그인
            _buildStep(
              step: 'Step 1. 네이버 로그인',
              child: SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: _openNaverLogin,
                  icon: const Icon(Icons.open_in_browser),
                  label: const Text('네이버 로그인 열기'),
                ),
              ),
            ),
            const SizedBox(height: 12),

            // Step 2 — 쿠키 복사
            _buildStep(
              step: 'Step 2. 쿠키 복사',
              description: '로그인 후 브라우저 개발자도구(F12) > Console 탭에서\n'
                  'document.cookie 를 입력하고 결과를 전체 복사하세요.',
              child: TextField(
                controller: _cookieController,
                maxLines: 4,
                decoration: const InputDecoration(
                  hintText: 'NID_AUT=xxx; NID_SES=yyy; ...',
                  border: OutlineInputBorder(),
                  labelText: '쿠키 값 붙여넣기',
                ),
              ),
            ),
            const SizedBox(height: 12),

            // Step 3 — 블로그 ID
            _buildStep(
              step: 'Step 3. 블로그 ID 입력',
              description: '네이버 블로그 주소의 ID를 입력하세요.\n예: blog.naver.com/myid → myid',
              child: TextField(
                controller: _blogIdController,
                decoration: const InputDecoration(
                  hintText: '블로그 ID',
                  border: OutlineInputBorder(),
                  labelText: '블로그 ID',
                ),
              ),
            ),
            const SizedBox(height: 24),

            // 저장 버튼
            SizedBox(
              width: double.infinity,
              height: 48,
              child: ElevatedButton(
                onPressed: _isSaving ? null : _save,
                child: _isSaving
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('저장하기', style: TextStyle(fontSize: 16)),
              ),
            ),

            if (_statusMessage.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(
                _statusMessage,
                style: TextStyle(
                  color: _statusMessage.contains('실패') ||
                          _statusMessage.contains('필요') ||
                          _statusMessage.contains('포함')
                      ? Colors.red
                      : Colors.green,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildStep({
    required String step,
    String? description,
    required Widget child,
  }) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(step, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
            if (description != null) ...[
              const SizedBox(height: 8),
              Text(description, style: const TextStyle(fontSize: 13, color: Colors.grey)),
            ],
            const SizedBox(height: 12),
            child,
          ],
        ),
      ),
    );
  }
}
