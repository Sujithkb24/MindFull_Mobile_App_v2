import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:speech_to_text/speech_to_text.dart';
import 'package:uuid/uuid.dart';

import '../../core/data/repositories.dart';
import '../../core/l10n/strings.dart';
import '../../core/network/failures.dart';
import '../../core/providers.dart';
import '../../core/support/helplines.dart';
import '../../core/support/support_ui.dart';
import '../../core/ui/components.dart';
import '../../core/ui/failure_message.dart';
import '../../core/ui/tokens.dart';

// ---------------- Sessions list ----------------
final chatSessionsProvider = FutureProvider.autoDispose<List<dynamic>>(
  (ref) => ref.read(reposProvider).chatSessions(),
);

class ChatSessionsScreen extends ConsumerWidget {
  const ChatSessionsScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final online = ref.watch(connectivityProvider).asData?.value ?? true;
    final sessions = ref.watch(chatSessionsProvider);
    return AppScaffold(
      title: context.tr('chat_title'),
      padBottomForNav: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 8),
          if (!online)
            SoftCard(
              tint: Tint.butter,
              child: Text(
                context.tr('chat_offline'),
                style: Theme.of(context).textTheme.bodyLarge,
              ),
            ),
          const SizedBox(height: 12),
          PrimaryButton(
            label: context.tr('chat_new'),
            icon: LucideIcons.plus,
            onPressed: !online
                ? null
                : () async {
                    try {
                      final s = await ref
                          .read(reposProvider)
                          .createChatSession(
                            ref.read(localeProvider).languageCode,
                          );
                      ref.invalidate(chatSessionsProvider);
                      if (context.mounted)
                        context.push('/s/chat/${s['id'] ?? s['sessionId']}');
                    } catch (e) {
                      if (context.mounted)
                        showSnack(context, failureMessage(context, e));
                    }
                  },
          ),
          const SizedBox(height: 16),
          sessions.when(
            loading: () => const LinearProgressIndicator(),
            error: (e, _) =>
                ErrorState(onRetry: () => ref.invalidate(chatSessionsProvider)),
            data: (list) => Column(
              children: [
                for (final s in list.whereType<Map>())
                  Dismissible(
                    key: ValueKey(s['id'] ?? s['sessionId']),
                    direction: DismissDirection.endToStart,
                    confirmDismiss: (_) async =>
                        await showDialog<bool>(
                          context: context,
                          builder: (_) => AlertDialog(
                            content: Text(
                              '${s['title'] ?? context.tr('chat_new')}?',
                            ),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(context, false),
                                child: Text(context.tr('cancel')),
                              ),
                              TextButton(
                                onPressed: () => Navigator.pop(context, true),
                                child: Text(context.tr('confirm')),
                              ),
                            ],
                          ),
                        ) ??
                        false,
                    onDismissed: (_) async {
                      await ref
                          .read(reposProvider)
                          .deleteChatSession(
                            (s['id'] ?? s['sessionId']).toString(),
                          );
                      ref.invalidate(chatSessionsProvider);
                    },
                    background: Container(),
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: SoftCard(
                        tint: Tint.sky,
                        padding: const EdgeInsets.all(16),
                        onTap: () => context.push(
                          '/s/chat/${s['id'] ?? s['sessionId']}',
                        ),
                        child: Row(
                          children: [
                            const IconHolder(
                              LucideIcons.messageCircle,
                              tint: Tint.sky,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                (s['title'] ??
                                        s['createdAt'] ??
                                        context.tr('chat_new'))
                                    .toString(),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.labelLarge,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------- Conversation ----------------
class ChatMsg {
  ChatMsg({
    required this.localId,
    this.id,
    required this.fromUser,
    required this.text,
    this.answerType,
    this.sources = const [],
    this.followUps = const [],
    this.failed = false,
    this.pending = false,
    this.prompt,
    this.feedback,
  });
  final String localId;
  String? id;
  final bool fromUser;
  final String text;
  final String? answerType;
  final List<Map<String, dynamic>> sources;
  final List<String> followUps;
  bool failed, pending;
  final SupportPrompt? prompt;
  bool? feedback;

  factory ChatMsg.fromServer(Map<String, dynamic> j) => ChatMsg(
    localId: (j['id'] ?? const Uuid().v4()).toString(),
    id: j['id']?.toString(),
    fromUser: (j['role'] ?? j['sender'] ?? '') == 'user',
    text: (j['text'] ?? j['content'] ?? '').toString(),
    answerType: j['answerType']?.toString(),
    sources: (j['sources'] as List? ?? const [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList(),
    followUps:
        ((j['followUps'] ?? j['suggestions'] ?? const <dynamic>[]) as List)
            .map((e) => e.toString())
            .toList(),
    prompt: SupportPrompt.fromJson(j['supportPrompt']),
  );
}

class ChatState {
  const ChatState({
    this.messages = const [],
    this.nextCursor,
    this.sending = false,
  });
  final List<ChatMsg> messages; // oldest first
  final String? nextCursor;
  final bool sending;
  ChatState copy({
    List<ChatMsg>? messages,
    String? nextCursor,
    bool? sending,
  }) => ChatState(
    messages: messages ?? this.messages,
    nextCursor: nextCursor ?? this.nextCursor,
    sending: sending ?? this.sending,
  );
}

/// Chat messages live in memory only; nothing is written to disk.
class ChatController extends AsyncNotifier<ChatState> {
  ChatController(this.sessionId);
  final String sessionId;

  @override
  Future<ChatState> build() async {
    final r = await ref.read(reposProvider).chatMessages(sessionId);
    final msgs = r.list
        .whereType<Map>()
        .map((e) => ChatMsg.fromServer(Map<String, dynamic>.from(e)))
        .toList();
    // server returns newest first
    return ChatState(
      messages: msgs.reversed.toList(),
      nextCursor: r.nextCursor,
    );
  }

  Future<void> send(String text, {String? retryLocalId}) async {
    final cur = state.requireValue;
    final localId = retryLocalId ?? const Uuid().v4();
    final msgs = [...cur.messages.where((m) => m.localId != retryLocalId)];
    msgs.add(
      ChatMsg(localId: localId, fromUser: true, text: text, pending: true),
    );
    state = AsyncData(cur.copy(messages: msgs, sending: true));
    try {
      final res = await ref.read(reposProvider).sendChat(sessionId, text);
      if (!ref.mounted) return;
      final user = (res['userMessage'] is Map)
          ? Map<String, dynamic>.from(res['userMessage'] as Map)
          : null;
      final botJson = Map<String, dynamic>.from(
        (res['botMessage'] ?? res['message'] ?? res) as Map,
      );
      final now = state.requireValue;
      final updated = [
        for (final m in now.messages)
          if (m.localId == localId)
            ChatMsg(
              localId: localId,
              id: (user?['id'] ?? res['userMessageId'])?.toString(),
              fromUser: true,
              text: text,
            )
          else
            m,
      ]..add(ChatMsg.fromServer({...botJson, 'role': 'bot'}));
      state = AsyncData(now.copy(messages: updated, sending: false));
      final p = SupportPrompt.fromJson(botJson['supportPrompt']);
      if (p != null && p.show) ref.read(supportPromptProvider.notifier).show(p);
    } on AppFailure {
      if (!ref.mounted) return;
      final now = state.requireValue;
      state = AsyncData(
        now.copy(
          sending: false,
          messages: [
            for (final m in now.messages)
              if (m.localId == localId)
                (ChatMsg(
                  localId: localId,
                  fromUser: true,
                  text: text,
                  failed: true,
                ))
              else
                m,
          ],
        ),
      );
      rethrow;
    }
  }

  Future<void> loadOlder() async {
    final cur = state.requireValue;
    if (cur.nextCursor == null) return;
    final r = await ref
        .read(reposProvider)
        .chatMessages(sessionId, cursor: cur.nextCursor);
    if (!ref.mounted) return;
    final older = r.list
        .whereType<Map>()
        .map((e) => ChatMsg.fromServer(Map<String, dynamic>.from(e)))
        .toList()
        .reversed
        .toList();
    state = AsyncData(
      ChatState(
        messages: [...older, ...cur.messages],
        nextCursor: r.nextCursor,
      ),
    );
  }
}

final chatControllerProvider =
    AsyncNotifierProvider.family<ChatController, ChatState, String>(
      ChatController.new,
    );

/// Shows the support sheet requested by a chat answer.
class SupportPromptNotifier extends Notifier<SupportPrompt?> {
  @override
  SupportPrompt? build() => null;
  void show(SupportPrompt p) => state = p;
  void clear() => state = null;
}

final supportPromptProvider =
    NotifierProvider<SupportPromptNotifier, SupportPrompt?>(
      SupportPromptNotifier.new,
    );

class ChatScreen extends ConsumerStatefulWidget {
  const ChatScreen({super.key, required this.sessionId});
  final String sessionId;
  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends ConsumerState<ChatScreen> {
  final _input = TextEditingController();
  final SpeechToText _speech = SpeechToText();
  bool _bannerOpen = true;
  bool _speechAvailable = false;
  bool _listening = false;
  String _speechBase = '';

  @override
  void initState() {
    super.initState();
    _initSpeech();
  }

  Future<void> _initSpeech() async {
    try {
      final ok = await _speech.initialize(
        onStatus: (status) {
          if (!mounted) return;
          if (status == 'notListening' || status == 'done') {
            setState(() => _listening = false);
          }
        },
        onError: (_) {
          if (!mounted) return;
          setState(() => _listening = false);
        },
      );
      if (mounted) setState(() => _speechAvailable = ok);
    } catch (_) {
      if (mounted) setState(() => _speechAvailable = false);
    }
  }

  Future<void> _toggleListening() async {
    if (_listening) {
      await _speech.stop();
      if (mounted) setState(() => _listening = false);
      return;
    }
    if (!_speechAvailable) {
      final ok = await _speech.initialize(
        onStatus: (status) {
          if (!mounted) return;
          if (status == 'notListening' || status == 'done') {
            setState(() => _listening = false);
          }
        },
        onError: (_) {
          if (!mounted) return;
          setState(() => _listening = false);
        },
      );
      if (!mounted) return;
      setState(() => _speechAvailable = ok);
      if (!ok) {
        showSnack(context, 'Speech recognition unavailable. Check microphone permission.');
        return;
      }
    }
    _speechBase = _input.text.trim();
    setState(() => _listening = true);
    await _speech.listen(
      onResult: (result) {
        if (!mounted) return;
        final text = _speechBase.isEmpty
            ? result.recognizedWords
            : '$_speechBase ${result.recognizedWords}'.trim();
        _input.value = _input.value.copyWith(
          text: text,
          selection: TextSelection.collapsed(offset: text.length),
          composing: TextRange.empty,
        );
        if (result.finalResult) {
          setState(() => _listening = false);
        }
      },
      listenOptions: SpeechListenOptions(
        partialResults: true,
        cancelOnError: true,
        listenMode: ListenMode.dictation,
        listenFor: const Duration(seconds: 30),
        pauseFor: const Duration(seconds: 3),
      ),
    );
  }

  @override
  void dispose() {
    _speech.stop();
    _input.dispose();
    super.dispose();
  }

  Future<void> _send(String text) async {
    final t = text.trim();
    if (t.isEmpty) return;
    if (_listening) {
      await _speech.stop();
      if (mounted) setState(() => _listening = false);
    }
    _input.clear();
    try {
      await ref.read(chatControllerProvider(widget.sessionId).notifier).send(t);
    } on RateLimitedFailure {
      if (mounted) showSnack(context, context.tr('too_many'));
    } on NetworkFailure {
      if (mounted) {
        _input.text = t; // an unsent message stays in the input box
        showSnack(context, context.tr('offline'));
      }
    } catch (e) {
      if (mounted) showSnack(context, failureMessage(context, e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final st = ref.watch(chatControllerProvider(widget.sessionId));
    ref.listen(supportPromptProvider, (_, p) {
      if (p != null) {
        ref.read(supportPromptProvider.notifier).clear();
        showSupportSheet(context, p);
      }
    });
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Tint.sky.color(isDark(context)),
        automaticallyImplyLeading: false,
        leading: IconButton(
          icon: const Icon(LucideIcons.chevronLeft),
          tooltip: context.tr('back'),
          onPressed: () => context.pop(),
        ),
        title: Row(
          children: [
            const IconHolder(LucideIcons.bot, tint: Tint.lavender),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                context.tr('chat_title'),
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
          ],
        ),
        actions: const [GetHelpButton(), SizedBox(width: 16)],
        toolbarHeight: 72,
      ),
      body: SafeArea(
        child: Column(
          children: [
            if (_bannerOpen)
              Container(
                color: Tint.butter.color(isDark(context)),
                padding: const EdgeInsets.fromLTRB(24, 8, 8, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        context.tr('chat_disclaimer'),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                    IconButton(
                      icon: const Icon(LucideIcons.x, size: 18),
                      tooltip: context.tr('done'),
                      onPressed: () => setState(() => _bannerOpen = false),
                    ),
                  ],
                ),
              ),
            Expanded(
              child: st.when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (e, _) => Padding(
                  padding: const EdgeInsets.all(24),
                  child: ErrorState(
                    onRetry: () => ref.invalidate(
                      chatControllerProvider(widget.sessionId),
                    ),
                  ),
                ),
                data: (cs) => ListView.builder(
                  reverse: true,
                  padding: const EdgeInsets.all(16),
                  itemCount:
                      cs.messages.length + (cs.nextCursor != null ? 1 : 0),
                  itemBuilder: (_, i) {
                    if (i == cs.messages.length) {
                      return TextButton(
                        onPressed: () => ref
                            .read(
                              chatControllerProvider(widget.sessionId).notifier,
                            )
                            .loadOlder(),
                        child: const Icon(LucideIcons.chevronUp),
                      );
                    }
                    final m = cs.messages[cs.messages.length - 1 - i];
                    return _Bubble(
                      msg: m,
                      onFollowUp: _send,
                      onRetry: () => ref
                          .read(
                            chatControllerProvider(widget.sessionId).notifier,
                          )
                          .send(m.text, retryLocalId: m.localId),
                    );
                  },
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _input,
                      maxLength: 500,
                      minLines: 1,
                      maxLines: 4,
                      textInputAction: TextInputAction.send,
                      onSubmitted: _send,
                      decoration: InputDecoration(
                        hintText: _listening ? 'Listening...' : context.tr('chat_hint'),
                        counterText: '',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(28),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(
                    tooltip: _listening ? 'Stop listening' : 'Speak',
                    style: IconButton.styleFrom(
                      minimumSize: const Size(56, 56),
                      backgroundColor: _listening ? Colors.red : null,
                      foregroundColor: _listening ? Colors.white : null,
                    ),
                    onPressed: (st.asData?.value.sending ?? false) ? null : _toggleListening,
                    icon: Icon(_listening ? LucideIcons.micOff : LucideIcons.mic),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(
                    tooltip: context.tr('chat_hint'),
                    style: IconButton.styleFrom(
                      minimumSize: const Size(56, 56),
                    ),
                    onPressed: (st.asData?.value.sending ?? false)
                        ? null
                        : () => _send(_input.text),
                    icon: const Icon(LucideIcons.send),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Bubble extends ConsumerWidget {
  const _Bubble({
    required this.msg,
    required this.onFollowUp,
    required this.onRetry,
  });
  final ChatMsg msg;
  final ValueChanged<String> onFollowUp;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dark = isDark(context);
    final mine = msg.fromUser;
    final bg = mine
        ? accent(context)
        : (msg.answerType == 'crisis'
              ? Tint.support.color(dark)
              : Tint.sky.color(dark));
    final fg = mine
        ? Theme.of(context).colorScheme.onPrimary
        : (msg.answerType == 'crisis'
              ? Tint.support.onColor(dark)
              : ink(context));
    final radius = BorderRadius.only(
      topLeft: const Radius.circular(24),
      topRight: const Radius.circular(24),
      bottomLeft: Radius.circular(mine ? 24 : 8),
      bottomRight: Radius.circular(mine ? 8 : 24),
    );
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        constraints: BoxConstraints(
          maxWidth: MediaQuery.of(context).size.width * 0.82,
        ),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: bg, borderRadius: radius),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              msg.text,
              style: Theme.of(context).textTheme.bodyLarge!.copyWith(color: fg),
            ),
            if (msg.failed)
              TextButton.icon(
                onPressed: onRetry,
                icon: const Icon(LucideIcons.refreshCw, size: 16),
                label: Text(context.tr('retry')),
              ),
            if (!mine) ..._botExtras(context, ref, fg),
          ],
        ),
      ),
    );
  }

  List<Widget> _botExtras(BuildContext context, WidgetRef ref, Color fg) {
    final w = <Widget>[];
    switch (msg.answerType) {
      case 'crisis':
        final cfg = ref.watch(supportConfigProvider).asData?.value;
        for (final h
            in (msg.prompt?.helplines.isNotEmpty ?? false
                ? msg.prompt!.helplines
                : (cfg?.helplines ?? const []))) {
          w.add(
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: HelplineTile(
                name: h.name,
                number: h.number,
                hours: h.hours,
              ),
            ),
          );
        }
        w.add(
          PrimaryButton(
            label: context.tr('request_counsellor_now'),
            onPressed: () => context.push('/s/me/counselling/request?urgent=1'),
          ),
        );
      case 'out_of_scope':
        w.add(
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: SecondaryButton(
              label: context.tr('talk_counsellor'),
              onPressed: () => context.push('/s/me/counselling'),
            ),
          ),
        );
      case 'fallback':
        w.add(
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: SecondaryButton(
              label: context.tr('talk_counsellor'),
              onPressed: () => context.push('/s/me/counselling'),
            ),
          ),
        );
      default:
    }
    if (msg.sources.isNotEmpty) {
      w.add(
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final s in msg.sources)
                ActionChip(
                  label: Text(
                    (s['title'] ?? '').toString() +
                        (s['page'] != null ? ', ${s['page']}' : ''),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  onPressed: () => showModalBottomSheet<void>(
                    context: context,
                    builder: (_) => Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            (s['title'] ?? '').toString(),
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                          if (s['topic'] != null)
                            Text(
                              s['topic'].toString(),
                              style: Theme.of(context).textTheme.bodyLarge,
                            ),
                          if (s['page'] != null)
                            Text(
                              'p. ${s['page']}',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
    }
    if (msg.followUps.isNotEmpty) {
      w.add(
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final f in msg.followUps)
                ActionChip(label: Text(f), onPressed: () => onFollowUp(f)),
            ],
          ),
        ),
      );
    }
    if (msg.id != null && msg.answerType != 'crisis') {
      w.add(
        Row(
          children: [
            TextButton(
              onPressed: () =>
                  ref.read(reposProvider).chatFeedback(msg.id!, true),
              child: Text(context.tr('chat_helpful')),
            ),
            TextButton(
              onPressed: () async {
                final reason = await showModalBottomSheet<String>(
                  context: context,
                  builder: (_) => Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final r in ['irrelevant', 'unclear', 'unsafe'])
                          ListTile(
                            title: Text(r),
                            onTap: () => Navigator.pop(context, r),
                          ),
                      ],
                    ),
                  ),
                );
                if (reason != null)
                  ref
                      .read(reposProvider)
                      .chatFeedback(msg.id!, false, reason: reason);
              },
              child: Text(context.tr('chat_not_helpful')),
            ),
          ],
        ),
      );
    }
    return w;
  }
}
