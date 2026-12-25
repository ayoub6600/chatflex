import 'dart:async';
import 'dart:math';
import 'dart:ui';

import 'package:api_client/api_client.dart';
import 'package:clock/clock.dart';
import 'package:design_system/design_system.dart';
import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/store_policy.dart';
import '../links/current_location.dart';
import '../links/locate_card.dart';
import '../links/offer_card.dart';
import '../offline/local_model_runtime.dart';
import '../offline/offline_brain.dart';
import '../offline/offline_outbox.dart';
import '../offline/offline_safety.dart';
import '../offline/offline_settings.dart';
import '../desktop/desktop_agent.dart';
import '../expenses/expenses_page.dart';
import '../market/market_page.dart';
import '../tasks/tasks_page.dart';
import '../stories/story_page.dart';
import '../plugins/plugins_page.dart';
import '../safety/report_sheet.dart';
import '../study/study_common.dart';
import '../study/study_page.dart';
import '../auth/auth_screen.dart';
import '../auth/account_email_panel.dart';
import '../auth/devices_page.dart';
import '../voice/voice_call_screen.dart';
import '../voice/voice_session.dart';
import '../voice/device_voice.dart';
import 'card_maker.dart';
import 'dictation_bar.dart';
import 'dictation_engine.dart';
import '../voice/natural_voice.dart';
import '../notifications/push_registration.dart';
import '../share/shared_inbox.dart';
import '../security/app_lock.dart';
import '../settings/theme_settings.dart';
import '../octopus/floating_octopus.dart';
import '../octopus/my_octopus_page.dart';
import '../octopus/octopus_store.dart';
import '../usage/balance_orb.dart';
import '../usage/ledger_sheet.dart';
import '../usage/card_payment.dart';
import '../usage/invite_page.dart';
import '../usage/lypay_page.dart';
import '../usage/pending_invite.dart';
import '../usage/subscribe_sheet.dart';
import '../usage/usage_sheet.dart';
import '../usage/wallet_sheet.dart';
import '../../core/api_configuration.dart';
import '../voice/live/live_call.dart';
import '../voice/live/live_call_screen.dart';
import '../voice/live/voice_choice.dart';
import '../voice/live/translate_language.dart';
import 'chat_cache.dart';
import '../memory/memory_page.dart';
import 'chat_sidebar.dart';
import 'drawing_card.dart';
import 'image_paste.dart';
import 'message_bubble.dart';
import 'picture_save.dart';
import 'picture_viewer.dart';
import 'pictures.dart';
import 'share_chat.dart';
import 'share_reply.dart';
import 'reply_level.dart';
import 'snap_lens.dart';
import 'chat_folders.dart';
import 'first_run_tour.dart';
import 'starters.dart';

class _PendingText {
  _PendingText(
    this.content,
    this.position,
    this.messageKey,
    this.conversationKey,
    this.conversationId, {
    this.voice = false,
    this.persona,
    this.studySubject,
    this.studyGrade,
    this.level,
    this.search = false,
    this.photo,
    this.document,
    this.documentName,
    this.opener,
    this.lens,
    this.deep = false,
  });

  /// «تفكير عميق» was on when this was sent.
  final bool deep;

  /// The warm question from «ذاكرتي» this new chat opened with.
  final int? opener;
  final String? lens;
  final Uint8List? document;
  final String? documentName;
  final String content;
  final String? persona;
  final String? studySubject;
  final String? studyGrade;
  final String? level;
  final bool search;
  final Uint8List? photo;
  final bool voice;
  final int position;

  /// A new key after the server gave up on the old one, so «try again»
  /// is a fresh request instead of the same failed one.
  String messageKey;

  /// Tries made after the server could not answer.
  int rescues = 0;
  final String conversationKey;
  int? conversationId;
  bool canRetry = false;
}

/// Keep server content verbatim while interface notices follow language changes.
class _Reply {
  _Reply.server(
    this.content, {
    this.id,
    this.rating,
    this.quote,
    this.onDevice = false,
    this.thoughts,
    this.thoughtSeconds,
  }) : notice = null,
       typing = false,
       live = false;

  /// The reply as the model is still writing it (no actions yet).
  _Reply.live(
    this.content, {
    this.onDevice = false,
    this.thoughts,
    this.thoughtSeconds,
  }) : notice = null,
       id = null,
       quote = null,
       typing = false,
       live = true;
  _Reply.notice(this.notice)
    : content = null,
      thoughts = null,
      thoughtSeconds = null,
      onDevice = false,
      id = null,
      quote = null,
      typing = false,
      live = false;

  /// The reply is being written: shown as moving dots.
  _Reply.typing()
    : notice = ((l10n) => l10n.preparingReply),
      thoughts = null,
      thoughtSeconds = null,
      onDevice = false,
      content = null,
      id = null,
      quote = null,
      typing = true,
      live = false;

  /// A hard ask: the model thinks before it writes, shown with its own words.
  _Reply.thinking({this.thoughts})
    : notice = ((l10n) => l10n.thinkingReply),
      thoughtSeconds = null,
      onDevice = false,
      content = null,
      id = null,
      quote = null,
      typing = true,
      live = false;

  final bool typing;
  final bool live;

  /// «تفكير عميق»: what the model thought before answering, and for how long.
  final String? thoughts;
  final int? thoughtSeconds;

  /// Written by the small model on the phone with no internet («رد بلا نت»).
  final bool onDevice;

  /// An order a linked app prepared, shown as a card with «تأكيد».
  final Map<String, dynamic>? quote;
  final String? content;
  final String Function(ChatFlexLocalizations)? notice;

  /// Server id of the assistant message, used for 👍 / 👎.
  final int? id;
  String? rating;

  String resolve(ChatFlexLocalizations l10n) => content ?? notice!(l10n);
}

/// A photo in the chat: the bytes when it was just sent from this phone,
/// or where to fetch it from the server for saved chats.
class _Photo {
  const _Photo.local(Uint8List this.bytes)
    : conversationId = null,
      messageId = null;
  const _Photo.remote(int this.conversationId, int this.messageId)
    : bytes = null;
  final Uint8List? bytes;
  final int? conversationId;
  final int? messageId;
}

Future<PickedPhoto?> _pickWithImagePicker(bool camera) async {
  final file = await ImagePicker().pickImage(
    source: camera ? ImageSource.camera : ImageSource.gallery,
    maxWidth: 1600,
    maxHeight: 1600,
    imageQuality: 82,
  );
  if (file == null) return null;
  return (bytes: await file.readAsBytes(), name: file.name);
}

class ChatScreen extends StatefulWidget {
  const ChatScreen({
    super.key,
    this.api,
    this.voiceDevice,
    this.dictationAudio,
    this.cache,
    this.share,
    this.pickPhoto,
    this.imagePaste,
    this.push,
    this.shares,
    this.tour,
    this.offline,
    this.outbox,
  });

  /// «وضع بلا إنترنت»: the model on the phone and the replies waiting to sync.
  @visibleForTesting
  final OfflineBrain? offline;
  @visibleForTesting
  final OfflineOutbox? outbox;

  /// The three-step welcome on first open. Null: shown in the real app
  /// (no test [api]) only.
  @visibleForTesting
  final bool? tour;

  /// «شارك لـ ChatFlex»: what other apps share. Null = the iOS Share Extension.
  @visibleForTesting
  final SharedInbox? shares;

  @visibleForTesting
  final PushRegistration? push;

  @visibleForTesting
  final Future<PickedPhoto?> Function(bool camera)? pickPhoto;

  @visibleForTesting
  final ImagePaste? imagePaste;

  @visibleForTesting
  final ShareSender? share;

  @visibleForTesting
  final ChatFlexApiClient? api;
  @visibleForTesting
  final ChatCache? cache;
  @visibleForTesting
  final VoiceDevice? voiceDevice;

  /// The microphone for the strong dictation engine (tests pass a fake).
  @visibleForTesting
  final DictationAudio? dictationAudio;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> with WidgetsBindingObserver {
  final _input = DictationTextController();
  final _composerFocus = FocusNode();
  final _messages = <String>[];
  final _answers = <_Reply>[];
  final _storage = FlutterSecureStorage(
    mOptions: MacOsOptions(usesDataProtectionKeychain: false),
  );
  Map<String, dynamic>? _user;
  List<Map<String, dynamic>> _history = [];
  int? _conversationId;
  Uint8List? _image;

  /// A photo for the octopus to look at, waiting in the message box.
  PickedPhoto? _photo;
  late final _imagePaste = widget.imagePaste ?? ImagePaste();

  /// The paste being loaded; a newer paste, removing it or a new chat ends it.
  Object? _pasting;

  /// Send was tapped while the pasted picture was still loading.
  bool _sendWhenPasted = false;

  /// «صوّر وافهم»: what the photo is of, when it came from that sheet.
  SnapLens? _lens;

  /// A PDF, Word or text file attached to the next message.
  ({Uint8List bytes, String name})? _document;

  /// Photos shown in the chat, by turn.
  final _photos = <int, _Photo>{};
  final _scaffold = GlobalKey<ScaffoldState>();

  /// The octopus's emoji on a customer message (👍 ❤️ 😂 …), by turn.
  final _reactions = <int, String>{};

  /// Quiet retries after a weak connection, so waits grow: 3, 6, 12… s.
  int _networkTries = 0;
  final _photoBytes = <String, Future<Uint8List>>{};
  String? _filename;
  Uint8List? _quotedImage;
  String? _quotedFilename;
  String? _quotedPrompt;
  String? _requestKey;
  bool _busy = false;
  bool _awaitingReply = false;
  bool _loadingConversation = false;
  bool _openingVoice = false;

  /// Replies a visitor got without an account; the sign-up sheet shows at 4.
  int _guestReplies = 0;
  bool _voiceLimitHit = false;
  _PendingText? _pendingText;
  ChatPersona _persona = ChatPersona.chat;

  /// «ذاكرتي»: on/off (null until known) and a question waiting for a new chat.
  bool? _memoryEnabled;
  Map<String, dynamic>? _opener;
  ReplyLevel _level = ReplyLevel.auto;

  /// «تفكير عميق» is on: the next messages think long and show their steps.
  bool _deep = false;

  /// «ابحث في الويب» is on for the next messages (from the + menu).
  bool _webSearch = false;

  /// «وضع الدراسة» is on: replies follow the tutor rules for this subject.
  StudyChatRequest? _study;

  /// The Libyan tools extension (dollar, prayer times, weather), on by default.
  bool _libyaTools = true;
  Map<String, dynamic>? _balance;
  bool _lowBalanceDismissed = false;

  /// «أخطبوطي»: the customer's own octopus, floating at the top of the chat.
  late final OctopusStore _octopus = OctopusStore(
    load: () =>
        _user == null ? Future.error(StateError('signed out')) : _api.octopus(),
    save: (look) => _api.saveOctopus(look),
  );

  /// How the floating octopus feels about the latest reply, and a counter
  /// that makes it hop when a new reply arrives.
  OctopusFeeling _octopusFeeling = OctopusFeeling.neutral;
  String? _octopusEmoji;
  int _octopusReactions = 0;
  Timer? _octopusCalm;
  int _generation = 0;
  late final ChatFlexApiClient _api;
  late final ChatCache _cache = widget.cache ?? ChatCache();
  late final PushRegistration _push = widget.push ?? PushRegistration();
  SharedInbox? _shares;

  /// No internet right now: saved chats can still be read, and an unsent
  /// message waits and is sent again by itself.
  bool _offline = false;
  Timer? _retryTimer;

  late final OfflineBrain _brain = widget.offline ?? OfflineBrain.instance;
  late final OfflineOutbox _outbox = widget.outbox ?? OfflineOutbox.instance;
  StreamSubscription<void>? _networkBack;

  /// A chat started with no internet: every message in it shares this key,
  /// so the server makes one chat for them when they sync.
  String? _offlineChatKey;

  AppLockSettings? _lockSettings;
  int _lockSignOuts = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final lock = AppLockScope.maybeOf(context);
    if (!identical(lock, _lockSettings)) {
      _lockSettings?.removeListener(_lockChanged);
      _lockSettings = lock?..addListener(_lockChanged);
      _lockSignOuts = lock?.signOuts ?? 0;
    }
  }

  /// Signed out from the lock screen: forget the account on this phone.
  void _lockChanged() {
    final lock = _lockSettings;
    if (lock == null || lock.signOuts == _lockSignOuts || !mounted) return;
    _lockSignOuts = lock.signOuts;
    _api.setToken(null);
    unawaited(_cache.clear());
    _newChat();
    setState(() {
      _user = null;
      _opener = null;
      _memoryEnabled = null;
      unawaited(_octopus.reset());
      _history = [];
      _balance = null;
    });
  }

  @override
  void initState() {
    super.initState();
    libyaToolsOn().then((on) {
      if (mounted) _libyaTools = on;
    });
    WidgetsBinding.instance.addObserver(this);
    _imagePaste.listen((picture) => unawaited(_pastePhoto(picture)));
    _composerFocus.addListener(_composerFocusChanged);
    if (kIsWeb) unawaited(PendingInvite.capture(Uri.base));
    if (kIsWeb) unawaited(SharedChatLink.capture(Uri.base));
    _api = widget.api ?? ChatFlexApiClient(baseUrl: ApiConfiguration.baseUrl);
    unawaited(_octopus.restore());
    unawaited(
      _restoreSession().whenComplete(() {
        _listenForShares();
        unawaited(_syncOffline());
        if (mounted &&
            (widget.tour ?? (widget.api == null && FirstRunTour.automatic))) {
          unawaited(FirstRunTour.maybeShow(context));
        }
      }),
    );
    if (!kIsWeb) {
      unawaited(_brain.start());
      _networkBack = _brain.networkBack.listen((_) {
        _retryWaiting();
        unawaited(_syncOffline());
      });
    }
    _push.listen(_openFromNotification);
  }

  /// Shares are read after the session is restored, so a signed-in person is
  /// not taken for a visitor.
  void _listenForShares() {
    if (!mounted) return;
    final shares =
        widget.shares ?? (SharedInbox.supported ? SharedInbox() : null);
    if (shares == null) return;
    _shares = shares;
    unawaited(shares.listen(_openShared, onError: _sharedPhotoFailed));
  }

  /// Something shared from another app opens a new chat: text or a link waits
  /// in the message box (not sent) so a question can be added; a photo waits
  /// as the picture to ask about.
  void _openShared(SharedItem item) {
    if (!mounted) return;
    if (_user == null) {
      unawaited(_offerAccount(advanced: true));
      return;
    }
    // A friend's shared-chat link shared from WhatsApp: open the chat itself.
    final sharedToken = SharedChatLink.tokenIn(item.text ?? '');
    if (sharedToken != null && item.photo == null) {
      unawaited(_continueShared(sharedToken));
      return;
    }
    _newChat();
    final text = item.text;
    final photo = item.photo;
    setState(() {
      if (photo != null) _photo = (bytes: photo, name: item.photoName);
      final words = text ?? '';
      _input.value = TextEditingValue(
        text: words,
        selection: TextSelection.collapsed(offset: words.length),
      );
    });
  }

