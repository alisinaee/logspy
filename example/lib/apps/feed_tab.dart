import 'dart:async';
import 'dart:convert';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../client.dart';
import '../theme.dart';

class FeedPost {
  const FeedPost({required this.id, required this.title, required this.body, required this.tag});

  final int id;
  final String title;
  final String body;
  final String tag;
}

const List<FeedPost> _initialPosts = <FeedPost>[
  FeedPost(
    id: 1,
    title: 'Zero-config network inspection with Dio',
    body: 'Add LogSpyDioInterceptor() once. Every 200, 404, header and JSON body shows up live.',
    tag: 'logspy_dio',
  ),
  FeedPost(
    id: 2,
    title: 'Keep Talker and Sentry side by side',
    body:
        'LogSpyTalker.attach(talker) forwards info, warnings and handled errors without replacing Talker.',
    tag: 'logspy_talker',
  ),
  FeedPost(
    id: 3,
    title: 'Read device logs from any AI agent',
    body:
        'Point logspy_mcp at your server and let Claude or Gemini inspect Console, Network and Routes.',
    tag: 'logspy_mcp',
  ),
];

class FeedTab extends StatefulWidget {
  const FeedTab({super.key});

  @override
  State<FeedTab> createState() => _FeedTabState();
}

class _FeedTabState extends State<FeedTab> {
  List<FeedPost> _posts = List<FeedPost>.from(_initialPosts);
  bool _loading = false;
  bool _testing404 = false;
  String? _statusLine;

