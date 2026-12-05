// «فريق دعم أطلب» — the JSON the Otlop API sends for the support-team assistant (voice-lab/SPEC.md §1).
// Parsing is forgiving on purpose: a missing or oddly typed field never throws, it just falls back.

import 'package:customer/app/support_assistant/team_ringtone.dart';

double _d(dynamic v) => v is num ? v.toDouble() : double.tryParse('${v ?? ''}') ?? 0;
double? _dn(dynamic v) => v == null ? null : (v is num ? v.toDouble() : double.tryParse('$v'));
int _i(dynamic v, [int def = 0]) => v is num ? v.toInt() : int.tryParse('${v ?? ''}') ?? def;
Map<String, dynamic> _m(dynamic v) => v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};
List<dynamic> _l(dynamic v) => v is List ? v : const [];
String? _s(dynamic v) {
  final s = v?.toString().trim();
  return (s == null || s.isEmpty || s == 'null') ? null : s;
}

bool? _b(dynamic v) {
  if (v is bool) return v;
  if (v is num) return v != 0;
  if (v is String) {
    if (v == 'true' || v == '1') return true;
    if (v == 'false' || v == '0') return false;
  }
  return null;
}

class AssistantAgent {
  final String id;
  final String name;
  final String gender; // m | f
  final String? photoUrl;
  final String style;

  const AssistantAgent({required this.id, required this.name, this.gender = 'm', this.photoUrl, this.style = ''});

  bool get isFemale => gender == 'f';

  /// First letter of the name for the initials avatar (Arabic names have no case).
  String get initial => name.trim().isEmpty ? '؟' : name.trim().characters1;

  factory AssistantAgent.fromJson(Map<String, dynamic> j) => AssistantAgent(
        id: _s(j['id']) ?? '',
        name: _s(j['name']) ?? '',
        gender: _s(j['gender']) == 'f' ? 'f' : 'm',
        photoUrl: _s(j['photo_url']),
        style: _s(j['style']) ?? '',
      );

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'gender': gender, 'photo_url': photoUrl, 'style': style};
}

extension on String {
  /// The first user-visible character (enough for Arabic/Latin names; avoids pulling the characters package in).
  String get characters1 => runes.isEmpty ? '' : String.fromCharCode(runes.first);
}

class AssistantConfig {
  final bool enabled;
  final List<AssistantAgent> team;
  final int callMaxSeconds;

  const AssistantConfig({this.enabled = false, this.team = const [], this.callMaxSeconds = 300});

  static const off = AssistantConfig();

  /// On only when the server says so for THIS user and at least one agent is on.
  bool get isOn => enabled && team.isNotEmpty;

  factory AssistantConfig.fromJson(Map<String, dynamic> j) {
    final body = j['data'] is Map ? _m(j['data']) : j;
    final team = _l(body['team']).whereType<Map>().map((e) => AssistantAgent.fromJson(_m(e))).where((a) => a.id.isNotEmpty && a.name.isNotEmpty).toList();
    final max = _i(body['call_max_seconds'], 300);
    return AssistantConfig(enabled: _b(body['enabled']) == true, team: team, callMaxSeconds: max > 0 ? max : 300);
  }
}

/// What the client needs to open the Gemini Live socket (the token is single-use and short-lived; the setup is locked in it).
class LiveCallInfo {
  final String token;
  final String wsUrl;
  final Map<String, dynamic> setup;
  final int maxSeconds;

  const LiveCallInfo({required this.token, required this.wsUrl, required this.setup, required this.maxSeconds});

  static const defaultWsUrl =
      'wss://generativelanguage.googleapis.com/ws/google.ai.generativelanguage.v1beta.GenerativeService.BidiGenerateContentConstrained';

  factory LiveCallInfo.fromJson(Map<String, dynamic> j) => LiveCallInfo(
        token: _s(j['token']) ?? '',
        wsUrl: _s(j['ws_url']) ?? defaultWsUrl,
        setup: _m(j['setup']),
        maxSeconds: _i(j['max_seconds'], 300) > 0 ? _i(j['max_seconds'], 300) : 300,
      );