  void _sharedPhotoFailed() {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(context.l10n.photoFailed)));
  }

  /// A tapped notification opens what it is about.
  void _openFromNotification(Map<String, dynamic> data) {
    if (!mounted || _user == null) return;
    final conversation = data['conversation_id'];
    if (conversation is int) {
      _loadConversation(conversation);
    } else if (data['screen'] == 'wallet') {
      _wallet();
    } else if (data['screen'] == 'invite') {
      _invite();
    } else if (data['screen'] == 'market') {
      _openMarket();
    } else if (data['screen'] == 'tasks') {
      _openTasks();
    } else if (data['screen'] == 'study') {
      _openStudy();
    } else if (data['screen'] == 'memory') {
      _openMemory();
    }
  }

  void _registerPush() {
    unawaited(
      _push.register(
        _api,
        locale: Localizations.localeOf(context).languageCode,
      ),
    );
    unawaited(_redeemPendingInvite());
    unawaited(_openPendingShare());
  }

  /// «كمّلها في شات فليكس» on a shared chat's web page brought this visitor:
  /// once signed in, the chat opens as their own.
  Future<void> _openPendingShare() async {
    final token = await SharedChatLink.take();
    if (token != null && mounted) await _continueShared(token);
  }

  /// A friend's shared chat becomes one of this account's chats and opens.
  Future<void> _continueShared(String token) async {
    final messenger = ScaffoldMessenger.of(context);
    final l10n = context.l10n;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(l10n.sharedChatOpening)));
    try {
      final id = await _api.continueSharedConversation(token);
      if (!mounted) return;
      await _loadConversation(id);
      unawaited(_refreshHistoryQuietly());
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(l10n.sharedChatOpened)));
    } catch (error) {
      final gone = error is DioException && error.response?.statusCode == 404;
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(gone ? l10n.sharedChatGone : l10n.shareChatFailed),
          ),
        );
    }
  }

  Future<void> _refreshHistoryQuietly() async {
    try {
      final history = await _api.conversations();
      if (mounted) setState(() => _setHistory(history));
    } catch (_) {}
  }

  /// «شارك الدردشة»: a link to this chat as it is now, sent from the sheet.
  Future<void> _shareChat(int id) async {
    final messenger = ScaffoldMessenger.of(context);
    final l10n = context.l10n;
    try {
      final url = await _api.shareConversation(id);
      if (!mounted) return;
      await showShareChat(
        context,
        url: url,
        stop: () => _api.stopSharingConversation(id),
        send: widget.share ?? systemShare,
      );
    } catch (_) {
      messenger.showSnackBar(SnackBar(content: Text(l10n.shareChatFailed)));
    }
  }

  /// Opened from a friend's invite link: their code is entered after sign-in,
  /// and the welcome gift of free messages is announced.
  Future<void> _redeemPendingInvite() async {
    try {
      if (!await PendingInvite.redeem(_api.joinReferral) || !mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(context.l10n.inviteWelcomeGift)));
      unawaited(_refreshBalance());
    } catch (_) {
      // Offline: the code stays on the device for next time.
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _retryWaiting();
      unawaited(_syncOffline());
    }
  }

  static bool _noConnection(Object error) =>
      error is DioException && error.response == null;

  void _setHistory(List<Map<String, dynamic>> history) {
    _history = history;
    unawaited(_cache.saveHistory(history));
  }

  Future<void> _restoreSession() async {
    if (kIsWeb) return;
    final String? token;
    try {
      token = await _storage.read(key: 'chatflex_session');
    } catch (_) {
      return;
    }
    if (token == null) return;
    final signOuts = _lockSignOuts;
    _api.setToken(token);
    unawaited(DesktopAgent.instance.start());
    // What this phone already knows shows at once; the server's answer
    // replaces it a moment later, so a slow network never delays the start.
    // Both start together, so neither waits for the other.
    var answered = false;
    final showing = _showCachedAccount(
      () => answered || _lockSignOuts != signOuts,
    );
    try {
      final (user, history) = await (
        _api.currentUser(),
        _api.conversations(),
      ).wait;
      answered = true;
      // Signed out from the lock screen meanwhile.
      if (!mounted || _lockSignOuts != signOuts) return;
      unawaited(_cache.saveUser(user));
      setState(() {
        _user = user;
        _setHistory(history);
        _offline = false;
      });
      unawaited(_refreshBalance());
      unawaited(_loadMemory());
      unawaited(_octopus.refresh());
      _registerPush();
    } on ParallelWaitError catch (failed) {
      final (AsyncError? a, AsyncError? b) =
          failed.errors as (AsyncError?, AsyncError?);
      final errors = [?a?.error, ?b?.error];
      final cached = await showing;
      if (!mounted || _lockSignOuts != signOuts) return;
      // Only the server saying «this session is over» signs the person out;
      // no internet or a server that is restarting does not.
      if (errors.any(_signedOutByServer)) {
        _api.setToken(null);
        unawaited(_cache.clear());
        setState(() {
          _user = null;
          _history = [];
        });
      } else if (!cached) {
        _api.setToken(null);
      } else {
        setState(() => _offline = errors.any(_noConnection));
      }
    }
  }

  /// The account and chats kept on this phone, unless it is [late] by then.
  Future<bool> _showCachedAccount(bool Function() late) async {
    final user = await _cache.user();
    if (user == null) return false;
    final history = await _cache.history() ?? [];
    if (!mounted || late()) return true;
    setState(() {
      _user = user;
      _history = history;
    });
    return true;
  }

  static bool _signedOutByServer(Object error) =>
      error is DioException &&
      const {401, 403}.contains(error.response?.statusCode);

  /// Pin, rename, file in a folder or delete a chat from the side list.
  Future<void> _manageConversation(
    Map<String, dynamic> chat,
    String action,
  ) async {
    final id = chat['id'] as int;
    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    try {
      switch (action) {
        case 'share':
          await _shareChat(id);
          return;
        case 'pin':
          await _api.updateConversation(id, pinned: chat['pinned'] != true);
        case 'rename':
          final title = await _askTitle(chat['title'] as String);
          if (title == null) return;
          await _api.updateConversation(id, title: title);
        case 'folder':
          final folder = await showModalBottomSheet<String>(
            context: context,
            isScrollControlled: true,
            showDragHandle: true,
            builder: (context) => FolderSheet(
              current: folderOf(chat),
              folders: foldersIn(_history),
            ),
          );
          if (folder == null) return;
          await _api.updateConversation(id, folder: folder);
        case 'delete':
          final sure = await showDialog<bool>(
            context: context,
            builder: (context) => AlertDialog(
              title: Text(l10n.deleteConversationTitle),
              content: Text(l10n.deleteConversationBody),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: Text(l10n.cancel),
                ),
                FilledButton(
                  key: const ValueKey('confirm-delete-conversation'),
                  style: FilledButton.styleFrom(
                    backgroundColor: Theme.of(context).colorScheme.error,
                  ),
                  onPressed: () => Navigator.pop(context, true),
                  child: Text(l10n.deleteConversation),
                ),
              ],
            ),
          );
          if (sure != true) return;
          await _api.deleteConversation(id);
          unawaited(_cache.forget(id));
          if (id == _conversationId) _newChat();
      }
      final history = await _api.conversations();
      if (mounted) setState(() => _setHistory(history));
    } catch (_) {
      messenger.showSnackBar(SnackBar(content: Text(l10n.requestFailed)));
    }
  }

  Future<String?> _askTitle(String current) => showDialog<String>(
    context: context,
    builder: (context) => _RenameDialog(current: current),
  );

  /// Sends a message that is waiting for the internet again.
  void _retryWaiting() {
    _retryTimer?.cancel();
    _retryTimer = null;
    final pending = _pendingText;
    if (!mounted || pending == null || !pending.canRetry || _busy) return;
    _dispatchText(pending, _generation);
  }

  Future<void> _openAccount({bool register = false}) async {
    if (kIsWeb) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(context.l10n.webLoginPlanned)));
      return;
    }
    if (_user != null) {
      showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * .9,
        ),
        builder: (sheetContext) => SafeArea(
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AccountEmailPanel(
                  api: _api,
                  user: _user!,
                  onUpdated: (user) {
                    if (mounted) setState(() => _user = user);
                  },
                ),
                const Divider(),
                ListTile(
                  key: const ValueKey('account-usage'),
                  leading: const Icon(Icons.donut_small_rounded),
                  title: Text(context.l10n.usagePlan),
                  subtitle: Text(context.l10n.usagePlanHint),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    _usage();
                  },
                ),
                if (StorePolicy.purchases)
                  ListTile(
                    key: const ValueKey('account-payments'),
                    leading: const Icon(Icons.credit_card_rounded),
                    title: Text(context.l10n.plansPayments),
                    subtitle: Text(context.l10n.paymentMethodsHint),
                    onTap: () {
                      Navigator.pop(sheetContext);
                      _wallet();
                    },
                  ),
                ListTile(
                  key: const ValueKey('account-devices'),
                  leading: const Icon(Icons.devices_rounded),
                  title: Text(context.l10n.devicesTitle),
                  subtitle: Text(context.l10n.devicesHint),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => DevicesPage(api: _api),
                      ),
                    );
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.settings_outlined),
                  title: Text(context.l10n.settings),
                  subtitle: Text(context.l10n.settingsHint),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    _settings();
                  },
                ),
                const Divider(),
                if (AppLockScope.maybeOf(sheetContext) case final lock?)
                  FutureBuilder<bool>(
                    future: lock.supported(),
                    builder: (context, snapshot) => snapshot.data != true
                        ? const SizedBox.shrink()
                        : ListenableBuilder(
                            listenable: lock,
                            builder: (context, _) => SwitchListTile(
                              key: const ValueKey('app-lock-switch'),
                              secondary: const Icon(Icons.lock_outline_rounded),
                              title: Text(context.l10n.appLockTitle),
                              subtitle: Text(context.l10n.appLockHint),
                              value: lock.enabled,
                              onChanged: (value) => lock.setEnabled(
                                value,
                                context.l10n.appLockReason,
                              ),
                            ),
                          ),
                  ),
                ListTile(
                  key: const ValueKey('delete-account'),
                  leading: const Icon(
                    Icons.delete_forever_rounded,
                    color: ChatFlexColors.danger,
                  ),
                  title: Text(
                    context.l10n.deleteAccount,
                    style: const TextStyle(color: ChatFlexColors.danger),
                  ),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    _deleteAccount();
                  },
                ),
                ListTile(
                  leading: Icon(Icons.logout),
                  title: Text(
                    context.l10n.logoutNamed(_user!['name'] as Object),
                  ),
                  onTap: () async {
                    Navigator.pop(sheetContext);
                    final lock = AppLockScope.maybeOf(context);
                    var revoked = true;
                    await _push.forget(_api);
                    try {
                      await _api.logout();
                    } catch (_) {
                      revoked = false;
                    }
                    try {
                      await _storage.delete(key: 'chatflex_session');
                      _api.setToken(null);
                      unawaited(_cache.clear());
                      unawaited(lock?.turnOff());
                      if (mounted) {
                        _newChat();
                        setState(() {
                          _user = null;
                          _opener = null;
                          _memoryEnabled = null;
                          unawaited(_octopus.reset());
                          _history = [];
                          _offline = false;
                          _balance = null;
                          _lowBalanceDismissed = false;
                        });
                        if (!revoked) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(context.l10n.localLogoutOnly),
                            ),
                          );
                        }
                      }
                    } catch (_) {
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(context.l10n.logoutError)),
                        );
                      }
                    }
                  },
                ),
              ],
            ),
          ),
        ),
      );
      return;
    }
    final result = await Navigator.of(context).push<Map<String, dynamic>>(
      MaterialPageRoute(
        builder: (_) => AuthScreen(api: _api, register: register),
      ),
    );
    if (result == null) return;
    final token = result['token'] as String;
    _api.setToken(token);
    unawaited(DesktopAgent.instance.start());
    try {
      await _storage.write(key: 'chatflex_session', value: token);
      final history = await _api.conversations();
      if (mounted) {
        setState(() {
          _user = result['user'] as Map<String, dynamic>;
          _setHistory(history);
        });
        unawaited(_cache.saveUser(_user!));
        _registerPush();
        unawaited(_loadMemory());
        if (_messages.isNotEmpty) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(context.l10n.guestMessagesUnsaved)),
          );
        }
      }
    } catch (_) {
      try {
        await _api.logout();
      } catch (_) {}
      try {
        await _storage.delete(key: 'chatflex_session');
      } catch (_) {}
      _api.setToken(null);
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(context.l10n.sessionSaveError)));
      }
    }
  }

  Future<void> _loadConversation(int id) async {
    final generation = ++_generation;
    setState(() {
      if (_awaitingReply && _answers.isNotEmpty) {
        _answers.last = _Reply.notice((l10n) => l10n.reopenConversation);
      }
      _busy = false;
      _awaitingReply = false;
      _loadingConversation = true;
      _image = null;
      _filename = null;
      _quotedImage = null;
      _requestKey = null;
      _pendingText = null;
    });
    List<Map<String, dynamic>>? messages;
    var fromPhone = false;
    // Kept on this phone: readable at once while the server's copy arrives.
    // One with a card or a picture still being made waits for the server.
    var shown = 0;
    var answered = false;
    final kept = _cache.messages(id);
    unawaited(
      kept.then((saved) {
        if (!mounted ||
            answered ||
            generation != _generation ||
            saved == null ||
            saved.isEmpty ||
            saved.any((m) => '${m['content']}'.contains('[['))) {
          return;
        }
        _showMessages(id, saved);
        shown = _messages.length;
      }),
    );
    try {
      messages = await _api.conversationMessages(id);
      answered = true;
      unawaited(_cache.saveMessages(id, messages));
    } catch (error) {
      if (_noConnection(error)) {
        messages = await kept;
        fromPhone = messages != null;
      }
    }
    if (!mounted || generation != _generation) return;
    // Already writing in the copy from the phone: leave it on the screen.
    if (shown > 0 &&
        (messages == null || fromPhone || _busy || _messages.length != shown)) {
      if (fromPhone) setState(() => _offline = true);
      return;
    }
    if (messages == null) {
      setState(() => _loadingConversation = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.l10n.conversationLoadError)),
      );
      return;
    }
    _showMessages(id, messages, fromPhone: fromPhone);
  }

  /// Puts a saved chat's messages on the screen.
  void _showMessages(
    int id,
    List<Map<String, dynamic>> loaded, {
    bool fromPhone = false,
  }) {
    setState(() {
      if (fromPhone) _offline = true;
      _conversationId = id;
      _offlineChatKey = null;
      _loadingConversation = false;
      final storedPersona = _history
          .where((chat) => chat['id'] == id)
          .firstOrNull?['persona'];
      _persona = ChatPersona.fromApi(storedPersona);
      // A study chat opens with the tutor on again.
      _study = storedPersona == 'study'
          ? _study ??
                StudyChatRequest(
                  subject: 'general',
                  subjectName: tr(context, 'وضع الدراسة', 'Study mode'),
                )
          : null;
      _messages.clear();
      _answers.clear();
      _photos.clear();
      _reactions.clear();
      for (var i = 0; i + 1 < loaded.length; i += 2) {
        final question = loaded[i];
        if (question['has_image'] == true && question['id'] is int) {
          _photos[_messages.length] = _Photo.remote(id, question['id'] as int);
        }
        if (question['reaction'] case final String reaction) {
          _reactions[_messages.length] = reaction;
        }
        _messages.add(question['content'] as String);
        final reply = loaded[i + 1];
        _answers.add(
          _Reply.server(
            reply['content'] as String,
            id: reply['id'] is int ? reply['id'] as int : null,
            rating: reply['rating'] as String?,
            onDevice: reply['on_device'] == true,
            quote: reply['quote'] is Map<String, dynamic>
                ? reply['quote'] as Map<String, dynamic>
                : null,
            thoughts: reply['thinking'] as String?,
            thoughtSeconds: (reply['thinking_seconds'] as num?)?.toInt(),
          ),
        );
      }
    });
  }

  @override
  void dispose() {
    _octopusCalm?.cancel();
    _octopus.dispose();
    _lockSettings?.removeListener(_lockChanged);
    WidgetsBinding.instance.removeObserver(this);
    _retryTimer?.cancel();
    unawaited(_networkBack?.cancel());
    unawaited(_shares?.dispose());
    _dictationLimitTimer?.cancel();
    _dictationRestart?.cancel();
    if (_dictating) {
      unawaited(
        _serverDictation?.cancel() ?? _dictationDevice.cancelListening(),
      );
    }
    unawaited(_recorderAudio?.stop());
    if (_readingAloud != null) unawaited(_dictationDevice.stopSpeaking());
    _input.dispose();
    _imagePaste.dispose();
    _composerFocus.dispose();
    super.dispose();
  }

  bool _dictating = false;
  double _dictationLevel = 0;
  String _dictationBefore = '';
  DictationStage _dictationStage = DictationStage.listening;

  /// The strong engine's session while it is writing (null = the phone's own).
  ServerDictation? _serverDictation;
  RecorderDictationAudio? _recorderAudio;

  /// After dictation: what was said (to fix doubtful words or say it again).
  ({String before, String said})? _dictationReview;

  /// The server's dictation settings, asked once in a while.
  Map<String, dynamic>? _dictationConfig;
  DateTime? _dictationConfigAt;

  /// How long one dictation may stay open. The phone's recognizer gives up
  /// after a pause or about a minute, so it is quietly started again until
  /// the customer taps stop or this time is up.
  static const dictationLimit = Duration(minutes: 5);

  /// False once dictation is stopped, so the recognizer is not restarted.
  bool _dictationKeepGoing = false;
  int _dictationRun = 0;
  Timer? _dictationLimitTimer;
  Timer? _dictationRestart;

  /// Closes dictation for good: no restart, no more words.
  void _endDictation() {
    _dictationKeepGoing = false;
    _dictationLimitTimer?.cancel();
    _dictationRestart?.cancel();
    _input.guessFrom = null;
    if (_dictating && mounted) {
      setState(() {
        _dictating = false;
        _dictationStage = DictationStage.listening;
      });
    }
    _dictating = false;
    _dictationStage = DictationStage.listening;
  }

  /// The reply being read aloud by the phone voice, if any.
  int? _readingAloud;

  /// The reply is still on its way: stop waiting for it, like ChatGPT's ■.
  /// The answer that may still arrive is ignored; the message can be edited.
  void _stopReply() {
    if (!_busy) return;
    HapticFeedback.selectionClick();
    _retryTimer?.cancel();
    _retryTimer = null;
    setState(() {
      _generation++;
      _busy = false;
      _awaitingReply = false;
      _pendingText = null;
      if (_answers.isNotEmpty && _answers.last.content == null) {
        _answers[_answers.length - 1] = _Reply.notice(
          (l10n) => l10n.replyStopped,
        );
      }
    });
  }

  /// Long press on the customer's own message.
  void _userMessageMenu(int turn) {
    if (turn >= _messages.length) return;
    final text = _ownText(turn);
    final waiting = _busy && turn == _messages.length - 1;
    HapticFeedback.mediumImpact();
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (waiting)
              ListTile(
                key: const ValueKey('message-stop'),
                leading: const Icon(Icons.stop_circle_outlined),
                title: Text(sheet.l10n.stopReply),
                onTap: () {
                  Navigator.pop(sheet);
                  _stopReply();
                },
              ),
            ListTile(
              key: const ValueKey('message-edit'),
              leading: const Icon(Icons.edit_outlined),
              title: Text(sheet.l10n.editMessage),
              onTap: () {
                Navigator.pop(sheet);
                _editMessage(turn);
              },
            ),
            ListTile(
              key: const ValueKey('message-copy'),
              leading: const Icon(Icons.copy_rounded),
              title: Text(sheet.l10n.copyMessage),
              onTap: () {
                Navigator.pop(sheet);
                unawaited(_copyReply(text));
              },
            ),
          ],
        ),
      ),
    );
  }

  /// The customer's own words, without the attached file line.
  String _ownText(int turn) =>
      _messages[turn].replaceFirst(RegExp(r'\n📎 .*$'), '');

  /// Puts the customer's message back in the box to change and resend.
  void _editMessage(int turn) {
    if (turn >= _messages.length) return;
    if (_busy && turn == _messages.length - 1) _stopReply();
    final text = _ownText(turn);
    _input.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    _composerFocus.requestFocus();
  }

  Future<void> _copyReply(String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(context.l10n.copied)));
  }

  /// A reply with pictures is shared as the pictures themselves (full
  /// quality) with its Arabic words; other replies as the branded card.
  void _shareReply(int turn, String text) {
    final words = MessageBubble.readable(text);
    final pictures = MessageBubble.pictureUrls(text);
    if (pictures.isEmpty) {
      showShareReply(
        context,
        question: _messages[turn],
        answer: words,
        send: widget.share,
      );
      return;
    }
    PictureSaver.instance.share(
      context,
      pictures,
      text: words.isEmpty
          ? '— ${context.l10n.sharedFromChatFlex} 🐙'
          : '$words\n\n— ${context.l10n.sharedFromChatFlex} 🐙',
    );
  }

  Future<void> _readAloud(int turn, String text) async {
    final device = _dictationDevice;
    final wasReading = _readingAloud;
    if (wasReading != null) {
      setState(() => _readingAloud = null);
      await device.stopSpeaking();
      if (wasReading == turn) return;
    }
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final l10n = context.l10n;
    final language = RegExp(r'[\u0600-\u06FF]').hasMatch(text) ? 'ar' : 'en';
    setState(() => _readingAloud = turn);
    try {
      await device.speak(text, language, () {});
    } catch (_) {
      messenger.showSnackBar(SnackBar(content: Text(l10n.readAloudFailed)));
    } finally {
      if (mounted && _readingAloud == turn) {
        setState(() => _readingAloud = null);
      }
    }
  }

  /// 👍 / 👎 on a reply. A 👎 reaches the owner's dialect teaching page.
  Future<void> _rate(_Reply reply, String rating) async {
    final conversation = _conversationId;
    final id = reply.id;
    if (conversation == null || id == null) return;
    final before = reply.rating;
    final next = rating == 'none' ? null : rating;
    setState(() => reply.rating = next);
    final messenger = ScaffoldMessenger.of(context);
    final l10n = context.l10n;
    try {
      await _api.rateMessage(conversation, id, rating);
      if (next == 'down') {
        // Optional: what the reply should have been. It helps teach Libo.
        final note = mounted ? await _askBadReplyNote() : null;
        if (note != null && reply.rating == 'down') {
          await _api.rateMessage(conversation, id, 'down', comment: note);
        }
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(l10n.badReplyThanks)));
      }
    } catch (_) {
      if (mounted) setState(() => reply.rating = before);
      messenger.showSnackBar(SnackBar(content: Text(l10n.requestFailed)));
    }
  }

  /// «بلّغ» under a reply or picture (App Store 1.2): the reason, then a
  /// confirmation that the ChatFlex team will review it.
  Future<void> _report(_Reply reply) async {
    final conversation = _conversationId;
    final id = reply.id;
    if (conversation == null || id == null) return;
    final choice = await showReportSheet(context);
    if (choice == null || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final failed = context.l10n.requestFailed;
    try {
      final thanks = await _api.reportMessage(
        conversation,
        id,
        choice.reason,
        note: choice.note,
      );
      if (mounted) showReportSent(context, thanks);
    } catch (_) {
      messenger.showSnackBar(SnackBar(content: Text(failed)));
    }
  }

  Future<String?> _askBadReplyNote() async {
    final note = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const _BadReplyNoteSheet(),
    );
    final text = note?.trim() ?? '';
    return text.isEmpty ? null : text;
  }

  /// The buttons under a drawn picture. «عدّلها» puts the words in the box
  /// for the customer to finish; the others add a new turn that draws.
  Future<void> _pictureAction(Uri url, PictureAction action) async {
    if (action == PictureAction.edit) {
      _prefill('عدّل الصورة: ');
      return;
    }
    final conversation = _conversationId;
    final turn = _answers.lastIndexWhere(
      (reply) =>
          reply.id != null && (reply.content ?? '').contains(url.toString()),
    );
    if (conversation == null || turn < 0 || _busy || _pendingText != null) {
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    final failed = context.l10n.requestFailed;
    try {
      final result = await _api.improvePicture(
        conversation,
        _answers[turn].id!,
        url.pathSegments.last,
        action.name,
      );
      final user = result['user'];
      final assistant = result['assistant'];
      if (!mounted || user is! Map || assistant is! Map) return;
      if (_conversationId != conversation) return;
      setState(() {
        _messages.add('${user['content']}');
        _answers.add(
          _Reply.server(
            '${assistant['content']}',
            id: (assistant['id'] as num?)?.toInt(),
          ),
        );
      });
    } catch (_) {
      messenger.showSnackBar(SnackBar(content: Text(failed)));
    }
  }

  /// Opens «ألبومي».
  void _openAlbum() =>
      Navigator.of(context)
          .push(MaterialPageRoute<void>(builder: (_) => AlbumPage(api: _api)));

  /// Puts a ready start of a request in the box, for the customer to finish.
  void _prefill(String text) {
    setState(() {
      _input.value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
    });
    _composerFocus.requestFocus();
  }

  /// Send the last question again for a fresh answer.
  void _askAgain(String question) {
    final draft = _input.value;
    _input.text = question;
    unawaited(_send());
    // _send takes the question synchronously; keep whatever was being typed.
    _input.value = draft;
  }

  VoiceDevice get _dictationDevice =>
      widget.voiceDevice ?? DeviceVoice.instance;

  void _setBox(String text, {int? guessFrom}) {
    _input.guessFrom = guessFrom;
    _input.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }

  static String _joinDictated(String before, String said) {
    if (before.isEmpty) return said;
    if (said.isEmpty) return before;
    return before.endsWith('\n') ? '$before$said' : '$before $said';
  }

  /// The server's dictation settings (strong engine, fixing pass), asked at
  /// most every few minutes. Null keeps the phone's own recognizer.
  Future<Map<String, dynamic>?> _dictationSettings() async {
    // Tests that drive a fake phone recognizer only.
    if (widget.voiceDevice != null && widget.dictationAudio == null) {
      return null;
    }
    final at = _dictationConfigAt;
    if (at != null && clock.now().difference(at) < const Duration(minutes: 5)) {
      return _dictationConfig;
    }
    try {
      _dictationConfig = await _api.dictationConfig().timeout(
        const Duration(seconds: 4),
      );
    } catch (_) {
      _dictationConfig = null;
    }
    _dictationConfigAt = clock.now();
    return _dictationConfig;
  }

  bool _dictationOpening = false;

  /// Speak instead of typing: the words land in the message box as you talk,
  /// to edit or send. A strong engine writes them when the account has it
  /// (otherwise the phone's own recognizer), spoken commands like «نقطة» and
  /// «سطر جديد» work, and a last pass fixes what was misheard. It keeps
  /// listening through pauses for up to [dictationLimit]. Tap ✓ to finish.
  Future<void> _toggleDictation() async {
    if (_dictating) {
      await _finishDictation();
      return;
    }
    if (_dictationOpening) return;
    _dictationOpening = true;
    try {
      FocusManager.instance.primaryFocus?.unfocus();
      unawaited(HapticFeedback.mediumImpact());
      _dictationReview = null;
      _input.clearMarks();
      final settings = await _dictationSettings();
      if (!mounted) return;
      if (!kIsWeb && settings?['engine'] is String) {
        if (await _startServerDictation()) return;
        if (!mounted) return;
      }
      await _startPhoneDictation();
    } finally {
      _dictationOpening = false;
    }
  }

  /// The strong engine: the phone records, the server writes each phrase.
  /// False when the microphone could not start (the phone's recognizer
  /// takes over).
  Future<bool> _startServerDictation() async {
    final audio =
        widget.dictationAudio ?? (_recorderAudio ??= RecorderDictationAudio());
    final language = Localizations.localeOf(context).languageCode == 'en'
        ? 'en'
        : 'ar';
    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    final trouble = tr(
      context,
      'مقطع من كلامك ما وصلش، عاوده لو سمحت.',
      'A bit of what you said did not come through, please say it again.',
    );
    try {
      if (!await audio.hasPermission()) {
        messenger.showSnackBar(
          SnackBar(content: Text(l10n.voicePermissionError)),
        );
        return true;
      }
    } catch (_) {
      return false;
    }
    if (!mounted) return true;
    _dictationBefore = _input.text;
    final before = _input.text.trimRight();
    final run = ++_dictationRun;
    bool current() => mounted && _dictating && run == _dictationRun;
    var warned = false;
    final session = ServerDictation(
      audio: audio,
      before: before,
      transcribe: (wav, context, partial) => _api.dictationTranscribe(
        wav,
        language: language,
        before: context,
        partial: partial,
      ),
      onText: (said, guess) {
        if (!current()) return;
        final done = _joinDictated(before, said);
        if (guess.isEmpty) {
          _setBox(done);
          return;
        }
        final text = _joinDictated(done, guess);
        _setBox(text, guessFrom: text.length - guess.length);
      },
      onLevel: (level) {
        if (current() && _dictationStage == DictationStage.listening) {
          setState(() => _dictationLevel = level);
        }
      },
      onTrouble: () {
        if (!current() || warned) return;
        warned = true;
        messenger.showSnackBar(SnackBar(content: Text(trouble)));
      },
    );
    setState(() {
      _dictating = true;
      _dictationLevel = 0;
      _dictationStage = DictationStage.listening;
      _serverDictation = session;
    });
    try {
      await session.start();
    } catch (_) {
      if (run == _dictationRun) {
        _serverDictation = null;
        _endDictation();
      }
      unawaited(session.cancel());
      return false;
    }
    _dictationLimitTimer?.cancel();
    _dictationLimitTimer = Timer(dictationLimit, () {
      if (current()) unawaited(_finishDictation());
    });
    return true;
  }

  /// The phone's own recognizer, restarted through pauses.
  Future<void> _startPhoneDictation() async {
    final device = _dictationDevice;
    final language = Localizations.localeOf(context).languageCode;
    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final locales = await device.initialize();
      final locale =
          VoiceSession.localeFor(locales, language) ??
          VoiceSession.localeFor(locales, 'ar') ??
          (locales.isEmpty ? null : locales.first);
      if (locale == null) throw const VoiceDeviceFailure(VoiceProblem.language);
      if (!mounted) return;
      _dictationBefore = _input.text;
      var base = _input.text.trimRight();
      final run = ++_dictationRun;
      final timer = clock.stopwatch()..start();
      var quickEnds = 0;
      bool current() => mounted && _dictating && run == _dictationRun;
      setState(() {
        _dictating = true;
        _dictationLevel = 0;
        _dictationStage = DictationStage.listening;
        _serverDictation = null;
      });
      _dictationKeepGoing = true;
      _dictationLimitTimer?.cancel();
      _dictationLimitTimer = Timer(dictationLimit, () {
        if (current()) unawaited(_finishDictation());
      });

      Future<void> stretch() async {
        var heard = '';
        var ended = false;
        final startedAt = timer.elapsed;
        void stretchEnded() {
          if (ended) return;
          ended = true;
          if (!current()) return;
          final words = heard.trim();
          if (words.isNotEmpty) base = DictationCommands.apply(base, words);
          if (!_dictationKeepGoing) {
            // ✓ is finishing: it closes dictation itself after the fix.
            if (_dictationStage == DictationStage.listening) _endDictation();
            return;
          }
          // A recognizer that ends at once again and again is broken (no
          // permission, no service): stop instead of spinning.
          final quick =
              words.isEmpty &&
              timer.elapsed - startedAt < const Duration(seconds: 1);
          quickEnds = quick ? quickEnds + 1 : 0;
          final left = dictationLimit - timer.elapsed;
          if (quickEnds >= 5 || left < const Duration(seconds: 2)) {
            _endDictation();
            return;
          }
          // A short breath lets the phone's recognizer settle first.
          _dictationRestart?.cancel();
          _dictationRestart = Timer(const Duration(milliseconds: 350), () {
            if (!current() || !_dictationKeepGoing) return;
            unawaited(
              stretch().catchError((Object _) {
                if (run == _dictationRun) _endDictation();
              }),
            );
          });
        }

        await device.listen(
          locale: locale,
          listenFor: dictationLimit - timer.elapsed,
          onResult: (words, _) {
            if (!current() || _dictationStage == DictationStage.polishing) {
              return;
            }
            heard = words;
            _setBox(DictationCommands.apply(base, words));
          },
          onLevel: (level) {
            if (current()) {
              setState(() => _dictationLevel = level.clamp(0.0, 1.0));
            }
          },
          onDone: stretchEnded,
          onError: stretchEnded,
        );
      }

      await stretch();
    } catch (_) {
      if (!mounted) return;
      _endDictation();
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.voicePermissionError)),
      );
    }
  }

  /// ✓: the last words land, then the fixing pass cleans what was misheard
  /// and marks the words it still doubts.
  Future<void> _finishDictation() async {
    if (!_dictating || _dictationStage != DictationStage.listening) return;
    unawaited(HapticFeedback.lightImpact());
    final run = _dictationRun;
    bool current() => mounted && _dictating && run == _dictationRun;
    final before = _dictationBefore.trimRight();
    final session = _serverDictation;
    _dictationKeepGoing = false;
    _dictationLimitTimer?.cancel();
    _dictationRestart?.cancel();
    setState(() => _dictationStage = DictationStage.finishing);
    if (session != null) {
      final said = await session.finish();
      if (!current()) return;
      _serverDictation = null;
      _setBox(_joinDictated(before, said));
    } else {
      // Late words from the last breath still land; only restarts stop.
      await _dictationDevice.stopListening();
      await Future<void>.delayed(const Duration(milliseconds: 350));
      if (!current()) return;
    }
    final text = _input.text;
    final said = text.startsWith(before)
        ? text.substring(before.length).trim()
        : '';
    final polish = _dictationConfig?['polish'] == true;
    if (said.isEmpty || !polish || !said.contains(RegExp(r'\s'))) {
      _endDictation();
      if (said.isNotEmpty) {
        setState(() => _dictationReview = (before: before, said: said));
      }
      return;
    }
    setState(() => _dictationStage = DictationStage.polishing);
    try {
      final fixed = await _api
          .dictationPolish(said)
          .timeout(const Duration(seconds: 12));
      if (!current()) return;
      if (_input.text != text) {
        _endDictation();
        return;
      }
      _setBox(_joinDictated(before, fixed.text));
      _input.unsure = fixed.unsure;
      unawaited(HapticFeedback.selectionClick());
      _endDictation();
      setState(() => _dictationReview = (before: before, said: fixed.text));
    } catch (_) {
      if (!current()) return;
      _endDictation();
      setState(() => _dictationReview = (before: before, said: said));
    }
  }

  /// ✕ while talking: stop and put the box back as it was. While the last
  /// words are being written or fixed: stop that and keep the text.
  void _cancelDictation() {
    if (!_dictating) return;
    final session = _serverDictation;
    _serverDictation = null;
    if (_dictationStage != DictationStage.listening) {
      _dictationRun++;
      unawaited(session?.cancel());
      _endDictation();
      return;
    }
    _dictationRun++;
    if (session != null) {
      unawaited(session.cancel());
    } else {
      unawaited(_dictationDevice.cancelListening());
    }
    final text = _dictationBefore;
    _endDictation();
    setState(() => _setBox(text));
  }

  /// «أعد»: put the box back as it was before and listen again.
  void _redoDictation() {
    final review = _dictationReview;
    if (review == null || _dictating) return;
    _input.clearMarks();
    _setBox(review.before);
    setState(() => _dictationReview = null);
    unawaited(_toggleDictation());
  }

  /// A doubtful word, fixed in one tap. The fix may teach the dictionary.
  Future<void> _fixDictatedWord(String word) async {
    final fixed = await askDictationFix(context, word);
    if (!mounted || fixed == null || fixed.isEmpty) return;
    final text = _input.text;
    final at = text.lastIndexOf(word);
    if (at < 0) return;
    _input.unsure = [
      for (final doubt in _input.unsure)
        if (doubt != word) doubt,
    ];
    _setBox(text.replaceRange(at, at + word.length, fixed));
    setState(() {
      final review = _dictationReview;
      if (review != null) {
        _dictationReview = (
          before: review.before,
          said: review.said.replaceFirst(word, fixed),
        );
      }
    });
    if (fixed != word) {
      unawaited(_api.dictationLearn(word, fixed).catchError((Object _) {}));
    }
  }

  /// A welcome card: ready examples go straight away, the others wait in
  /// the message box for the customer to finish.
  void _useExample(WelcomeExample example) {
    _input.text = example.prompt;
    _input.selection = TextSelection.collapsed(offset: example.prompt.length);
    if (example.send) {
      unawaited(_send());
    } else {
      _composerFocus.requestFocus();
    }
  }

  Future<void> _send() async {
    if (_pasting != null) {
      setState(() => _sendWhenPasted = true);
      return;
    }
    // Sending ends dictation, so late words can't refill the cleared box.
    if (_dictating) {
      _dictationRun++;
      final session = _serverDictation;
      _serverDictation = null;
      _endDictation();
      unawaited(session?.cancel() ?? _dictationDevice.cancelListening());
    }
    _dictationReview = null;
    _input.clearMarks();
    final photo = _photo;
    final document = _document;
    var value = _input.text.trim();
    final lens = photo == null ? null : _lens;
    if (value.isEmpty && photo != null) {
      value = lens?.question(context.l10n) ?? context.l10n.photoDefaultQuestion;
    }
    if (value.isEmpty && document != null) {
      value = context.l10n.documentDefaultQuestion;
    }
    if (value.isEmpty || _busy || _loadingConversation) return;
    if (_pendingText != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.l10n.previousMessagePending)),
      );
      return;
    }
    // A friend's shared-chat link: open it to continue instead of asking about it.
    final sharedToken = photo == null && document == null
        ? SharedChatLink.tokenIn(value)
        : null;
    if (sharedToken != null && _user != null && value.length < 160) {
      _input.clear();
      await _continueShared(sharedToken);
      return;
    }
    final image = _image;
    final filename = _filename;
    final generation = _generation;
    final guest = _user == null;
    setState(() {
      if (photo != null) _photos[_messages.length] = _Photo.local(photo.bytes);
      _photo = null;
      _lens = null;
      _document = null;
      _messages.add(document == null ? value : '$value\n📎 ${document.name}');
      _answers.add(
        image == null && !guest
            ? _Reply.typing()
            : _Reply.notice(
                (l10n) => image == null
                    ? l10n.guestPreview
                    : l10n.calculatingEstimate,
              ),
      );
      _image = null;
      _filename = null;
      _quotedImage = null;
      _requestKey = null;
      _busy = image != null || _user != null;
      _awaitingReply = image == null && _user != null;
      _input.clear();
    });
    if (image == null && _user != null) {
      final pending = _PendingText(
        value,
        _answers.length - 1,
        _newKey(),
        _conversationId == null ? _offlineChatKey ??= _newKey() : _newKey(),
        _conversationId,
        persona: _personaName,
        studySubject: _study?.subject,
        studyGrade: _study?.grade,
        level: _levelName,
        opener: _conversationId == null ? (_opener?['id'] as int?) : null,
        search: _webSearch && photo == null && document == null,
        photo: photo?.bytes,
        document: document?.bytes,
        documentName: document?.name,
        lens: lens?.apiName,
        deep: _deep,
      );
      _pendingText = pending;
      if (pending.opener != null) setState(() => _opener = null);
      await _dispatchText(pending, generation);
      return;
    }
    if (image == null && guest) {
      await _guestReply(value, _answers.length - 1, generation);
      return;
    }
    if (image == null || filename == null) return;
    final position = _answers.length - 1;
    try {
      final quote = await _api.quoteInvoice(
        image: image,
        filename: filename,
        prompt: value,
      );
      if (!mounted ||
          generation != _generation ||
          position >= _answers.length) {
        return;
      }
      setState(() {
        _answers[position] = _Reply.notice((l10n) => l10n.chatEstimate(quote));
        _quotedImage = image;
        _quotedFilename = filename;
        _quotedPrompt = value;
      });
    } catch (_) {
      if (mounted && generation == _generation && position < _answers.length) {
        setState(
          () => _answers[position] = _Reply.notice((l10n) => l10n.quoteError),
        );
      }
    } finally {
      if (mounted && generation == _generation) setState(() => _busy = false);
    }
  }

  /// A visitor (no account) chats with the free models; nothing is saved.
  Future<void> _guestReply(String text, int position, int generation) async {
    final history = <Map<String, String>>[];
    for (var i = max(0, position - 5); i < position; i++) {
      history.add({'role': 'user', 'content': _clip(_messages[i])});
      final answer = _answers[i].content;
      if (answer != null) {
        history.add({'role': 'assistant', 'content': _clip(answer)});
      }
    }
    setState(() {
      _busy = true;
      _awaitingReply = true;
      _answers[position] = _Reply.typing();
    });
    try {
      final reply = await _api.guestMessage(text, history: history);
      if (!mounted ||
          generation != _generation ||
          position >= _answers.length) {
        return;
      }
      setState(() => _answers[position] = _Reply.server(reply));
      if (++_guestReplies == 4) unawaited(_offerAccount(advanced: false));
    } catch (_) {
      if (mounted && generation == _generation && position < _answers.length) {
        setState(
          () => _answers[position] = _Reply.notice(
            (l10n) => l10n.guestTryLater.called,
          ),
        );
      }
    } finally {
      if (mounted && generation == _generation) {
        setState(() {
          _busy = false;
          _awaitingReply = false;
        });
      }
    }
  }

  static String _clip(String text) =>
      text.length > 1900 ? text.substring(0, 1900) : text;

  /// «Sign in for more»: after a few visitor replies, or when a visitor
  /// taps something that needs an account (+, camera, files, voice).
  /// They can always keep chatting without one.
  Future<void> _offerAccount({required bool advanced}) {
    final l10n = context.l10n;
    return showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (sheetContext) => GlassSheet(
        child: SafeArea(
          child: SingleChildScrollView(
            key: const ValueKey('guest-offer'),
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const OctopusCharacter(mood: OctopusMood.idle, size: 84),
                const SizedBox(height: 10),
                Text(
                  advanced
                      ? l10n.guestAdvancedTitle
                      : l10n.guestMoreTitle.called,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  l10n.guestMoreBody,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Theme.of(sheetContext).colorScheme.onSurfaceVariant,
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: 18),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    key: const ValueKey('guest-signup'),
                    style: FilledButton.styleFrom(
                      backgroundColor: ChatFlexColors.orange,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: const StadiumBorder(),
                    ),
                    onPressed: () {
                      Navigator.pop(sheetContext);
                      _openAccount(register: true);
                    },
                    child: Text(l10n.guestSignUp),
                  ),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton(
                    key: const ValueKey('guest-login'),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: const StadiumBorder(),
                    ),
                    onPressed: () {
                      Navigator.pop(sheetContext);
                      _openAccount();
                    },
                    child: Text(l10n.guestLogIn),
                  ),
                ),
                TextButton(
                  key: const ValueKey('guest-continue'),
                  onPressed: () => Navigator.pop(sheetContext),
                  child: Text(l10n.guestContinue),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Plain typed text only: photos, files, web search and voice need the internet.
  bool _onDeviceFits(_PendingText pending) =>
      !kIsWeb &&
      !pending.voice &&
      !pending.search &&
      pending.photo == null &&
      pending.document == null;

  /// Answers [pending] with the model on the phone and keeps the pair to
  /// save to the account later. False when the model could not answer.
  Future<bool> _answerOnDevice(_PendingText pending, int generation) async {
    final position = pending.position;
    final turns = <LocalTurn>[
      for (var i = 0; i < position && i < _answers.length; i++) ...[
        LocalTurn.user(_messages[i]),
        if (_answers[i].content case final String text)
          LocalTurn.assistant(text),
      ],
      LocalTurn.user(pending.content),
    ];
    setState(() {
      _offline = true;
      _busy = true;
      _awaitingReply = true;
      _answers[position] = _Reply.typing();
    });
    final written = StringBuffer();
    var painted = DateTime.fromMillisecondsSinceEpoch(0);
    try {
      await for (final piece in _brain.answer(turns)) {
        if (!mounted || generation != _generation) {
          await _brain.stop();
          return true;
        }
        written.write(piece);
        final now = DateTime.now();
        // Repaint a few times a second, not on every word piece.
        if (now.difference(painted).inMilliseconds >= 60) {
          painted = now;
          final shown = MessageBubble.whileWriting(written.toString());
          if (shown.isNotEmpty) {
            setState(
              () => _answers[position] = _Reply.live(shown, onDevice: true),
            );
          }
        }
      }
    } on ReplyRefused catch (refused) {
      // The refusal is the reply: it is saved and logged when online again.
      written
        ..clear()
        ..write(OfflineSafety.message(refused.category, pending.content));
    } catch (_) {
      return false;
    }
    final text = written.toString().trim();
    if (text.isEmpty) return false;
    await _outbox.add(
      OfflineExchange(
        conversationId: pending.conversationId,
        conversationKey: pending.conversationKey,
        content: pending.content,
        reply: text,
        requestKey: _newKey(),
        model: _brain.model.id,
      ),
    );
    if (!mounted) return true;
    _retryTimer?.cancel();
    _retryTimer = null;
    setState(() {
      if (generation == _generation) {
        _answers[position] = _Reply.server(text, onDevice: true);
      }
      if (identical(_pendingText, pending)) _pendingText = null;
      pending.canRetry = false;
    });
    return true;
  }

  /// Internet is back: saves the replies the phone wrote to the account.
  Future<void> _syncOffline() async {
    if (_user == null || kIsWeb) return;
    final saved = await _outbox.flush(
      _api,
      onSynced: (exchange, conversationId, replyId) {
        if (!mounted) return;
        setState(() {
          if (_conversationId == null &&
              exchange.conversationKey == _offlineChatKey) {
            _conversationId = conversationId;
            _offlineChatKey = null;
          }
          if (_conversationId != conversationId) return;
          for (var i = 0; i < _answers.length; i++) {
            final reply = _answers[i];
            if (reply.onDevice &&
                reply.id == null &&
                reply.content == exchange.reply) {
              _answers[i] = _Reply.server(
                exchange.reply,
                id: replyId,
                onDevice: true,
              );
              break;
            }
          }
        });
      },
    );
    if (saved == 0 || !mounted) return;
    setState(() => _offline = false);
    try {
      final history = await _api.conversations();
      if (mounted) setState(() => _setHistory(history));
    } catch (_) {}
  }

  Future<String?> _dispatchText(
    _PendingText pending,
    int generation, {
    void Function(int, int)? onDelivered,
    void Function(int, String)? onVoiceText,
  }) async {
    if (!mounted || generation != _generation || _busy && pending.canRetry) {
      return null;
    }
    _retryTimer?.cancel();
    _retryTimer = null;
    if (pending.canRetry) {
      setState(() {
        pending.canRetry = false;
        _busy = true;
        _awaitingReply = true;
        _answers[pending.position] = _Reply.typing();
      });
    }
    try {
      final id =
          pending.conversationId ??
          await _api.createConversation(
            String.fromCharCodes(pending.content.runes.take(120)),
            requestKey: pending.conversationKey,
          );
      pending.conversationId = id;
      if (!mounted || generation != _generation) return null;
      _conversationId = id;
      _offlineChatKey = null;
      // «تفكير عميق»: the thinking shown live, then how long it took.
      var thoughts = '';
      final asked = DateTime.now();
      int? thoughtSeconds;
      final result = await _api.sendMessage(
        id,
        pending.content,
        requestKey: pending.messageKey,
        voice: pending.voice,
        persona: pending.persona,
        studySubject: pending.studySubject,
        studyGrade: pending.studyGrade,
        level: pending.level,
        opener: pending.opener,
        search: pending.search,
        photo: pending.photo,
        document: pending.document,
        documentName: pending.documentName,
        lens: pending.lens,
        tools: _libyaTools,
        deep: pending.deep,
        canLocate: canLocate,
        onThought: pending.voice
            ? null
            : (text) {
                if (!mounted || generation != _generation) return;
                thoughts = text;
                setState(
                  () => _answers[pending.position] = _Reply.thinking(
                    thoughts: text,
                  ),
                );
              },
        // Typed chats show the reply as it is written, like a person typing.
        // Voice replies stream too, so the voice can start at the first sentence.
        onText: pending.voice
            ? (onVoiceText == null
                  ? null
                  : (text) {
                      if (!mounted || generation != _generation) return;
                      onVoiceText(id, MessageBubble.whileWriting(text));
                    })
            : (text) {
                if (!mounted || generation != _generation) return;
                final shown = MessageBubble.whileWriting(text);
                if (shown.isNotEmpty && thoughts.isNotEmpty) {
                  thoughtSeconds ??= max(
                    1,
                    DateTime.now().difference(asked).inSeconds,
                  );
                }
                setState(() {
                  _answers[pending.position] = shown.isEmpty
                      ? (thoughts.isEmpty
                            ? _Reply.typing()
                            : _Reply.thinking(thoughts: thoughts))
                      : _Reply.live(
                          shown,
                          thoughts: thoughts.isEmpty ? null : thoughts,
                          thoughtSeconds: thoughtSeconds,
                        );
                });
              },
        onThinking: pending.voice
            ? null
            : () {
                if (!mounted || generation != _generation) return;
                setState(
                  () => _answers[pending.position] = _Reply.thinking(
                    thoughts: thoughts.isEmpty ? null : thoughts,
                  ),
                );
              },
      );
      if (!mounted || generation != _generation) return null;
      final messageId = result.last['id'];
      _networkTries = 0;
      if (messageId is int) onDelivered?.call(id, messageId);
      setState(() {
        final reaction = result.first['reaction'];
        if (reaction is String && result.length > 1) {
          _reactions[pending.position] = reaction;
        }
        final quote = result.last['quote'];
        final saved = result.last['thinking'];
        _answers[pending.position] = _Reply.server(
          result.last['content'] as String,
          id: messageId is int ? messageId : null,
          quote: quote is Map<String, dynamic> ? quote : null,
          thoughts: saved is String && saved.trim().isNotEmpty
              ? saved
              : (thoughts.isEmpty ? null : thoughts),
          thoughtSeconds:
              (result.last['thinking_seconds'] as num?)?.toInt() ??
              thoughtSeconds,
        );
        _pendingText = null;
        _awaitingReply = false;
        _offline = false;
      });
      _octopusReact(
        result.last['content'] as String,
        result.first['reaction'] as String?,
      );
      if (result.last['deep_limit'] == true) {
        setState(() => _deep = false);
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(context.l10n.deepThinkLimit)));
      } else if (result.last['remembered'] is int) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(context.l10n.memoryRemembered),
              action: SnackBarAction(
                label: context.l10n.memoryTitle,
                onPressed: _openMemory,
              ),
            ),
          );
      }
      unawaited(_refreshBalance());
      try {
        final history = await _api.conversations();
        if (mounted && generation == _generation) {
          setState(() => _setHistory(history));
        }
      } catch (_) {
        // The chat list catches up on the next refresh; no need to bother anyone.
      }
      return result.last['content'] as String;
    } catch (error) {
      if (mounted && generation == _generation) {
        final status = error is DioException
            ? error.response?.statusCode
            : null;
        final data = error is DioException ? error.response?.data : null;
        final inProgress =
            status == 409 && data is Map && data['status'] == 'pending';
        final providerFailed = data is Map && data['status'] == 'failed';
        final settingsChanged =
            data is Map && data['code'] == 'ai_settings_changed';
        final quotaCode = data is Map ? data['code'] : null;
        if (quotaCode == 'voice_limit') _voiceLimitHit = true;
        final offline = _noConnection(error);
        // No internet: the small model on the phone answers instead of waiting.
        if (offline && _onDeviceFits(pending) && await _brain.canAnswer()) {
          if (await _answerOnDevice(pending, generation)) return null;
        }
        if (!mounted || generation != _generation) return null;
        // The AI could not answer this time: a fresh request can.
        final failedNow =
            providerFailed ||
            (status == 409 && data is Map && data['status'] == 'failed');
        if (failedNow) pending.messageKey = _newKey();
        final quiet = offline || (status == null && !inProgress);
        if (!quiet && quotaCode == null) {
          unawaited(
            _api.reportError(
              kind: 'reply_failed',
              code: '${status ?? 'network'}',
              message: data is Map ? '${data['message'] ?? ''}' : '$error',
              platform: defaultTargetPlatform.name,
              context: {'failed': failedNow, 'voice': pending.voice},
            ),
          );
        }
        final retryable =
            status == null ||
            inProgress ||
            settingsChanged ||
            failedNow ||
            status == 429 ||
            status >= 500;
        setState(() {
          pending.canRetry = retryable;
          _offline = offline;
          _answers[pending.position] = _Reply.notice(
            (l10n) => switch (quotaCode) {
              'account_daily_limit' => l10n.dailyTrialReached,
              'platform_daily_limit' => l10n.platformTrialReached,
              'ai_settings_changed' => l10n.aiSettingsChanged,
              'plan_required' => l10n.planRequired,
              'image_unsupported' => l10n.photoUnavailable,
              'image_invalid' => l10n.photoFailed,
              'document_invalid' => l10n.documentNoText,
              'voice_limit' => l10n.voiceLimitReached,
              _ =>
                offline
                    ? l10n.waitingForNetwork
                    : failedNow
                    ? l10n.replyFailedRetry
                    : retryable
                    ? l10n.replyRetrySafe
                    : l10n.requestFailed,
            },
          );
          if (!retryable) _pendingText = null;
        });
        // A weak connection: a calm «saved, goes out by itself» instead of
        // an error, and quiet resends that wait a little longer each time.
        if (offline && !pending.voice) {
          if (_networkTries == 2) {
            unawaited(
              _api.reportError(
                kind: 'network',
                code: error is DioException ? error.type.name : 'unknown',
                message: 'Reply waited for a weak connection',
                platform: defaultTargetPlatform.name,
              ),
            );
          }
        }
        // The AI stumbled: quiet tries again before asking the person.
        if (failedNow && pending.rescues < 2) {
          pending.rescues++;
          _answers[pending.position] = _Reply.typing();
          _retryTimer?.cancel();
          _retryTimer = Timer(const Duration(seconds: 2), _retryWaiting);
        }
        // No internet: try again by itself every little while.
        if (offline && !pending.voice) {
          final wait = Duration(seconds: 3 << _networkTries.clamp(0, 3));
          _networkTries++;
          _retryTimer?.cancel();
          _retryTimer = Timer(wait, _retryWaiting);
        }
        // Free messages ran out: show the plans so the customer can subscribe.
        if (!pending.voice &&
            (quotaCode == 'account_daily_limit' ||
                quotaCode == 'plan_required')) {
          _subscribe();
        }
      }
    } finally {
      if (mounted && generation == _generation) {
        setState(() {
          _busy = false;
          _awaitingReply = false;
        });
      }
    }
    return null;
  }

  Future<String?> _sendVoice(
    String text, {
    void Function(int, int)? onDelivered,
    void Function(int, String)? onVoiceText,
  }) async {
    if (!mounted ||
        _user == null ||
        _busy ||
        _loadingConversation ||
        _pendingText != null ||
        _image != null) {
      return null;
    }
    final pending = _PendingText(
      text,
      _answers.length,
      _newKey(),
      _newKey(),
      _conversationId,
      voice: true,
      persona: _personaName,
      studySubject: _study?.subject,
      studyGrade: _study?.grade,
      level: _levelName,
    );
    final generation = _generation;
    setState(() {
      _messages.add(text);
      _answers.add(_Reply.typing());
      _pendingText = pending;
      _busy = true;
      _awaitingReply = true;
    });
    return _dispatchText(
      pending,
      generation,
      onDelivered: onDelivered,
      onVoiceText: onVoiceText,
    );
  }

  Future<void> _openVoice() async {
    if (_user == null) {
      await _openAccount();
      return;
    }
    if (_openingVoice) return;
    setState(() => _openingVoice = true);
    // Gemini Live: a real phone-call feel where the server allows it, with
    // the camera and screen sharing (iPhone and Android alike).
    if (widget.voiceDevice == null &&
        !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.iOS ||
            defaultTargetPlatform == TargetPlatform.android) &&
        await _api.liveCallAvailable()) {
      try {
        LiveRestart? next = LiveRestart(await savedLiveVoice());
        // Picking another voice, or the interpreter, reopens the voice chat
        // that way.
        while (next != null && mounted) {
          final current = next;
          final call = LiveCall(
            api: _api,
            voice: current.voice.id,
            translate: current.translate,
            drive: current.drive,
          );
          try {
            unawaited(call.start());
            if (!mounted) return;
            next = await Navigator.of(context).push<LiveRestart>(
              MaterialPageRoute(
                fullscreenDialog: true,
                builder: (_) => LiveCallScreen(
                  look: _octopus.value,
                  call: call,
                  voice: current.voice,
                  translate: current.translate,
                  drive: current.drive,
                ),
              ),
            );
          } finally {
            await call.hangUp();
            call.dispose();
          }
        }
      } finally {
        if (mounted) setState(() => _openingVoice = false);
      }
      return;
    }
    NaturalVoice? natural;
    VoiceSession? session;
    try {
      String? greeting;
      var naturalAvailable = false;
      var timeUsedUp = false;
      var reducedVoice = false;
      if (widget.voiceDevice == null) {
        try {
          final config = await _api.naturalVoice().timeout(
            const Duration(seconds: 4),
          );
          naturalAvailable = config?.available ?? false;
          greeting = config?.greeting;
          timeUsedUp = config?.voiceTimeUsedUp ?? false;
          reducedVoice = config?.voiceReduced ?? false;
        } catch (_) {
          // Offline or old server: the phone's voice still works.
        }
      }
      if (!mounted) return;
      if (timeUsedUp) {
        await _voicePaywall();
        return;
      }
      greeting = (greeting == null || greeting.trim().isEmpty)
          ? context.l10n.voiceGreetingText
          : greeting;
      int? conversation;
      int? message;
      int? writing;
      final VoiceDevice device;
      if (widget.voiceDevice != null) {
        device = widget.voiceDevice!;
      } else if (naturalAvailable) {
        device = natural = NaturalVoice(
          recognizer: DeviceVoice.instance,
          fallback: DeviceVoice.instance,
          render: () {
            if (conversation == null || message == null) {
              throw StateError('No saved assistant reply');
            }
            return _api.speech(conversation!, message!);
          },
          // Starts talking at the first sentence, then reads only the rest.
          preview: (sentence) {
            if (writing == null) throw StateError('No conversation');
            return _api.speechPreview(writing!, sentence);
          },
          renderRest: (after) {
            if (conversation == null || message == null) {
              throw StateError('No saved assistant reply');
            }
            return _api.speech(conversation!, message!, after: after);
          },
          greetingAudio: _api.greetingSpeech,
          playback: NaturalSpeechPlayback(),
        )..prefetchGreeting();
      } else {
        device = DeviceVoice.instance;
      }
      session = VoiceSession(
        device: device,
        greeting: greeting,
        send: (text) async {
          conversation = null;
          message = null;
          _voiceLimitHit = false;
          final answer = await _sendVoice(
            text,
            onDelivered: (conversationId, messageId) {
              conversation = conversationId;
              message = messageId;
            },
            onVoiceText: natural == null
                ? null
                : (conversationId, text) {
                    final sentence = firstSpokenSentence(text);
                    if (sentence == null) return;
                    writing = conversationId;
                    session?.earlySentence(sentence);
                  },
          );
          if (answer == null && _voiceLimitHit) throw const VoiceLimitReached();
          return answer;
        },
        canSend: () =>
            mounted &&
            _user != null &&
            !_busy &&
            !_loadingConversation &&
            _pendingText == null &&
            _image == null,
      );
      final activeSession = session;
      final outcome = await Navigator.of(context).push<String>(
        PageRouteBuilder<String>(
          opaque: true,
          transitionDuration: const Duration(milliseconds: 380),
          reverseTransitionDuration: const Duration(milliseconds: 260),
          pageBuilder: (context, _, _) => VoiceCallScreen(
            look: _octopus.value,
            session: activeSession,
            reducedVoice: reducedVoice,
          ),
          transitionsBuilder: (context, animation, _, child) {
            final curved = CurvedAnimation(
              parent: animation,
              curve: Curves.easeOutCubic,
            );
            return FadeTransition(
              opacity: curved,
              child: ScaleTransition(
                scale: Tween(begin: .94, end: 1.0).animate(curved),
                child: child,
              ),
            );
          },
        ),
      );
      if (outcome == VoiceCallScreen.subscribe && mounted) _subscribe();
    } finally {
      if (session != null) {
        await session.close();
        session.dispose();
      }
      await natural?.dispose();
      if (mounted) setState(() => _openingVoice = false);
    }
  }

  /// The bank-transfer receipt: a picture up to 10 MB, or null if cancelled.
  Future<PickedImage?> _pickReceipt() async {
    try {
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['jpg', 'jpeg', 'png', 'webp', 'heic'],
      );
      if (file == null) return null;
      final length = await file.length();
      if (length == null || length > 10 * 1024 * 1024) throw StateError('size');
      return (bytes: await file.readAsBytes(), name: file.name);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.l10n.transferInvalidReceipt)),
        );
      }
      return null;
    }
  }

  /// A photo for the octopus to look at, from the camera or the gallery.
  Future<void> _choosePhoto({required bool camera, SnapLens? lens}) async {
    if (_user == null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(context.l10n.photoSignIn)));
      return;
    }
    final generation = _generation;
    try {
      final picked = await (widget.pickPhoto ?? _pickWithImagePicker)(camera);
      if (picked == null || !mounted || generation != _generation) return;
      if (picked.bytes.length > 6 * 1024 * 1024) throw StateError('size');
      setState(() {
        _photo = picked;
        _pasting = null;
        _sendWhenPasted = false;
        _lens = lens;
        // One kind of picture at a time: the photo replaces an invoice.
        _image = null;
        _filename = null;
      });
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(context.l10n.photoFailed)));
      }
    }
  }

  /// A picture pasted into the message box: it shows there at once as a small
  /// loading tile, and the customer sends it when ready, with words or without.
  Future<void> _pastePhoto(Future<Uint8List?> picture) async {
    if (!mounted) return;
    if (_user == null) {
      picture.ignore();
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(context.l10n.photoSignIn)));
      return;
    }
    final paste = Object();
    setState(() {
      _pasting = paste;
      _photo = null;
      _lens = null;
      _document = null;
      _image = null;
      _filename = null;
    });
    Uint8List? bytes;
    try {
      // Long enough for the loading tile to be seen instead of flickering.
      (bytes, _) = await (
        picture.timeout(const Duration(seconds: 30)),
        Future<void>.delayed(const Duration(milliseconds: 350)),
      ).wait;
      if (bytes != null && bytes.length > 6 * 1024 * 1024) bytes = null;
    } catch (_) {
      bytes = null;
    }
    if (!mounted || !identical(_pasting, paste)) return;
    final send = _sendWhenPasted && bytes != null;
    setState(() {
      _pasting = null;
      _sendWhenPasted = false;
      if (bytes != null) _photo = (bytes: bytes, name: 'pasted.jpg');
    });
    if (bytes == null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(context.l10n.photoFailed)));
    } else if (send) {
      await _send();
    }
  }

  static Future<Uint8List?> _shrunk(Future<Uint8List?> picture) async {
    final bytes = await picture;
    return bytes == null || bytes.isEmpty ? null : shrinkPastedImage(bytes);
  }

  void _composerFocusChanged() =>
      unawaited(_imagePaste.setActive(_composerFocus.hasFocus));

  /// The long-press menu, with «لصق» also when a picture was copied: Flutter
  /// offers it for text only.
  Widget _composerMenu(BuildContext context, EditableTextState field) =>
      ValueListenableBuilder(
        valueListenable: _imagePaste.available,
        builder: (context, hasImage, _) {
          if (SystemContextMenu.isSupportedByField(field)) {
            final items = SystemContextMenu.getDefaultItems(field);
            return SystemContextMenu.editableText(
              editableTextState: field,
              items: [
                if (hasImage &&
                    !items.any((item) => item is IOSSystemContextMenuItemPaste))
                  const IOSSystemContextMenuItemPaste(),
                ...items,
              ],
            );
          }
          return AdaptiveTextSelectionToolbar.buttonItems(
            anchors: field.contextMenuAnchors,
            buttonItems: [
              if (hasImage)
                ContextMenuButtonItem(
                  label: tr(context, 'لصق الصورة', 'Paste image'),
                  onPressed: () {
                    field.hideToolbar();
                    unawaited(_pastePhoto(_shrunk(_imagePaste.read())));
                  },
                ),
              ...field.contextMenuButtonItems,
            ],
          );
        },
      );

  Widget _composerPhoto() {
    if (_photo == null && _pasting == null) {
      return const SizedBox(width: double.infinity);
    }
    return Padding(
      key: const ValueKey('photo-preview'),
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 0),
      child: Row(
        children: [
          ComposerPhoto(
            bytes: _photo?.bytes,
            removeTooltip: context.l10n.removeImage,
            loadingLabel: tr(context, 'الصورة تتحمّل', 'Loading picture'),
            onRemove: () => setState(() {
              _photo = null;
              _lens = null;
              _pasting = null;
              _sendWhenPasted = false;
            }),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _lens == null
                ? const SizedBox.shrink()
                : Text(
                    context.l10n.snapReadyHint(_lens!.label(context.l10n)),
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _photoView(_Photo photo) {
    final bytes = photo.bytes;
    Widget frame(Widget child) => Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 240, maxHeight: 240),
          child: child,
        ),
      ),
    );
    if (bytes != null) return frame(Image.memory(bytes, fit: BoxFit.cover));
    final key = '${photo.conversationId}/${photo.messageId}';
    final future = _photoBytes[key] ??= _api.messageImage(
      photo.conversationId!,
      photo.messageId!,
    );
    return FutureBuilder<Uint8List>(
      future: future,
      builder: (context, snapshot) => snapshot.hasData
          ? frame(Image.memory(snapshot.data!, fit: BoxFit.cover))
          : frame(
              Container(
                width: 160,
                height: 120,
                color: Colors.black12,
                alignment: Alignment.center,
                child: Icon(
                  snapshot.hasError
                      ? Icons.broken_image_outlined
                      : Icons.image_outlined,
                ),
              ),
            ),
    );
  }

  /// «الملفات» in the + menu: a PDF, Word or text file the octopus reads.
  Future<void> _pickDocument() async {
    final generation = _generation;
    try {
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['pdf', 'docx', 'txt', 'csv', 'md'],
      );
      if (file == null) return;
      final length = await file.length();
      if (length == null || length > 10 * 1024 * 1024) {
        throw StateError('size');
      }
      final bytes = await file.readAsBytes();
      if (mounted && generation == _generation) {
        setState(() {
          _document = (bytes: bytes, name: file.name);
          _photo = null;
          _lens = null;
          _pasting = null;
          _sendWhenPasted = false;
        });
      }
    } catch (_) {
      if (mounted && generation == _generation) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(context.l10n.documentInvalid)));
      }
    }
  }

  String _newKey() {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 15) | 64;
    bytes[8] = (bytes[8] & 63) | 128;
    final h = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
  }

  Future<void> _execute() async {
    if (_quotedImage == null || _busy) return;
    _requestKey ??= _newKey();
    final position = _answers.length - 1;
    final generation = _generation;
    setState(() => _busy = true);
    try {
      final result = await _api.executeDemoInvoice(
        image: _quotedImage!,
        filename: _quotedFilename!,
        prompt: _quotedPrompt!,
        requestKey: _requestKey!,
      );
      if (mounted && generation == _generation && position < _answers.length) {
        setState(() {
          _answers[position] = _Reply.notice(
            (l10n) => l10n.demoResultBalance(
              l10n.demoResult,
              result['balance_after'] as Object,
            ),
          );
          _quotedImage = null;
        });
      }
    } catch (_) {
      if (mounted && generation == _generation) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(context.l10n.executeError)));
      }
    } finally {
      if (mounted && generation == _generation) setState(() => _busy = false);
    }
  }

  void _newChat() {
    setState(() {
      _generation++;
      _busy = false;
      _awaitingReply = false;
      _loadingConversation = false;
      _conversationId = null;
      _offlineChatKey = null;
      _messages.clear();
      _answers.clear();
      _photos.clear();
      _reactions.clear();
      _photo = null;
      _lens = null;
      _pasting = null;
      _sendWhenPasted = false;
      _image = null;
      _filename = null;
      _quotedImage = null;
      _requestKey = null;
      _pendingText = null;
      _persona = ChatPersona.chat;
      _study = null;
    });
    unawaited(_loadMemory());
  }

  /// «ذاكرتي»: whether memory is on, and a warm question for a new chat.
  Future<void> _loadMemory() async {
    if (_user == null) return;
    try {
      final state = await _api.memory();
      if (mounted && _user != null) _applyMemory(state);
    } catch (_) {
      // Old server or offline: the chat works the same without it.
    }
  }

  void _applyMemory(Map<String, dynamic> state) {
    final opener = state['opener'];
    setState(() {
      _memoryEnabled = state['enabled'] == true;
      _opener = _conversationId == null && opener is Map
          ? opener.cast<String, dynamic>()
          : null;
    });
  }

  void _openMemory() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => MemoryPage(api: _api, onChanged: _applyMemory),
      ),
    );
  }

  /// Another personality for this chat, kept on the chat by the server.
  void _openPersonas() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => GlassSheet(
        child: PersonaSheet(
          selected: _persona,
          onPersona: (persona) {
            if (persona == _persona && _study == null) return;
            setState(() => (_persona = persona, _study = null));
            final id = _conversationId;
            if (id == null) return;
            unawaited(
              _api
                  .updateConversation(id, persona: persona.apiName)
                  .then((_) => _refreshHistory())
                  .catchError((_) {}),
            );
          },
        ),
      ),
    );
  }

  /// Shown when a free account has used today's voice time.
  Future<void> _voicePaywall() async {
    final l10n = context.l10n;
    final subscribe = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        icon: const Icon(Icons.workspace_premium_rounded),
        title: Text(l10n.voiceLimitTitle),
        content: Text(l10n.voiceLimitReached),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l10n.close),
          ),
          FilledButton(
            key: const ValueKey('voice-paywall-plans'),
            onPressed: () => Navigator.pop(context, true),
            child: Text(l10n.voiceSeePlans),
          ),
        ],
      ),
    );
    if (subscribe == true && mounted) _subscribe();
  }

  /// «احذف حسابي» (Apple 5.1.1(v), Google Play): typed confirmation, then the
  /// account and all its data are deleted on the server and here.
  Future<void> _deleteAccount() async {
    final l10n = context.l10n;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => const _DeleteAccountDialog(),
    );
    if (confirmed != true || !mounted) return;
    try {
      await _api.deleteAccount();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(l10n.deleteAccountError)));
      }
      return;
    }
    final lock = AppLockScope.maybeOf(context);
    await _push.forget(_api);
    try {
      await _storage.delete(key: 'chatflex_session');
    } catch (_) {}
    _api.setToken(null);
    unawaited(_cache.clear());
    unawaited(lock?.turnOff());
    if (!mounted) return;
    _newChat();
    setState(() {
      _user = null;
      _opener = null;
      _memoryEnabled = null;
      unawaited(_octopus.reset());
      _history = [];
      _offline = false;
      _balance = null;
      _lowBalanceDismissed = false;
    });
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(l10n.deleteAccountDone)));
  }

  void _usage() {
    final usage = _user == null ? null : _api.usage();
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * .85,
      ),
      backgroundColor: Colors.transparent,
      builder: (_) => GlassSheet(
        child: UsageSheet(
          usage: usage,
          reload: _user == null ? null : _api.usage,
          wallet: _user == null ? null : _api.wallet,
          redeem: _user == null || !StorePolicy.purchases
              ? null
              : _api.redeemCard,
          showPayments: StorePolicy.purchases,
        ),
      ),
    );
  }

  String get _personaName => _study != null ? 'study' : _persona.apiName;

  /// «تفكير عميق»: one tap on, one tap off; stays on for the next messages.
  void _toggleDeep() {
    setState(() => _deep = !_deep);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 2),
          content: Text(
            _deep ? context.l10n.deepThinkOn : context.l10n.deepThinkOff,
          ),
        ),
      );
  }

  String? get _levelName => _level == ReplyLevel.auto ? null : _level.apiName;

  /// ChatGPT-style model menu: auto, fast, smart.
  void _openLevels() {
    final locked = _unitsLeft == null;
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => GlassSheet(
        child: ReplyLevelSheet(
          selected: _level,
          locked: locked,
          onLevel: (level) {
            Navigator.of(sheetContext).pop();
            setState(() => _level = level);
            if (level.needsPlan && locked) {
              // The server answers like «تلقائي» until there is a plan.
              ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                SnackBar(
                  content: Text(context.l10n.levelSmartNeedsPlan),
                  action: StorePolicy.purchases
                      ? SnackBarAction(
                          label: context.l10n.plansPayments,
                          onPressed: _subscribe,
                        )
                      : null,
                ),
              );
            }
          },
        ),
      ),
    );
  }

  void _wallet() {
    if (_user == null || !mounted) return;
    if (!StorePolicy.purchases) return _usage();
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * .85,
      ),
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => GlassSheet(
        child: WalletSheet(
          wallet: _api.wallet,
          redeem: _api.redeemCard,
          cardPayment: CardPayment(
            available: _api.cardPaymentAvailable,
            plans: _api.customerPlans,
            start: _api.startCardPayment,
            status: _api.cardPaymentStatus,
            open: (url) => launchUrl(url, mode: LaunchMode.inAppBrowserView),
          ),
          lypay: LypayTransfer(
            load: _api.lypay,
            plans: _api.customerPlans,
            send: _api.sendLypayReceipt,
            pickImage: _pickReceipt,
          ),
          history: _api.billingHistory,
          referral: ReferralAccess(
            load: _api.referral,
            join: _api.joinReferral,
          ),
          onPlans: () {
            Navigator.pop(sheetContext);
            _subscribe();
          },
        ),
      ),
    ).whenComplete(_refreshBalance);
  }

  /// What is left on the customer's plans, for the counter and the
  /// low-balance reminder. Quietly keeps the last value when offline.
  Future<void> _refreshBalance() async {
    if (_user == null) return;
    try {
      final wallet = await _api.wallet();
      if (mounted && _user != null) setState(() => _balance = wallet);
    } catch (_) {}
  }

  /// Remaining messages when the customer has a plan, else null.
  int? get _unitsLeft {
    final subscriptions = _balance?['subscriptions'];
    if (subscriptions is! List || subscriptions.isEmpty) return null;
    return (_balance!['units_remaining'] as num?)?.toInt();
  }

  bool get _lowBalance {
    final units = _unitsLeft;
    return units != null && units <= _lowBalanceAt && !_lowBalanceDismissed;
  }

  static const _lowBalanceAt = 10;

  /// Messages the active plans started with, for the balance orb.
  int get _unitsTotal {
    final subscriptions = _balance?['subscriptions'];
    if (subscriptions is! List) return 0;
    return subscriptions.fold<int>(
      0,
      (sum, s) => sum + (((s as Map)['units_granted'] as num?)?.toInt() ?? 0),
    );
  }

  /// The orb's numbers: what is left, use per day and kind, transactions.
  void _openLedger() {
    if (_user == null || !mounted) return;
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * .88,
      ),
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => GlassSheet(
        child: LedgerSheet(
          load: _api.ledger,
          onWallet: () {
            Navigator.pop(sheetContext);
            _wallet();
          },
        ),
      ),
    ).whenComplete(_refreshBalance);
  }

  /// «أخطبوطي»: dress the octopus and name it.
  void _openOctopus() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => MyOctopusPage(store: _octopus)),
    );
  }

  /// The octopus shows how it feels about a new reply, then calms down.
  void _octopusReact(String reply, String? reaction) {
    if (!mounted) return;
    final feeling = feelingForReply(reply, reaction: reaction);
    setState(() {
      _octopusFeeling = feeling;
      _octopusEmoji = switch (feeling) {
        OctopusFeeling.laughing => '😂',
        OctopusFeeling.excited => '🎉',
        OctopusFeeling.caring => '🤍',
        OctopusFeeling.surprised => '😮',
        _ => reaction,
      };
      _octopusReactions++;
    });
    _octopusCalm?.cancel();
    _octopusCalm = Timer(const Duration(seconds: 6), () {
      if (mounted) setState(() => _octopusFeeling = OctopusFeeling.neutral);
    });
  }

  /// What the floating octopus is doing right now.
  OctopusMood get _octopusMood {
    final last = _answers.isEmpty ? null : _answers.last;
    if (_awaitingReply && last != null) {
      if (last.live) return OctopusMood.speaking;
      return OctopusMood.thinking;
    }
    if (_composerFocus.hasFocus && _input.text.trim().isNotEmpty) {
      return OctopusMood.listening;
    }
    return OctopusMood.idle;
  }

  /// Tapping the floating octopus: talk to it, dress it, or hide it.
  void _octopusMenu() {
    final l10n = context.l10n;
    final look = _octopus.value;
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => GlassSheet(
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                OctopusCharacter(
                  mood: OctopusMood.idle,
                  feeling: OctopusFeeling.happy,
                  size: 96,
                  look: look,
                ),
                const SizedBox(height: 6),
                Text(
                  look.name.isEmpty ? 'ChatFlex' : look.name,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 18,
                  ),
                ),
                const SizedBox(height: 8),
                ListTile(
                  key: const ValueKey('octopus-menu-talk'),
                  leading: const Icon(Icons.graphic_eq_rounded),
                  title: Text(l10n.octopusTalk),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    _openVoice();
                  },
                ),
                ListTile(
                  key: const ValueKey('octopus-menu-dress'),
                  leading: const Icon(Icons.checkroom_rounded),
                  title: Text(l10n.octopusDress),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    _openOctopus();
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _invite() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => InvitePage(
          access: ReferralAccess(load: _api.referral, join: _api.joinReferral),
        ),
      ),
    );
  }

  void _subscribe() {
    if (_user == null || !mounted) return;
    if (!StorePolicy.purchases) return _usage();
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * .85,
      ),
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => GlassSheet(
        child: SubscribeSheet(
          plans: _api.customerPlans,
          wallet: _api.wallet,
          redeem: _api.redeemCard,
          onInvite: () {
            Navigator.pop(sheetContext);
            _invite();
          },
        ),
      ),
    );
  }

  /// «وضع الدراسة»: exams and summaries on their own screens; explaining
  /// happens here in a new chat with the tutor rules on.
  Future<void> _openStudy() async {
    if (_user == null) return;
    final request = await Navigator.of(context).push<StudyChatRequest>(
      MaterialPageRoute(
        builder: (_) => StudyPage(api: _api, onSubscribe: _subscribe),
      ),
    );
    if (request == null || !mounted) return;
    _newChat();
    setState(() => _study = request);
    final prompt = request.prompt;
    if (prompt != null && prompt.isNotEmpty) {
      _input.text = prompt;
      await _send();
    }
  }

  void _openMarket() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => MarketPage(api: _api, signedIn: _user != null),
      ),
    );
  }

  void _openExpenses() {
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => ExpensesPage(api: _api)));
  }

  void _openTasks() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => TasksPage(api: _api, onOpenChat: _loadConversation),
      ),
    );
  }

  Future<void> _openStories() => Navigator.of(context)
      .push(MaterialPageRoute<void>(builder: (_) => StoryPage.forApi(_api)));

  Future<void> _openPlugins() async {
    await Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => PluginsPage(api: _api)));
    final on = await libyaToolsOn();
    if (mounted) setState(() => _libyaTools = on);
  }

  /// «صوّر وافهم»: pick what it is (invoice, medicine, car, menu…), then
  /// snap it; the octopus reads it and answers what matters, in Libyan.
  void _snapAndUnderstand() {
    if (_user == null) {
      _offerAccount(advanced: true);
      return;
    }
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) => SnapLensSheet(
        onPick: (lens, {required camera}) {
          Navigator.pop(sheetContext);
          _choosePhoto(camera: camera, lens: lens);
        },
      ),
    );
  }

  /// The «+» menu, like ChatGPT's: a rounded glass card with camera,
  /// photos and files on top, then «ساعدني في» and the app's sections in
  /// a tidy row of four.
  void _attachments() {
    if (_user == null) {
      _offerAccount(advanced: true);
      return;
    }
    final l10n = context.l10n;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: .25),
      // Let the menu grow past the default 9/16 cap and scroll, so the
      // last rows (stories, plugins) are never cut off on short windows.
      isScrollControlled: true,
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * .9,
      ),
      builder: (sheetContext) {
        final scheme = Theme.of(sheetContext).colorScheme;
        void run(VoidCallback action) {
          Navigator.pop(sheetContext);
          action();
        }

        Widget tile(Key key, IconData icon, String label, VoidCallback onTap) =>
            Expanded(
              child: Material(
                color: scheme.onSurface.withValues(alpha: .06),
                borderRadius: BorderRadius.circular(20),
                child: InkWell(
                  key: key,
                  borderRadius: BorderRadius.circular(20),
                  onTap: onTap,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    child: Column(
                      children: [
                        Icon(icon, size: 26),
                        const SizedBox(height: 6),
                        Text(
                          label,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );

        // A small square for the app's sections, four in a row.
        Widget mini(
          Key key,
          IconData icon,
          String label,
          Color color,
          VoidCallback onTap,
        ) => Expanded(
          child: InkWell(
            key: key,
            borderRadius: BorderRadius.circular(16),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
              child: Column(
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: .15),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Icon(icon, color: color),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );

        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(30),
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
                child: Material(
                  key: const ValueKey('plus-menu'),
                  color: scheme.surface.withValues(alpha: .82),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(30),
                    side: BorderSide(
                      color: scheme.onSurface.withValues(alpha: .08),
                    ),
                  ),
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            tile(
                              const ValueKey('attach-camera'),
                              Icons.photo_camera_outlined,
                              l10n.plusCamera,
                              () => run(() => _choosePhoto(camera: true)),
                            ),
                            const SizedBox(width: 10),
                            tile(
                              const ValueKey('attach-gallery'),
                              Icons.photo_outlined,
                              l10n.plusPhotos,
                              () => run(() => _choosePhoto(camera: false)),
                            ),
                            const SizedBox(width: 10),
                            tile(
                              const ValueKey('attach-file'),
                              Icons.attach_file_rounded,
                              l10n.plusFiles,
                              () => run(_pickDocument),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            mini(
                              const ValueKey('attach-draw'),
                              Icons.brush_rounded,
                              tr(context, 'ارسم صورة', 'Draw'),
                              const Color(0xFFEC4899),
                              () => run(() => _prefill('ارسملي ')),
                            ),
                            mini(
                              const ValueKey('attach-snap'),
                              Icons.center_focus_strong_rounded,
                              l10n.snapTitle,
                              ChatFlexColors.orange,
                              () => run(_snapAndUnderstand),
                            ),
                            mini(
                              const ValueKey('attach-study'),
                              Icons.school_rounded,
                              tr(context, 'الدراسة', 'Study'),
                              const Color(0xFF3B82F6),
                              () => run(_openStudy),
                            ),
                            mini(
                              const ValueKey('attach-search'),
                              Icons.travel_explore_rounded,
                              tr(context, 'بحث', 'Search'),
                              const Color(0xFF14B8A6),
                              () =>
                                  run(() => setState(() => _webSearch = true)),
                            ),
                          ],
                        ),
                        // Everything else is one tap away, so a new customer
                        // is not met by a wall of buttons.
                        Theme(
                          data: Theme.of(sheetContext)
                              .copyWith(dividerColor: Colors.transparent),
                          child: ExpansionTile(
                            key: const ValueKey('plus-more'),
                            tilePadding: const EdgeInsets.symmetric(
                              horizontal: 8,
                            ),
                            title: Text(
                              tr(context, 'أدوات أكثر', 'More tools'),
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 14.5,
                              ),
                            ),
                            children: [
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  mini(
                                    const ValueKey('attach-ad'),
                                    Icons.campaign_rounded,
                                    tr(context, 'إعلان لمحلك', 'Shop ad'),
                                    const Color(0xFFF59E0B),
                                    () => run(
                                      () => _prefill('صمملي إعلان لمحلي: '),
                                    ),
                                  ),
                                  mini(
                                    const ValueKey('attach-cutout'),
                                    Icons.content_cut_rounded,
                                    tr(context, 'فرّغ منتج', 'Cut out'),
                                    const Color(0xFF14B8A6),
                                    () => run(() {
                                      _prefill(
                                        'فرّغلي المنتج اللي في الصورة وحطه على خلفية بيضاء',
                                      );
                                      _choosePhoto(camera: false);
                                    }),
                                  ),
                                  mini(
                                    const ValueKey('attach-album'),
                                    Icons.photo_library_rounded,
                                    tr(context, 'ألبومي', 'Album'),
                                    const Color(0xFF6366F1),
                                    () => run(_openAlbum),
                                  ),
                                  mini(
                                    const ValueKey('attach-stories'),
                                    Icons.auto_stories_rounded,
                                    l10n.storiesTitle,
                                    const Color(0xFFA855F7),
                                    () => run(_openStories),
                                  ),
                                ],
                              ),
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  mini(
                                    const ValueKey('attach-market'),
                                    Icons.query_stats_rounded,
                                    l10n.marketTitle,
                                    const Color(0xFF16A34A),
                                    () => run(_openMarket),
                                  ),
                                  mini(
                                    const ValueKey('attach-expenses'),
                                    Icons.account_balance_wallet_rounded,
                                    tr(context, 'مصاريفي', 'My spending'),
                                    const Color(0xFF0EA5E9),
                                    () => run(_openExpenses),
                                  ),
                                  mini(
                                    const ValueKey('attach-plugins'),
                                    Icons.extension_outlined,
                                    l10n.plusPlugins,
                                    ChatFlexColors.orange,
                                    () => run(_openPlugins),
                                  ),
                                  const Expanded(child: SizedBox.shrink()),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 4),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _sidebar({required bool inDrawer}) {
    void closeDrawer() {
      if (inDrawer) Navigator.pop(context);
    }

    return ChatSidebar(
      api: _api,
      user: _user,
      history: _history,
      selectedId: _conversationId,
      unitsLeft: _unitsLeft,
      unitsTotal: _unitsTotal,
      lowBalance: _lowBalance,
      octopus: _user == null ? null : _octopus,
      onOctopus: _user == null
          ? null
          : () {
              closeDrawer();
              _openOctopus();
            },
      guestPreview: _messages.isEmpty ? null : _messages.first,
      onNewChat: () {
        _newChat();
        closeDrawer();
      },
      onOpen: (id) {
        closeDrawer();
        _loadConversation(id);
      },
      onManage: _manageConversation,
      onRefresh: _refreshHistory,
      onWallet: () {
        closeDrawer();
        _openLedger();
      },
      onAccount: () {
        closeDrawer();
        _openAccount();
      },
      onSettings: () {
        closeDrawer();
        _settings();
      },
      onStudy: _user == null
          ? null
          : () {
              closeDrawer();
              _openStudy();
            },
      onMarket: () {
        closeDrawer();
        _openMarket();
      },
      onExpenses: _user == null
          ? null
          : () {
              closeDrawer();
              _openExpenses();
            },
      onTasks: _user == null
          ? null
          : () {
              closeDrawer();
              _openTasks();
            },
    );
  }

  /// Pull down on the chats: fresh list and balance from the server.
  Future<void> _refreshHistory() async {
    if (_user == null) return;
    try {
      final history = await _api.conversations();
      if (mounted) setState(() => _setHistory(history));
    } catch (_) {}
    await _refreshBalance();
  }

  void _settings() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppearanceSettings(
                onMemory: _user == null
                    ? null
                    : () {
                        Navigator.pop(context);
                        _openMemory();
                      },
              ),
              if (!kIsWeb) ...[
                const Divider(),
                OfflineModeSection(brain: _brain),
              ],
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final wide = MediaQuery.sizeOf(context).width >= 900;
    final compact = MediaQuery.sizeOf(context).width < 500;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return Scaffold(
      key: _scaffold,
      extendBodyBehindAppBar: true,
      // The chats panel always slides in from the left, Arabic too.
      drawer: wide || rtl ? null : Drawer(child: _sidebar(inDrawer: true)),
      endDrawer: wide || !rtl ? null : Drawer(child: _sidebar(inDrawer: true)),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        scrolledUnderElevation: 0,
        flexibleSpace: const GlassPanel(
          borderRadius: BorderRadius.zero,
          shadow: false,
          bottomEdgeOnly: true,
          child: SizedBox.expand(),
        ),
        automaticallyImplyLeading: false,
        // Our own menu button is in the title row; no automatic one.
        actions: const [SizedBox.shrink()],
        titleSpacing: 4,
        // The customer's character sits exactly in the middle of the top bar,
        // like the assistant's picture in the big chat apps. The chats menu
        // and «⋯» are on the left, a new chat and the balance on the right.
        title: SizedBox(
          height: kToolbarHeight,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 104),
                // Always there once signed in, on an empty chat too; the old
                // «hide the floating bubble» choice no longer hides it.
                child: _user != null
                    ? ListenableBuilder(
                        listenable: _octopus,
                        builder: (context, _) => FloatingOctopus(
                          key: const ValueKey('floating-octopus'),
                          look: _octopus.value,
                          mood: _octopusMood,
                          feeling: _octopusFeeling,
                          top: 0,
                          reactionKey: _octopusReactions,
                          emoji: _octopusEmoji,
                          onTap: _octopusMenu,
                          docked: true,
                        ),
                      )
                    : wide
                    ? Text(
                        context.l10n.newConversation,
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 16,
                        ),
                      )
                    : Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (!compact) ...[
                            ChatFlexMark(size: 34),
                            SizedBox(width: 10),
                          ],
                          Flexible(
                            child: Text(
                              'ChatFlex',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textDirection: TextDirection.ltr,
                              style: TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 18,
                              ),
                            ),
                          ),
                        ],
                      ),
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  textDirection: TextDirection.ltr,
                  children: [
                    if (!wide)
                      IconButton(
                        key: const ValueKey('open-chats'),
                        tooltip: MaterialLocalizations.of(context)
                            .openAppDrawerTooltip,
                        onPressed: () => rtl
                            ? _scaffold.currentState?.openEndDrawer()
                            : _scaffold.currentState?.openDrawer(),
                        icon: const Icon(Icons.menu_rounded),
                      ),
                    if (_user != null)
                      PopupMenuButton<String>(
                        key: const ValueKey('appbar-more'),
                        tooltip: context.l10n.moreOptions,
                        icon: const Icon(Icons.more_horiz_rounded),
                        onSelected: (v) {
                          switch (v) {
                            case 'persona':
                              _openPersonas();
                            case 'share':
                              _shareChat(_conversationId!);
                            default:
                              _openOctopus();
                          }
                        },
                        itemBuilder: (context) => [
                          PopupMenuItem(
                            key: const ValueKey('open-personas'),
                            value: 'persona',
                            child: ListTile(
                              contentPadding: EdgeInsets.zero,
                              leading: Text(
                                _persona.emoji,
                                style: const TextStyle(fontSize: 22),
                              ),
                              title: Text(_persona.label(context.l10n)),
                            ),
                          ),
                          PopupMenuItem(
                            key: const ValueKey('open-my-character'),
                            value: 'character',
                            child: ListTile(
                              contentPadding: EdgeInsets.zero,
                              leading: const Icon(
                                Icons.face_retouching_natural_rounded,
                              ),
                              title: Text(context.l10n.myOctopus),
                            ),
                          ),
                          if (_conversationId != null && _messages.isNotEmpty)
                            PopupMenuItem(
                              key: const ValueKey('share-chat'),
                              value: 'share',
                              child: ListTile(
                                contentPadding: EdgeInsets.zero,
                                leading: const Icon(Icons.group_add_rounded),
                                title: Text(context.l10n.shareChat),
                              ),
                            ),
                        ],
                      ),
                  ],
                ),
              ),
              Align(
                alignment: Alignment.centerRight,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  textDirection: TextDirection.ltr,
                  children: [
                    IconButton(
                      tooltip: context.l10n.newConversation,
                      onPressed: _newChat,
                      icon: Icon(Icons.edit_square),
                    ),
                    if (_user != null)
                      IconButton(
                        key: const ValueKey('appbar-balance'),
                        tooltip: context.l10n.balanceTapForDetails,
                        onPressed: _openLedger,
                        icon: BalanceOrb(
                          left: _unitsLeft,
                          total: _unitsTotal,
                          size: 26,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
      body: PictureActionsScope(
        onAction: _pictureAction,
        child: Builder(
          builder: (context) {
            // Below the Scaffold, the top padding includes the glass bar.
            final topInset = MediaQuery.paddingOf(context).top;
            return Stack(
              children: [
                const GlassBackdrop(),
                SafeArea(
                  top: false,
                  child: Row(
                    // The chats panel stays on the left in Arabic as well.
                    textDirection: TextDirection.ltr,
                    children: [
                      if (wide)
                        Padding(
                          padding: EdgeInsets.only(top: topInset),
                          child: _sidebar(inDrawer: false),
                        ),
                      Expanded(
                        child: Center(
                          child: ConstrainedBox(
                            constraints: BoxConstraints(maxWidth: 780),
                            child: Column(
                              children: [
                                Expanded(
                                  child: _loadingConversation
                                      ? Center(
                                          child: Semantics(
                                            label: context
                                                .l10n
                                                .loadingConversation,
                                            child: CircularProgressIndicator(),
                                          ),
                                        )
                                      : _messages.isEmpty
                                      ? Center(
                                          child: SingleChildScrollView(
                                            padding: EdgeInsets.fromLTRB(
                                              28,
                                              topInset + 12,
                                              28,
                                              28,
                                            ),
                                            child: Column(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Semantics(
                                                  button: true,
                                                  label: context
                                                      .l10n
                                                      .talkToChatFlex,
                                                  child: GestureDetector(
                                                    onTap: _user == null
                                                        ? null
                                                        : _openVoice,
                                                    child:
                                                        ValueListenableBuilder<
                                                          OctopusLook
                                                        >(
                                                          valueListenable:
                                                              _octopus,
                                                          builder:
                                                              (
                                                                context,
                                                                look,
                                                                _,
                                                              ) => OctopusCharacter(
                                                                mood:
                                                                    OctopusMood
                                                                        .idle,
                                                                size: compact
                                                                    ? 112
                                                                    : 132,
                                                                look: look,
                                                              ),
                                                        ),
                                                  ),
                                                ),
                                                SizedBox(height: 18),
                                                ShaderMask(
                                                  shaderCallback: (bounds) =>
                                                      LinearGradient(
                                                        colors: [
                                                          scheme.onSurface,
                                                          ChatFlexColors.orange,
                                                        ],
                                                        stops: const [.55, 1],
                                                      ).createShader(bounds),
                                                  child: Text(
                                                    _opener?['text']
                                                            as String? ??
                                                        context
                                                            .l10n
                                                            .howCanWeHelp,
                                                    textAlign: TextAlign.center,
                                                    style: Theme.of(context)
                                                        .textTheme
                                                        .headlineMedium
                                                        ?.copyWith(
                                                          fontWeight:
                                                              FontWeight.w800,
                                                          color: Colors.white,
                                                        ),
                                                  ),
                                                ),
                                                if (_memoryEnabled == false)
                                                  TextButton.icon(
                                                    key: const ValueKey(
                                                      'memory-invite',
                                                    ),
                                                    onPressed: _openMemory,
                                                    icon: const Text('🧠'),
                                                    label: Text(
                                                      context
                                                          .l10n
                                                          .memoryInvite
                                                          .called,
                                                    ),
                                                  ),
                                                SizedBox(height: 10),
                                                Text(
                                                  context.l10n.chatIntro,
                                                  textAlign: TextAlign.center,
                                                  style: TextStyle(
                                                    color:
                                                        scheme.onSurfaceVariant,
                                                    height: 1.6,
                                                  ),
                                                ),
                                                SizedBox(height: 18),
                                                if (_persona ==
                                                    ChatPersona.chat)
                                                  HomeActions(
                                                    onVoice: _user == null
                                                        ? () => _offerAccount(
                                                            advanced: true,
                                                          )
                                                        : _openVoice,
                                                    onDraw: () =>
                                                        _prefill('ارسملي '),
                                                    onStudy: _user == null
                                                        ? () => _offerAccount(
                                                            advanced: true,
                                                          )
                                                        : _openStudy,
                                                    onSnap: _snapAndUnderstand,
                                                    examples: homeExamples,
                                                    onExample: _useExample,
                                                  )
                                                else
                                                  WelcomeCards(
                                                    examples:
                                                        welcomeExamplesFor(
                                                          _persona,
                                                          context.l10n,
                                                        ),
                                                    onExample: _useExample,
                                                  ),
                                              ],
                                            ),
                                          ),
                                        )
                                      : ListView.builder(
                                          // Newest at the bottom, pinned above
                                          // the keyboard like any chat app; the
                                          // keyboard stays open while scrolling.
                                          reverse: true,
                                          // Messages slide under the glass bar.
                                          padding: EdgeInsets.fromLTRB(
                                            20,
                                            topInset + 12,
                                            20,
                                            20,
                                          ),
                                          itemCount: _messages.length * 2,
                                          itemBuilder: (context, fromEnd) {
                                            final index =
                                                _messages.length * 2 -
                                                1 -
                                                fromEnd;
                                            final user = index.isEven;
                                            final turn = index ~/ 2;
                                            if (user) {
                                              // Long press: edit it, copy it, or stop its reply.
                                              return GestureDetector(
                                                key: ValueKey(
                                                  'user-message-$turn',
                                                ),
                                                onLongPress: () =>
                                                    _userMessageMenu(turn),
                                                child: Column(
                                                  crossAxisAlignment:
                                                      CrossAxisAlignment
                                                          .stretch,
                                                  children: [
                                                    MessageBubble(
                                                      fromUser: true,
                                                      reaction:
                                                          _reactions[turn],
                                                      text: _messages[turn],
                                                      image:
                                                          _photos[turn] == null
                                                          ? null
                                                          : _photoView(
                                                              _photos[turn]!,
                                                            ),
                                                    ),
                                                    // The newest message shows
                                                    // copy and edit plainly, so
                                                    // nobody has to know about
                                                    // the long press.
                                                    if (turn ==
                                                        _messages.length - 1)
                                                      UserMessageActions(
                                                        onCopy: () =>
                                                            _copyReply(
                                                              _ownText(turn),
                                                            ),
                                                        onEdit: () =>
                                                            _editMessage(turn),
                                                      ),
                                                  ],
                                                ),
                                              );
                                            }
                                            final reply = _answers[turn];
                                            final text = reply.resolve(
                                              context.l10n,
                                            );
                                            final last =
                                                turn == _messages.length - 1;
                                            return MessageBubble(
                                              fromUser: false,
                                              text: text,
                                              thoughts: reply.thoughts,
                                              thoughtSeconds:
                                                  reply.thoughtSeconds,
                                              typing: reply.typing,
                                              thinking:
                                                  reply.typing &&
                                                  text ==
                                                      context
                                                          .l10n
                                                          .thinkingReply,
                                              actions:
                                                  reply.content == null ||
                                                      reply.live
                                                  ? null
                                                  : ReplyActions(
                                                      index: turn,
                                                      onCopy: () => _copyReply(
                                                        MessageBubble.readable(
                                                          text,
                                                        ),
                                                      ),
                                                      speaking:
                                                          _readingAloud == turn,
                                                      onSpeak: () => _readAloud(
                                                        turn,
                                                        MessageBubble.readable(
                                                          text,
                                                        ),
                                                      ),
                                                      rating: reply.rating,
                                                      onShare: () =>
                                                          _shareReply(
                                                            turn,
                                                            text,
                                                          ),
                                                      onRate:
                                                          reply.id == null ||
                                                              _conversationId ==
                                                                  null
                                                          ? null
                                                          : (rating) => _rate(
                                                              reply,
                                                              rating,
                                                            ),
                                                      onReport:
                                                          reply.id == null ||
                                                              _conversationId ==
                                                                  null
                                                          ? null
                                                          : () =>
                                                                _report(reply),
                                                      onAskAgain:
                                                          last &&
                                                              !_busy &&
                                                              _pendingText ==
                                                                  null
                                                          ? () => _askAgain(
                                                              _messages[turn],
                                                            )
                                                          : null,
                                                    ),
                                              extras: [
                                                if (reply.onDevice &&
                                                    !reply.live)
                                                  _OnDeviceBadge(
                                                    onAnswerOnline:
                                                        last &&
                                                            !_offline &&
                                                            !_busy &&
                                                            _pendingText == null
                                                        ? () => _askAgain(
                                                            _messages[turn],
                                                          )
                                                        : null,
                                                  ),
                                                if (reply.id != null &&
                                                    !reply.live &&
                                                    _conversationId != null &&
                                                    MessageBubble.drawing
                                                        .hasMatch(
                                                          reply.content ?? '',
                                                        ))
                                                  DrawingCard(
                                                    key: ValueKey(
                                                      'draw-${reply.id}',
                                                    ),
                                                    draw: () => _api.drawImage(
                                                      _conversationId!,
                                                      reply.id!,
                                                    ),
                                                    board: _api.snakeBoard,
                                                    file:
                                                        MessageBubble.makesFile(
                                                          reply.content ?? '',
                                                        ),
                                                    onDone: (content) => setState(
                                                      () => _answers[turn] =
                                                          _Reply.server(
                                                            content,
                                                            id: reply.id,
                                                            rating:
                                                                reply.rating,
                                                            quote: reply.quote,
                                                            thoughts:
                                                                reply.thoughts,
                                                            thoughtSeconds: reply
                                                                .thoughtSeconds,
                                                          ),
                                                    ),
                                                  ),
                                                if (reply.id != null &&
                                                    !reply.live &&
                                                    CardMaker.note.hasMatch(
                                                      reply.content ?? '',
                                                    ))
                                                  CardMaker(
                                                    key: ValueKey(
                                                      'cards-${reply.id}',
                                                    ),
                                                    prefill:
                                                        CardMaker.prefillOf(
                                                          reply.content ?? '',
                                                        ) ??
                                                        const {},
                                                    loadOptions:
                                                        _api.ownerCardOptions,
                                                    make: _api.makeOwnerCards,
                                                  ),
                                                if (reply
                                                        .quote?['needs_location'] ==
                                                    true)
                                                  LocateCard(
                                                    key: ValueKey(
                                                      'locate-${reply.quote!['id']}',
                                                    ),
                                                    api: _api,
                                                    quote: reply.quote!,
                                                  )
                                                else if (reply.quote != null)
                                                  OfferCard(
                                                    key: ValueKey(
                                                      'offer-${reply.quote!['id']}',
                                                    ),
                                                    api: _api,
                                                    quote: reply.quote!,
                                                  ),
                                                if (_pendingText?.position ==
                                                        turn &&
                                                    _pendingText!.canRetry)
                                                  TextButton(
                                                    onPressed: _busy
                                                        ? null
                                                        : () => _dispatchText(
                                                            _pendingText!,
                                                            _generation,
                                                          ),
                                                    child: Text(
                                                      context.l10n.retry,
                                                    ),
                                                  ),
                                                if (last &&
                                                    _quotedImage != null)
                                                  TextButton(
                                                    onPressed: _busy
                                                        ? null
                                                        : _execute,
                                                    child: Text(
                                                      context.l10n.approveDemo,
                                                    ),
                                                  ),
                                              ],
                                            );
                                          },
                                        ),
                                ),
                                Padding(
                                  padding: EdgeInsets.fromLTRB(16, 6, 16, 12),
                                  child: Column(
                                    children: [
                                      if (_offline)
                                        Padding(
                                          key: const ValueKey('offline-banner'),
                                          padding: EdgeInsets.only(bottom: 8),
                                          child: Row(
                                            mainAxisAlignment:
                                                MainAxisAlignment.center,
                                            children: [
                                              Icon(
                                                Icons.cloud_off_rounded,
                                                size: 16,
                                                color: scheme.onSurfaceVariant,
                                              ),
                                              SizedBox(width: 6),
                                              Flexible(
                                                child: Text(
                                                  _brain.status ==
                                                          OfflineStatus.ready
                                                      ? context
                                                            .l10n
                                                            .offlineBanner
                                                      : context
                                                            .l10n
                                                            .offlineNotice,
                                                  style: TextStyle(
                                                    color:
                                                        scheme.onSurfaceVariant,
                                                    fontSize: 12.5,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      if (_lowBalance)
                                        Padding(
                                          padding: EdgeInsets.only(bottom: 8),
                                          child: GlassPanel(
                                            key: const ValueKey('low-balance'),
                                            borderRadius: BorderRadius.circular(
                                              18,
                                            ),
                                            tint: ChatFlexColors.orange,
                                            padding: EdgeInsets.fromLTRB(
                                              14,
                                              6,
                                              6,
                                              6,
                                            ),
                                            child: Row(
                                              children: [
                                                Icon(
                                                  Icons.battery_alert_rounded,
                                                  color: ChatFlexColors.orange,
                                                ),
                                                SizedBox(width: 8),
                                                Expanded(
                                                  child: Text(
                                                    _unitsLeft == 0
                                                        ? context
                                                              .l10n
                                                              .balanceEmpty
                                                        : context.l10n
                                                              .balanceLow(
                                                                _unitsLeft!,
                                                              ),
                                                  ),
                                                ),
                                                if (StorePolicy.purchases)
                                                  FilledButton(
                                                    key: const ValueKey(
                                                      'low-balance-recharge',
                                                    ),
                                                    onPressed: _wallet,
                                                    child: Text(
                                                      context.l10n.recharge,
                                                    ),
                                                  ),
                                                IconButton(
                                                  tooltip: context.l10n.close,
                                                  onPressed: () => setState(
                                                    () => _lowBalanceDismissed =
                                                        true,
                                                  ),
                                                  icon: Icon(
                                                    Icons.close_rounded,
                                                    size: 18,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      GlassPanel(
                                        key: const ValueKey('chat-composer'),
                                        borderRadius: BorderRadius.circular(26),
                                        padding: EdgeInsets.all(7),
                                        child: Column(
                                          children: [
                                            AnimatedSize(
                                              duration: const Duration(
                                                milliseconds: 220,
                                              ),
                                              curve: Curves.easeOutCubic,
                                              alignment: Alignment.bottomCenter,
                                              child: _composerPhoto(),
                                            ),
                                            if (_document != null)
                                              ListTile(
                                                key: const ValueKey(
                                                  'document-preview',
                                                ),
                                                dense: true,
                                                leading: const Icon(
                                                  Icons.description_outlined,
                                                  color: ChatFlexColors.orange,
                                                ),
                                                title: Text(
                                                  _document!.name,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                ),
                                                subtitle: Text(
                                                  context
                                                      .l10n
                                                      .documentReadyHint
                                                      .called,
                                                ),
                                                trailing: IconButton(
                                                  tooltip:
                                                      context.l10n.removeFile,
                                                  icon: const Icon(Icons.close),
                                                  onPressed: () => setState(
                                                    () => _document = null,
                                                  ),
                                                ),
                                              ),
                                            if (_filename != null)
                                              ListTile(
                                                dense: true,
                                                leading: Icon(
                                                  Icons.image_outlined,
                                                ),
                                                title: Text(
                                                  _filename!,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                ),
                                                trailing: IconButton(
                                                  tooltip:
                                                      context.l10n.removeImage,
                                                  icon: Icon(Icons.close),
                                                  onPressed: () => setState(() {
                                                    _image = null;
                                                    _filename = null;
                                                  }),
                                                ),
                                              ),
                                            Listener(
                                              onPointerDown: (_) => unawaited(
                                                _imagePaste.refresh(),
                                              ),
                                              child: TextField(
                                                key: const ValueKey('composer'),
                                                controller: _input,
                                                focusNode: _composerFocus,
                                                contextMenuBuilder:
                                                    _composerMenu,
                                                contentInsertionConfiguration:
                                                    ContentInsertionConfiguration(
                                                      onContentInserted:
                                                          (
                                                            content,
                                                          ) => unawaited(
                                                            _pastePhoto(
                                                              _shrunk(
                                                                Future.value(
                                                                  content.data,
                                                                ),
                                                              ),
                                                            ),
                                                          ),
                                                    ),
                                                minLines: 1,
                                                maxLines: 5,
                                                textDirection:
                                                    Directionality.of(context),
                                                decoration: InputDecoration(
                                                  hintText: _dictating
                                                      ? context
                                                            .l10n
                                                            .listeningStatus
                                                      : _photo != null ||
                                                            _pasting != null
                                                      ? context
                                                            .l10n
                                                            .photoReadyHint
                                                      : _study != null
                                                      ? tr(
                                                          context,
                                                          'صوّر المسألة ولا اكتب سؤالك في ${_study!.subjectName}…',
                                                          'Snap or type your ${_study!.subjectName} question…',
                                                        )
                                                      : context
                                                            .l10n
                                                            .messagePlaceholder,
                                                  filled: false,
                                                  border: InputBorder.none,
                                                  enabledBorder:
                                                      InputBorder.none,
                                                  focusedBorder:
                                                      InputBorder.none,
                                                  contentPadding:
                                                      EdgeInsets.symmetric(
                                                        horizontal: 14,
                                                        vertical: 12,
                                                      ),
                                                ),
                                              ),
                                            ),
                                            if (!_dictating &&
                                                _dictationReview != null &&
                                                _input.text.contains(
                                                  _dictationReview!.said,
                                                ))
                                              DictationReviewRow(
                                                unsure: _input.unsure,
                                                onFix: _fixDictatedWord,
                                                onRedo: _redoDictation,
                                              ),
                                            if (_dictating)
                                              DictationBar(
                                                level: _dictationLevel,
                                                stage: _dictationStage,
                                                limit: dictationLimit,
                                                strong:
                                                    _serverDictation != null,
                                                cancelTooltip:
                                                    context.l10n.cancel,
                                                doneTooltip:
                                                    context.l10n.stopDictation,
                                                onCancel: _cancelDictation,
                                                onDone: _toggleDictation,
                                              )
                                            else
                                              Row(
                                                textDirection:
                                                    TextDirection.ltr,
                                                children: [
                                                  IconButton(
                                                    tooltip: context
                                                        .l10n
                                                        .addAttachment,
                                                    onPressed: _attachments,
                                                    onLongPress: _attachments,
                                                    icon: Icon(
                                                      Icons
                                                          .add_circle_outline_rounded,
                                                    ),
                                                  ),
                                                  Expanded(
                                                    child: Align(
                                                      alignment:
                                                          Alignment.centerLeft,
                                                      child: Row(
                                                        mainAxisSize:
                                                            MainAxisSize.min,
                                                        children: [
                                                          Flexible(
                                                            child: TextButton.icon(
                                                              key: const ValueKey(
                                                                'level-button',
                                                              ),
                                                              onPressed:
                                                                  _openLevels,
                                                              icon: Icon(
                                                                _level.icon,
                                                                size: 16,
                                                              ),
                                                              label: Text(
                                                                _level.label(
                                                                  context.l10n,
                                                                ),
                                                                maxLines: 1,
                                                                overflow:
                                                                    TextOverflow
                                                                        .ellipsis,
                                                              ),
                                                            ),
                                                          ),
                                                          if (_user != null)
                                                            Flexible(
                                                              child: DeepThinkButton(
                                                                on: _deep,
                                                                onTap:
                                                                    _toggleDeep,
                                                              ),
                                                            ),
                                                          if (_study != null)
                                                            InputChip(
                                                              key: const ValueKey(
                                                                'study-chip',
                                                              ),
                                                              avatar: const Icon(
                                                                Icons
                                                                    .school_rounded,
                                                                size: 16,
                                                              ),
                                                              label: Text(
                                                                _study!
                                                                    .subjectName,
                                                              ),
                                                              visualDensity:
                                                                  VisualDensity
                                                                      .compact,
                                                              onPressed:
                                                                  _openStudy,
                                                              onDeleted: () =>
                                                                  setState(
                                                                    () =>
                                                                        _study =
                                                                            null,
                                                                  ),
                                                            ),
                                                          if (_webSearch)
                                                            InputChip(
                                                              key: const ValueKey(
                                                                'search-chip',
                                                              ),
                                                              avatar: const Icon(
                                                                Icons
                                                                    .travel_explore_rounded,
                                                                size: 16,
                                                              ),
                                                              label: Text(
                                                                context
                                                                    .l10n
                                                                    .searchChip,
                                                              ),
                                                              visualDensity:
                                                                  VisualDensity
                                                                      .compact,
                                                              onDeleted: () =>
                                                                  setState(
                                                                    () => _webSearch =
                                                                        false,
                                                                  ),
                                                            ),
                                                        ],
                                                      ),
                                                    ),
                                                  ),
                                                  IconButton(
                                                    key: const ValueKey(
                                                      'dictation-button',
                                                    ),
                                                    tooltip: _dictating
                                                        ? context
                                                              .l10n
                                                              .stopDictation
                                                        : context.l10n.dictate,
                                                    onPressed:
                                                        _busy ||
                                                            _loadingConversation
                                                        ? null
                                                        : _toggleDictation,
                                                    style: _dictating
                                                        ? IconButton.styleFrom(
                                                            backgroundColor: Colors
                                                                .red
                                                                .withValues(
                                                                  alpha:
                                                                      .12 +
                                                                      _dictationLevel *
                                                                          .25,
                                                                ),
                                                            foregroundColor:
                                                                Colors
                                                                    .red
                                                                    .shade600,
                                                          )
                                                        : null,
                                                    icon: Icon(
                                                      _dictating
                                                          ? Icons.stop_rounded
                                                          : Icons
                                                                .mic_none_rounded,
                                                    ),
                                                  ),
                                                  IconButton(
                                                    tooltip: context
                                                        .l10n
                                                        .voiceConversation,
                                                    onPressed:
                                                        _busy ||
                                                            _loadingConversation ||
                                                            _pendingText !=
                                                                null ||
                                                            _image != null
                                                        ? null
                                                        : _openVoice,
                                                    style: IconButton.styleFrom(
                                                      backgroundColor:
                                                          ChatFlexColors.orange
                                                              .withValues(
                                                                alpha: .12,
                                                              ),
                                                      foregroundColor:
                                                          ChatFlexColors.orange,
                                                    ),
                                                    icon: Icon(
                                                      Icons.graphic_eq_rounded,
                                                    ),
                                                  ),
                                                  SizedBox(width: 6),
                                                  IconButton.filled(
                                                    key: const ValueKey(
                                                      'send-or-stop',
                                                    ),
                                                    tooltip: _busy
                                                        ? context.l10n.stopReply
                                                        : context.l10n.send,
                                                    onPressed: _busy
                                                        ? _stopReply
                                                        : _loadingConversation
                                                        ? null
                                                        : _send,
                                                    style: IconButton.styleFrom(
                                                      backgroundColor:
                                                          ChatFlexColors
                                                              .orangeStrong,
                                                      foregroundColor:
                                                          Colors.white,
                                                    ),
                                                    icon: Icon(
                                                      _busy
                                                          ? Icons.stop_rounded
                                                          : Icons
                                                                .arrow_upward_rounded,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                          ],
                                        ),
                                      ),
                                      SizedBox(height: 8),
                                      Text(
                                        context.l10n.chatFooter,
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          color: scheme.onSurfaceVariant,
                                          fontSize: 11,
                                        ),
                                      ),
                                    ],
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
            );
          },
        ),
      ),
    );
  }
}

/// Asks for a chat's new name. Owns its text controller so it outlives the
/// closing animation.
class _RenameDialog extends StatefulWidget {
  const _RenameDialog({required this.current});
  final String current;

  @override
  State<_RenameDialog> createState() => _RenameDialogState();
}

class _RenameDialogState extends State<_RenameDialog> {
  late final _controller = TextEditingController(text: widget.current);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _done() {
    final value = _controller.text.trim();
    Navigator.pop(context, value.isEmpty ? null : value);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(context.l10n.renameConversation),
    content: TextField(
      key: const ValueKey('rename-conversation-field'),
      controller: _controller,
      autofocus: true,
      maxLength: 120,
      onSubmitted: (_) => _done(),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(context.l10n.cancel),
      ),
      FilledButton(
        key: const ValueKey('confirm-rename-conversation'),
        onPressed: _done,
        child: Text(context.l10n.saveTitle),
      ),
    ],
  );
}

/// After a 👎: "what should the reply have been?" (optional). The answer
/// reaches the owner's review and, once approved, teaches Libo.
class _BadReplyNoteSheet extends StatefulWidget {
  const _BadReplyNoteSheet();

  @override
  State<_BadReplyNoteSheet> createState() => _BadReplyNoteSheetState();
}

class _BadReplyNoteSheetState extends State<_BadReplyNoteSheet> {
  final _note = TextEditingController();

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        0,
        20,
        20 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            l10n.badReplyNoteTitle,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('bad-reply-note'),
            controller: _note,
            autofocus: true,
            minLines: 2,
            maxLines: 5,
            maxLength: 1000,
            decoration: InputDecoration(
              hintText: l10n.badReplyNoteHint,
              border: const OutlineInputBorder(),
            ),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                key: const ValueKey('bad-reply-skip'),
                onPressed: () => Navigator.pop(context),
                child: Text(l10n.badReplyNoteSkip),
              ),
              const SizedBox(width: 8),
              FilledButton(
                key: const ValueKey('bad-reply-send'),
                onPressed: () => Navigator.pop(context, _note.text),
                child: Text(l10n.badReplyNoteSend),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _DeleteAccountDialog extends StatefulWidget {
  const _DeleteAccountDialog();

  @override
  State<_DeleteAccountDialog> createState() => _DeleteAccountDialogState();
}

class _DeleteAccountDialogState extends State<_DeleteAccountDialog> {
  final _word = TextEditingController();

  @override
  void dispose() {
    _word.dispose();
    super.dispose();
  }

  bool get _typed {
    final word = _word.text.trim().toLowerCase();
    return word == 'حذف' || word == 'delete';
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AlertDialog(
      title: Text(l10n.deleteAccountTitle),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(l10n.deleteAccountBody),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('delete-account-word'),
            controller: _word,
            autofocus: true,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(labelText: l10n.deleteAccountType),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const ValueKey('delete-account-confirm'),
          style: FilledButton.styleFrom(backgroundColor: ChatFlexColors.danger),
          onPressed: _typed ? () => Navigator.pop(context, true) : null,
          child: Text(l10n.deleteAccountConfirm),
        ),
      ],
    );
  }
}

/// «رد بلا نت» under a reply the phone wrote, with «جاوب بالنت» once the
/// internet is back.
class _OnDeviceBadge extends StatelessWidget {
  const _OnDeviceBadge({this.onAnswerOnline});

  final VoidCallback? onAnswerOnline;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Wrap(
      key: const ValueKey('on-device-badge'),
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 8,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.cloud_off_rounded, size: 14, color: scheme.outline),
            const SizedBox(width: 4),
            Text(
              context.l10n.offlineReplyBadge,
              style: TextStyle(color: scheme.outline, fontSize: 12),
            ),
          ],
        ),
        if (onAnswerOnline != null)
          TextButton(
            key: const ValueKey('answer-online'),
            onPressed: onAnswerOnline,
            child: Text(context.l10n.offlineAnswerOnline),
          ),
      ],
    );
  }
}