  Future<void> _fetchLivePosts() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _statusLine = null;
    });
    try {
      final response = await dio.get<List<Object?>>(
        '/posts',
        queryParameters: const <String, Object?>{'_limit': 5},
      );
      final raw = response.data ?? const <Object?>[];
      final loaded = <FeedPost>[
        for (final item in raw)
          if (item is Map<Object?, Object?>)
            FeedPost(
              id: (item['id'] as int?) ?? 0,
              title: '${item['title'] ?? 'Untitled'}',
              body: '${item['body'] ?? ''}'.replaceAll('\n', ' '),
              tag: 'jsonplaceholder',
            ),
      ];
      if (!mounted) return;
      if (loaded.isNotEmpty) {
        setState(() {
          _posts = loaded;
          _statusLine = 'Fetched ${loaded.length} posts via Dio (200 OK)';
        });
      }
    } on Exception catch (error) {
      talker.warning('Feed fetch failed: $error');
      if (mounted) {
        setState(() => _statusLine = 'Fetch failed — check Network tab');
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _testBrokenEndpoint() async {
    if (_testing404) return;
    setState(() => _testing404 = true);
    try {
      await dio.get<Object?>('/does-not-exist');
    } on Exception catch (_) {
      talker.warning('GET /does-not-exist returned 404');
      if (mounted) {
        setState(() => _statusLine = '404 logged to Network & Talker');
      }
    } finally {
      if (mounted) setState(() => _testing404 = false);
    }
  }

  Future<void> _openComposer() async {
    final titleCtrl = TextEditingController(text: 'Testing LOGSPY on mobile');
    final bodyCtrl = TextEditingController(
      text: 'Sent through LogSpyHttpClient with Authorization redacted.',
    );
    var posting = false;

    final created = await showModalBottomSheet<FeedPost>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppPalette.card,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        side: BorderSide(color: AppPalette.borderStrong),
      ),
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            return Padding(
              padding: EdgeInsets.fromLTRB(20, 4, 20, MediaQuery.viewInsetsOf(context).bottom + 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'New post (http POST)',
                    style: TextStyle(
                      color: AppPalette.fg,
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: titleCtrl,
                    style: const TextStyle(color: AppPalette.fg, fontSize: 14),
                    decoration: _inputDecoration('Title'),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: bodyCtrl,
                    maxLines: 2,
                    style: const TextStyle(color: AppPalette.fg, fontSize: 14),
                    decoration: _inputDecoration('Body'),
                  ),
                  const SizedBox(height: 14),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: AppPalette.violet,
                      foregroundColor: Colors.white,
                      minimumSize: const Size.fromHeight(44),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    onPressed:
                        posting
                            ? null
                            : () async {
                              setSheetState(() => posting = true);
                              try {
                                await client.post(
                                  Uri.parse('https://jsonplaceholder.typicode.com/posts'),
                                  headers: const <String, String>{
                                    'content-type': 'application/json',
                                    'authorization': 'Bearer secret',
                                  },
                                  body: jsonEncode(<String, Object?>{
                                    'title': titleCtrl.text.trim(),
                                    'body': bodyCtrl.text.trim(),
                                    'userId': 1,
                                  }),
                                );
                                talker.info('Published post: ${titleCtrl.text.trim()}');
                                if (sheetContext.mounted) {
                                  Navigator.of(sheetContext).pop(
                                    FeedPost(
                                      id: DateTime.now().millisecondsSinceEpoch % 1000,
                                      title: titleCtrl.text.trim(),
                                      body: bodyCtrl.text.trim(),
                                      tag: '201 created',
                                    ),
                                  );
                                }
                              } finally {
                                if (sheetContext.mounted) {
                                  setSheetState(() => posting = false);
                                }
                              }
                            },
                    icon:
                        posting
                            ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                            )
                            : const Icon(Icons.send_rounded, size: 17),
                    label: const Text('Publish post'),
                  ),
                ],
              ),
            );
          },
        );
      },
    );

    titleCtrl.dispose();
    bodyCtrl.dispose();

    if (created != null && mounted) {
      setState(() {
        _posts = <FeedPost>[created, ..._posts];
        _statusLine = 'Published via http POST (201, Authorization redacted)';
      });
    }
  }

  static InputDecoration _inputDecoration(String label) {
    return InputDecoration(
      labelText: label,
      labelStyle: const TextStyle(color: AppPalette.muted),
      filled: true,
      fillColor: AppPalette.raised,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: AppPalette.borderStrong),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: AppPalette.borderStrong),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: AppPalette.violet),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 92),
      children: [
        AppHeaderRow(title: 'LOGSPY Feed', subtitle: deviceSubtitle('Live API & route demo')),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: AppPalette.card,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppPalette.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: AppPalette.violet,
                        foregroundColor: Colors.white,
                        minimumSize: const Size.fromHeight(42),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      onPressed: _loading ? null : () => unawaited(_fetchLivePosts()),
                      icon:
                          _loading
                              ? const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                              : const Icon(Icons.refresh_rounded, size: 17),
                      label: const Text('Fetch posts'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppPalette.fg,
                        side: const BorderSide(color: AppPalette.borderStrong),
                        minimumSize: const Size.fromHeight(42),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      onPressed: () => unawaited(_openComposer()),
                      icon: const Icon(Icons.edit_outlined, size: 17),
                      label: const Text('New post'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppPalette.amber,
                  side: BorderSide(color: AppPalette.amber.withValues(alpha: 0.35)),
                  minimumSize: const Size.fromHeight(38),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                onPressed: _testing404 ? null : () => unawaited(_testBrokenEndpoint()),
                icon:
                    _testing404
                        ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2, color: AppPalette.amber),
                        )
                        : const Icon(Icons.warning_amber_rounded, size: 17),
                label: const Text('Trigger 404 request'),
              ),
              if (_statusLine != null) ...[
                const SizedBox(height: 8),
                Text(_statusLine!, style: const TextStyle(color: AppPalette.green, fontSize: 12)),
              ],
            ],
          ),
        ),
        const SizedBox(height: 16),
        const SectionLabel('Posts (tap to log a route)'),
        const SizedBox(height: 8),
        for (final post in _posts) ...[
          Container(
            decoration: BoxDecoration(
              color: AppPalette.card,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppPalette.border),
            ),
            clipBehavior: Clip.antiAlias,
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: () => unawaited(Navigator.of(context).pushNamed('/post', arguments: post)),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          TagChip(post.tag, color: AppPalette.sky),
                          const Spacer(),
                          Text(
                            '#${post.id}',
                            style: const TextStyle(color: AppPalette.muted, fontSize: 11),
                          ),
                          const SizedBox(width: 4),
                          const Icon(
                            Icons.chevron_right_rounded,
                            color: AppPalette.muted,
                            size: 16,
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        post.title,
                        style: const TextStyle(
                          color: AppPalette.fg,
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        post.body,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: AppPalette.muted, fontSize: 12),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
        ],
      ],
    );
  }
}

class PostDetailPage extends StatelessWidget {
  const PostDetailPage({super.key, required this.post});

  final FeedPost post;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('Post #${post.id}')),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: AppPalette.card,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppPalette.border),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  TagChip(post.tag, color: AppPalette.sky),
                  const SizedBox(width: 8),
                  const TagChip('ROUTE /post', color: AppPalette.violetSoft),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                post.title,
                style: const TextStyle(
                  color: AppPalette.fg,
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                post.body,
                style: const TextStyle(color: AppPalette.muted, fontSize: 14, height: 1.5),
              ),
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: AppPalette.violet,
                    foregroundColor: Colors.white,
                    minimumSize: const Size.fromHeight(44),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Back to feed'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