  /// Only an encrypted socket (wss) may carry the call's token and the customer's voice.
  bool get secure => Uri.tryParse(wsUrl)?.scheme == 'wss';

  /// The socket address with `access_token` (added unless the server already put it in ws_url).
  Uri get uri {
    final base = Uri.parse(wsUrl);
    if (base.queryParameters.containsKey('access_token') || token.isEmpty) return base;
    return base.replace(queryParameters: {...base.queryParameters, 'access_token': token});
  }
}

class AssistantSessionStart {
  final String sessionId;
  final String mode;
  final AssistantAgent? agent;
  final LiveCallInfo? call;
  final String? greeting;
  final String? reply;

  /// Text chat started with `resume: true` and the server handed back the last chat (under an hour old): continue it,
  /// no new greeting.
  final bool resumed;

  /// An answered team call the server wants recorded (`record: true` in the answer).
  final bool record;

  /// `record` exactly as the server sent it: null when it said nothing (an API older than Team calls v2).
  final bool? recordAsked;

  /// Team calls v3: the ringtone named in the answer (`ringtone`), so the next ring is already on the phone.
  final TeamRingtone? ringtone;

  /// Team calls v3 «تبي تسمع المكالمة معانا؟»: the owner listens, so the captions go up every [liveEveryMs]
  /// (`live: {post: true, every_ms: 1500}` in the answer). False / absent: the v2 rule (optional, ≤ every 3 s).
  final bool livePost;
  final int? liveEveryMs;

  /// Team calls v2 (owner 2026-11-30: every call recorded). A team call / callback is recorded when the server says
  /// `record: true` (it always does); a call the customer started unless the server says `record: false` (switched off,
  /// or no recording for this account) — an older API says nothing and the recording waits on the phone for it.
  bool shouldRecord({required bool teamCall}) => teamCall ? record : recordAsked != false;

  const AssistantSessionStart({
    required this.sessionId,
    required this.mode,
    this.agent,
    this.call,
    this.greeting,
    this.reply,
    this.resumed = false,
    this.record = false,
    this.recordAsked,
    this.livePost = false,
    this.liveEveryMs,
    this.ringtone,
  });

  factory AssistantSessionStart.fromJson(Map<String, dynamic> j) {
    final body = j['data'] is Map ? _m(j['data']) : j;
    return AssistantSessionStart(
      sessionId: _s(body['session_id']) ?? _s(body['id']) ?? '',
      mode: _s(body['mode']) ?? (body['call'] is Map ? 'call' : 'text'),
      agent: body['agent'] is Map ? AssistantAgent.fromJson(_m(body['agent'])) : null,
      call: body['call'] is Map ? LiveCallInfo.fromJson(_m(body['call'])) : null,
      greeting: _s(body['greeting']),
      reply: _s(body['reply']),
      resumed: _b(body['resumed']) == true,
      record: _b(body['record']) == true,
      recordAsked: _b(body['record']),
      livePost: body['live'] is Map && _b(_m(body['live'])['post']) == true,
      liveEveryMs: body['live'] is Map ? int.tryParse('${_m(body['live'])['every_ms'] ?? ''}') : null,
      ringtone: body['ringtone'] == null ? null : TeamRingtone.parse(body['ringtone'], body),
    );
  }
}

// ---------- earlier conversations (GET /assistant/history) ----------

class AssistantHistoryMessage {
  final bool mine;
  final String text;

  const AssistantHistoryMessage({required this.mine, required this.text});
}

/// One earlier conversation with an agent: a text chat or a call (its transcript).
class AssistantHistorySession {
  final String id;
  final String mode; // text | call
  final String? agentId;
  final DateTime? startedAt;
  final bool open;
  final List<AssistantHistoryMessage> messages;

  const AssistantHistorySession({required this.id, this.mode = 'text', this.agentId, this.startedAt, this.open = false, this.messages = const []});

  bool get isCall => mode == 'call';

  factory AssistantHistorySession.fromJson(Map<String, dynamic> j) {
    final agent = j['agent'];
    return AssistantHistorySession(
      id: _s(j['id']) ?? _s(j['session_id']) ?? '',
      mode: _s(j['mode']) == 'call' ? 'call' : 'text',
      agentId: agent is Map ? _s(agent['id']) : _s(agent),
      startedAt: DateTime.tryParse(_s(j['started_at']) ?? '')?.toLocal(),
      open: _b(j['open']) == true,
      messages: _l(j['messages'])
          .whereType<Map>()
          .map((m) => AssistantHistoryMessage(mine: _b(m['me']) == true, text: _s(m['text']) ?? ''))
          .where((m) => m.text.isNotEmpty)
          .toList(),
    );
  }

  /// `{sessions: [...]}` (also wrapped in `data`), oldest first as the server sends it; empty sessions are dropped.
  static List<AssistantHistorySession> listFrom(dynamic raw) {
    if (raw is! Map) return const [];
    final body = raw['data'] is Map ? _m(raw['data']) : _m(raw);
    return _l(body['sessions'])
        .whereType<Map>()
        .map((e) => AssistantHistorySession.fromJson(_m(e)))
        .where((s) => s.id.isNotEmpty && s.messages.isNotEmpty)
        .toList();
  }
}

/// The small date divider above a conversation: «اليوم»، «امبارح»، «قبل يومين»، «قبل 3 أيام»… then the date.
/// Calendar days in local time, so 23:50 yesterday is «امبارح» at 00:10 today.
String assistantDayLabel(DateTime day, DateTime now, {bool arabic = true}) {
  final d = DateTime(day.year, day.month, day.day);
  final today = DateTime(now.year, now.month, now.day);
  final n = (today.difference(d).inHours / 24).round(); // a DST day is 23 or 25 hours
  if (n <= 0) return arabic ? 'اليوم' : 'Today';
  if (n == 1) return arabic ? 'امبارح' : 'Yesterday';
  if (n <= 30) {
    if (!arabic) return '$n days ago';
    if (n == 2) return 'قبل يومين';
    return n <= 10 ? 'قبل $n أيام' : 'قبل $n يوم';
  }
  return '${d.day}/${d.month}/${d.year}';
}

/// One row of the chat list: a date divider, a «مكالمة 📞» tag, or a message.
class AssistantChatRow {
  final String? divider;
  final bool callTag;
  final AssistantHistoryMessage? message;

  const AssistantChatRow.divider(String label)
      : divider = label,
        callTag = false,
        message = null;
  const AssistantChatRow.call()
      : divider = null,
        callTag = true,
        message = null;
  const AssistantChatRow.message(AssistantHistoryMessage m)
      : divider = null,
        callTag = false,
        message = m;
}

/// The earlier conversations as chat rows, oldest first: a date divider whenever the day changes, «مكالمة 📞» above a
/// call's transcript, then its lines. [currentId] (the resumed chat, shown as the live conversation) is left out. When
/// [currentStartsToday] and the last earlier day is not today, an «اليوم» divider closes the list so the new
/// conversation sits under its own day.
List<AssistantChatRow> assistantHistoryRows(
  List<AssistantHistorySession> sessions, {
  required DateTime now,
  String? currentId,
  bool currentStartsToday = true,
  bool arabic = true,
}) {
  final rows = <AssistantChatRow>[];
  String? lastDay;
  for (final s in sessions) {
    if (s.id == currentId || s.messages.isEmpty) continue;
    final label = assistantDayLabel(s.startedAt ?? now, now, arabic: arabic);
    if (label != lastDay) {
      rows.add(AssistantChatRow.divider(label));
      lastDay = label;
    }
    if (s.isCall) rows.add(const AssistantChatRow.call());
    for (final m in s.messages) {
      rows.add(AssistantChatRow.message(m));
    }
  }
  final today = assistantDayLabel(now, now, arabic: arabic);
  if (rows.isNotEmpty && currentStartsToday && lastDay != today) rows.add(AssistantChatRow.divider(today));
  return rows;
}

class AssistantCartLine {
  final String name;
  final int quantity;
  final String note;
  final double total;
  final bool isCard;

  const AssistantCartLine({required this.name, required this.quantity, this.note = '', this.total = 0, this.isCard = false});

  factory AssistantCartLine.fromJson(Map<String, dynamic> j) {
    final q = _i(j['quantity'] ?? j['qty'], 1);
    final unit = _dn(j['unit_price'] ?? j['price']);
    final ref = _s(j['ref']) ?? '';
    return AssistantCartLine(
      name: _s(j['name']) ?? _s(j['item']) ?? _s(j['title']) ?? '',
      quantity: q,
      note: _s(j['note']) ?? '',
      total: _dn(j['line_total'] ?? j['total']) ?? ((unit ?? 0) * q),
      isCard: ref.startsWith('c:') || _s(j['kind']) == 'card' || _s(j['type']) == 'card',
    );
  }
}

/// The live cart the agent is building (the server owns and prices it; the app only shows it).
class AssistantCart {
  final List<AssistantCartLine> lines;
  final double subtotal;
  final double delivery;
  final double cardsTotal;
  final double total;
  final String currency;
  final String? mode; // delivery | pickup | null
  final bool? walletEnough;
  final String? payment; // wallet | cash | null
  final String? place;

  const AssistantCart({
    this.lines = const [],
    this.subtotal = 0,
    this.delivery = 0,
    this.cardsTotal = 0,
    this.total = 0,
    this.currency = 'د.ل',
    this.mode,
    this.walletEnough,
    this.payment,
    this.place,
  });

  bool get isEmpty => lines.isEmpty;

  /// Accepts the summary itself or any object that carries one under `cart` (tool results, /message replies).
  /// Returns null when there is no cart in [raw] (so the previous cart stays on screen).
  static AssistantCart? fromAny(dynamic raw) {
    if (raw is! Map) return null;
    final m = _m(raw);
    if (m['cart'] is Map) return fromAny(m['cart']);
    if (m['summary'] is Map) return fromAny(m['summary']);
    if (m['lines'] is! List) return null;
    final lines = [
      ..._l(m['lines']).whereType<Map>().map((e) => AssistantCartLine.fromJson(_m(e))),
      ..._l(m['cards']).whereType<Map>().map((e) {
        final line = AssistantCartLine.fromJson(_m(e));
        return AssistantCartLine(name: line.name, quantity: line.quantity, note: line.note, total: line.total, isCard: true);
      }),
    ].where((l) => l.name.isNotEmpty).toList();
    final subtotal = _d(m['items_subtotal'] ?? m['subtotal']);
    final delivery = _d(m['delivery_fee'] ?? m['delivery']);
    final cards = _d(m['cards_total']);
    final deliverTo = _m(m['deliver_to']);
    final pickupFrom = _m(m['pickup_from']);
    final mode = _s(m['mode']);
    return AssistantCart(
      lines: lines,
      subtotal: subtotal,
      delivery: delivery,
      cardsTotal: cards,
      total: _dn(m['total']) ?? (subtotal + delivery + cards),
      currency: _s(m['currency']) ?? 'د.ل',
      mode: (mode == 'delivery' || mode == 'pickup') ? mode : null,
      walletEnough: _b(m['wallet_enough']),
      payment: _s(m['payment']) ?? _s(m['payment_method']),
      place: _s(deliverTo['label']) ?? _s(deliverTo['name']) ?? _s(pickupFrom['store']) ?? _s(pickupFrom['name']) ?? _s(m['address_label']),
    );
  }
}

class HandoffProduct {
  final String productId;
  final int quantity;
  final String note;
  final double price;

  /// The chosen option of a product with flavours/sizes («سنتوب برتقال»): its variant row id, sku and label.
  final String? variantId;
  final String? variantSku;
  final String? variantOption;
  final String? variantImage;

  const HandoffProduct(
      {required this.productId,
      required this.quantity,
      this.note = '',
      this.price = 0,
      this.variantId,
      this.variantSku,
      this.variantOption,
      this.variantImage});

  factory HandoffProduct.fromJson(Map<String, dynamic> j) => HandoffProduct(
        productId: _s(j['product_id']) ?? '',
        quantity: _i(j['quantity'], 1).clamp(1, 50),
        note: _s(j['note']) ?? '',
        price: _d(j['price']),
        variantId: _s(j['variant_id']),
        variantSku: _s(j['variant_sku']),
        variantOption: _s(j['variant_option']),
        variantImage: _s(j['variant_image']),
      );

  /// One cart line per product AND option (two flavours of one product are two lines).
  String get lineKey => variantId == null ? productId : '$productId~$variantId';
}

class HandoffCard {
  final String anisProductId;
  final int quantity;
  final double price;
  final String name;

  const HandoffCard({required this.anisProductId, required this.quantity, this.price = 0, this.name = ''});

  factory HandoffCard.fromJson(Map<String, dynamic> j) => HandoffCard(
        anisProductId: _s(j['anis_product_id']) ?? _s(j['product_id']) ?? '',
        // The Anis checkout sheet sells at most 10 of one card at a time.
        quantity: _i(j['quantity'], 1).clamp(1, 10),
        price: _d(j['price']),
        name: _s(j['name']) ?? '',
      );
}

/// One cart line for the app's cart (which has no per-line note): same product and option, quantities added up.
class HandoffCartLine {
  final String productId;
  final int quantity;
  final List<String> notes;
  final String? variantId;
  final String? variantSku;
  final String? variantOption;
  final String? variantImage;

  /// The price the agent quoted (the option's price): used only when the product page has no price for that option.
  final double price;

  const HandoffCartLine(this.productId, this.quantity, this.notes,
      {this.variantId, this.variantSku, this.variantOption, this.variantImage, this.price = 0});

  bool get hasVariant => variantId != null;
}

/// The confirmed cart in app terms (GET /assistant/sessions/{id}/handoff).
class AssistantHandoff {
  /// The names CartController uses for payment methods (PaymentGateway.wallet.name / PaymentGateway.cod.name).
  static const walletGateway = 'wallet';
  static const cashGateway = 'cod';

  final String? vendorId;
  final List<HandoffProduct> products;
  final List<HandoffCard> cards;
  final String mode; // delivery | pickup
  final String? addressId; // a saved address id, "current", or null
  final String payment; // wallet | cash
  final Map<String, dynamic> totals;

  const AssistantHandoff({
    this.vendorId,
    this.products = const [],
    this.cards = const [],
    this.mode = 'delivery',
    this.addressId,
    this.payment = 'wallet',
    this.totals = const {},
  });

  /// Null when [raw] is not a handoff (e.g. `handoff: true` or an error body).
  static AssistantHandoff? tryParse(dynamic raw) {
    if (raw is! Map) return null;
    final j = _m(raw);
    final body = j['data'] is Map ? _m(j['data']) : (j['handoff'] is Map ? _m(j['handoff']) : j);
    if (body['products'] is! List && body['cards'] is! List) return null;
    final products = _l(body['products']).whereType<Map>().map((e) => HandoffProduct.fromJson(_m(e))).where((p) => p.productId.isNotEmpty).toList();
    final cards = _l(body['cards']).whereType<Map>().map((e) => HandoffCard.fromJson(_m(e))).where((c) => c.anisProductId.isNotEmpty).toList();
    return AssistantHandoff(
      vendorId: _s(body['vendor_id']),
      products: products,
      cards: cards,
      mode: _s(body['mode']) == 'pickup' ? 'pickup' : 'delivery',
      addressId: _s(body['address_id']),
      payment: _s(body['payment']) == 'cash' ? 'cash' : 'wallet',
      totals: _m(body['totals']),
    );
  }

  bool get isEmpty => products.isEmpty && cards.isEmpty;
  bool get isPickup => mode == 'pickup';

  /// CartController.selectedProductType value.
  String get productType => isPickup ? 'TakeAway' : 'Delivery';

  /// CartController.selectedPaymentMethod value. Pickup is wallet-only in the app, whatever was said.
  String get paymentGateway => (payment == 'cash' && !isPickup) ? cashGateway : walletGateway;

  /// A saved address to preselect (null for "current location" or none).
  String? get savedAddressId => (addressId == null || addressId == 'current') ? null : addressId;

  /// The app's cart keeps one line per product, so lines that differ only by note are merged (quantities summed, the
  /// notes kept in order for the order remark).
  List<HandoffCartLine> get cartLines {
    final first = <String, HandoffProduct>{};
    final qty = <String, int>{};
    final notes = <String, List<String>>{};
    for (final p in products) {
      final k = p.lineKey; // product + option
      first.putIfAbsent(k, () => p);
      qty[k] = (qty[k] ?? 0) + p.quantity;
      if (p.note.isNotEmpty) notes.putIfAbsent(k, () => []).add(p.quantity > 1 ? '${p.quantity}× ${p.note}' : p.note);
    }
    return [
      for (final e in first.entries)
        HandoffCartLine(e.value.productId, qty[e.key]!.clamp(1, 50), notes[e.key] ?? const [],
            variantId: e.value.variantId,
            variantSku: e.value.variantSku,
            variantOption: e.value.variantOption,
            variantImage: e.value.variantImage,
            price: e.value.price)
    ];
  }

  /// The order remark that carries the per-line notes, e.g. «شاورما دجاج: بدون ثوم • بيبسي: باردة».
  /// [names] maps product id → product name; an unknown name falls back to the note alone.
  String remark(Map<String, String> names) {
    final parts = <String>[];
    for (final line in cartLines) {
      if (line.notes.isEmpty) continue;
      var name = names[line.productId];
      if (name != null && name.isNotEmpty && (line.variantOption ?? '').isNotEmpty) name = '$name (${line.variantOption})';
      final text = line.notes.join('، ');
      parts.add(name == null || name.isEmpty ? text : '$name: $text');
    }
    return parts.join(' • ');
  }
}

/// The answer of POST /assistant/sessions/{id}/message.
class AssistantReply {
  final String reply;
  final AssistantCart? cart;
  final AssistantHandoff? handoff;

  /// The server confirmed the cart but sent only a flag (`handoff: true`): fetch GET /handoff.
  final bool handoffReady;

  /// A rest house booked in this chat (the app offers «شوف الحجز»).
  final String? rentalBookingId;

  /// A phone card bought in this chat (buy_card): the app offers «افتح الكرت» (PIN + «اشحن الآن»).
  final String? cardSaleId;

  /// The agent handed the chat to a colleague (`transfer` / `transfer_to` in the reply).
  final AssistantTransfer? transfer;

  const AssistantReply(
      {required this.reply, this.cart, this.handoff, this.handoffReady = false, this.rentalBookingId, this.cardSaleId, this.transfer});

  factory AssistantReply.fromJson(Map<String, dynamic> j) {
    final body = j['data'] is Map ? _m(j['data']) : j;
    final h = body['handoff'];
    final parsed = AssistantHandoff.tryParse(h);
    return AssistantReply(
      reply: _s(body['reply']) ?? '',
      cart: AssistantCart.fromAny(body['cart']),
      handoff: parsed,
      handoffReady: parsed != null || h == true || (h is Map && h.isNotEmpty),
      rentalBookingId: _s(body['rental_booking_id']),
      cardSaleId: _s(body['card_sale_id']) ?? _s(j['card_sale_id']),
      transfer: AssistantTransfer.tryParse(body['transfer']),
    );
  }
}

/// True when a tool result says the cart was confirmed and handed to the app.
bool toolResultConfirmsHandoff(String name, Map<String, dynamic> result) =>
    name == 'confirm_order' && _b(result['ok']) == true && (_b(result['handoff']) ?? true);

/// The booking id when a tool result says a rest house was just booked (book_rental ok).
String? toolResultRentalBooking(String name, Map<String, dynamic> result) =>
    name == 'book_rental' && _b(result['ok']) == true ? _s(result['booking_id']) : null;

/// A ring from «فريق أطلب» (push `type: team_call`, or GET /assistant/calls/incoming).
class IncomingTeamCall {
  final String callId;
  final String purpose; // check_in | feedback | message (the owner ordered the call, Team calls v2)
  final AssistantAgent agent;
  final String title;
  final String subtitle;
  final DateTime? expiresAt;

  /// Team calls v3: the ringtone the server named (bundled id or an uploaded tone; see [TeamRingtone]).
  final TeamRingtone ringtone;

  const IncomingTeamCall(
      {required this.callId, required this.purpose, required this.agent, required this.title, required this.subtitle, this.expiresAt, this.ringtone = TeamRingtone.fallback});

  factory IncomingTeamCall.fromJson(Map<String, dynamic> j) {
    final a = j['agent'] is Map ? AssistantAgent.fromJson(_m(j['agent'])) : null;
    return IncomingTeamCall(
      callId: _s(j['call_id']) ?? '',
      purpose: _s(j['purpose']) ?? 'feedback',
      agent: a ?? AssistantAgent(id: _s(j['agent_id']) ?? '', name: _s(j['agent_name']) ?? '', photoUrl: _s(j['agent_photo'])),
      title: _s(j['title']) ?? a?.name ?? _s(j['agent_name']) ?? '',
      subtitle: _s(j['subtitle']) ?? '',
      expiresAt: DateTime.tryParse(_s(j['expires_at']) ?? '')?.toLocal(),
      ringtone: TeamRingtone.parse(j['ringtone'], j),
    );
  }

  /// The payload the native ring (CallKit / the Android full-screen ring) hands back on «رد» (all strings, as a push).
  Map<String, String> toPush() => {
        'type': 'team_call',
        'call_id': callId,
        'purpose': purpose,
        'agent_id': agent.id,
        'agent_name': agent.name,
        'agent_photo': agent.photoUrl ?? '',
        'title': title,
        'subtitle': subtitle,
        if (expiresAt != null) 'expires_at': expiresAt!.toUtc().toIso8601String(),
        'ringtone': ringtone.toPushValue(),
      };

  /// From a push's data map (all values are strings). The call id goes into API paths (answer/decline/tool/end), so
  /// anything but a plain id (letters, digits, `-`, `_`) is refused here.
  static IncomingTeamCall? fromPush(Map<String, dynamic> data) =>
      data['type']?.toString() == 'team_call' && isSafeCallId(data['call_id']?.toString()) ? IncomingTeamCall.fromJson(data) : null;

  /// A call/session id the app may put in a URL path: 1–80 of `A-Z a-z 0-9 - _` (UUIDs, numeric ids).
  static bool isSafeCallId(String? id) => id != null && RegExp(r'^[A-Za-z0-9_-]{1,80}$').hasMatch(id);

  bool get expired => expiresAt != null && DateTime.now().isAfter(expiresAt!);
}

/// A tool result that asks the phone to hang up once the agent finished its goodbye.
bool toolResultHangsUp(Map<String, dynamic> result) => _b(result['hangup']) == true;

// ---------------- cards bought by voice (buy_card / recharge_card) ----------------

/// The card sale a successful `buy_card` made (`card_sale_id` at the top or one level down, e.g. in `data`/`app`).
String? toolResultCardSale(String name, Map<String, dynamic> result) {
  if (name != 'buy_card' || _b(result['ok']) == false) return null;
  final direct = _s(result['card_sale_id']) ?? _s(result['sale_id']);
  if (direct != null) return direct;
  for (final v in result.values) {
    if (v is Map && _s(v['card_sale_id']) != null) return _s(v['card_sale_id']);
  }
  return null;
}

const _secretKeys = {
  'pin', 'pin_code', 'ussd', 'ussd_code', 'dial', 'serial', 'serial_number', 'card_number', 'secret', 'recharge', 'revealed', 'reveal'
};
const _cardKeys = {'card', 'cards', 'revealed_card', 'voucher', 'sale', 'card_sale'};
final _ussdLike = RegExp(r'[*#][0-9*#]{3,}#?');
final _longDigits = RegExp(r'(?<![+\d])\d{12,}');

/// What a tool's JSON may tell the model: never a card number, PIN, serial or USSD code. A server that splits its answer
/// into `model` (for Gemini) and the rest (for the app) is forwarded as `model` only; anything else is scrubbed: secret
/// keys dropped (and `number`/`code` inside a card object), USSD-like strings and 12+ digit runs masked.
Map<String, dynamic> modelSafeToolResult(Map<String, dynamic> result) {
  final source = result['model'] is Map ? _m(result['model']) : result;
  return _scrubMap(source, inCard: false);
}

Map<String, dynamic> _scrubMap(Map<String, dynamic> m, {required bool inCard}) => {
      for (final e in m.entries)
        if (!_secretKeys.contains(e.key) && !(inCard && (e.key == 'number' || e.key == 'code')))
          e.key: _scrubValue(e.value, inCard: _cardKeys.contains(e.key)),
    };

dynamic _scrubValue(dynamic v, {required bool inCard}) {
  if (v is Map) return _scrubMap(_m(v), inCard: inCard);
  if (v is List) return [for (final x in v) _scrubValue(x, inCard: inCard)];
  if (v is String) return v.replaceAll(_ussdLike, '***').replaceAll(_longDigits, '***');
  return v;
}

// ---------------- transfer between agents (team tool transfer_to) ----------------

/// The ONE place that reads the transfer contract (API c247dc4, SPEC-team-round-tf37 §3):
/// - call: the `transfer_to` tool result carries `transfer: {agent_id, from_session_id, mode}` only when the colleague is
///   free (a busy colleague: no `transfer`, the agent just says so and the call goes on);
/// - chat: the message reply carries a top-level `transfer: {agent_id, agent_name, from_session_id}` (null otherwise).
/// The new session is then POST /assistant/sessions {agent_id, mode, transfer_from: from_session_id}; a 409
/// (transfer_not_found | transfer_other_agent | transfer_used | transfer_expired) keeps the current agent.
class AssistantTransfer {
  final String agentId;
  final String agentName;
  final String? fromSessionId;
  final String? photoUrl;
  final String? gender;

  const AssistantTransfer({required this.agentId, required this.agentName, this.fromSessionId, this.photoUrl, this.gender});

  /// From a `transfer` object; [outer] = the tool result around it (its agent_name). Null when it is not a usable one.
  static AssistantTransfer? tryParse(dynamic raw, {Map<String, dynamic>? outer}) {
    if (raw is! Map) return null;
    final j = _m(raw);
    final agent = j['agent'] is Map ? _m(j['agent']) : const <String, dynamic>{};
    final id = _s(j['agent_id']) ?? _s(agent['id']) ?? _s(outer?['agent_id']);
    if (id == null) return null;
    return AssistantTransfer(
      agentId: id,
      agentName: _s(j['agent_name']) ?? _s(agent['name']) ?? _s(outer?['agent_name']) ?? '',
      fromSessionId: _s(j['from_session_id']),
      photoUrl: _s(j['agent_photo']) ?? _s(agent['photo_url']) ?? _s(outer?['agent_photo']),
      gender: _s(agent['gender']) ?? _s(j['agent_gender']),
    );
  }

  /// The new agent, completed from the team list when the server only sent an id.
  AssistantAgent agentFrom(List<AssistantAgent> team) {
    for (final a in team) {
      if (a.id == agentId) return a;
    }
    return AssistantAgent(id: agentId, name: agentName.isEmpty ? '؟' : agentName, gender: gender == 'f' ? 'f' : 'm', photoUrl: photoUrl);
  }
}

/// The transfer a `transfer_to` tool result asks for: only when it carries `transfer` (the colleague is free).
AssistantTransfer? toolResultTransfer(String name, Map<String, dynamic> result) =>
    name == 'transfer_to' && _b(result['ok']) != false ? AssistantTransfer.tryParse(result['transfer'], outer: result) : null;

/// A 409 on the colleague's session start: the transfer was refused, the current agent stays.
bool isTransferRefusal(String? reason) => reason != null && reason.startsWith('transfer_');
