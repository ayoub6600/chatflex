import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'moamalat_env.dart';
import 'smart_fill_controller.dart';

const Color _successGreen = Color(0xff0E8A4B);

/// The friendly helper shown above the payment page when the bank's card form
/// is on screen: our own character offers "Smart Fill", says up front what the
/// tap does (fills the saved card AND accepts the payment terms), then confirms
/// and gets out of the way. It sits ABOVE the payment page (never over it), so
/// it cannot cover a Moamalat control, and it shrinks to one slim row when the
/// keyboard is open.
class SmartFillAssistant extends StatelessWidget {
  const SmartFillAssistant({super.key, required this.env, required this.controller});

  final MoamalatEnv env;
  final SmartFillController controller;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final phase = controller.phase;
        final visible = phase == SmartFillPhase.ready ||
            phase == SmartFillPhase.filling ||
            phase == SmartFillPhase.success ||
            phase == SmartFillPhase.failed;
        final keyboardOpen = MediaQuery.of(context).viewInsets.bottom > 0;
        Widget child;
        if (controller.offerOtp) {
          // The code step is handled by the bar docked above the keyboard (OtpBottomBar), nothing up here.
          child = const SizedBox.shrink(key: ValueKey('smart-fill-otp-top'));
        } else if (!visible) {
          child = const SizedBox.shrink(key: ValueKey('smart-fill-hidden'));
        } else if (phase == SmartFillPhase.success && controller.collapsed) {
          child = _chip();
        } else if (keyboardOpen) {
          child = _compact(phase);
        } else {
          child = _card(phase);
        }
        return AnimatedSize(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
          alignment: Alignment.topCenter,
          child: AnimatedSwitcher(duration: const Duration(milliseconds: 180), child: child),
        );
      },
    );
  }

  // ---- copy ---------------------------------------------------------------------------------------
  String get _consent => env.t('بالضغط على تعبئة ذكية، سيتم تعبئة بيانات بطاقتك والموافقة على شروط الدفع.',
      'Tap Smart Fill and we will fill in your card details and accept the payment terms.');

  String _title(SmartFillPhase phase) {
    switch (phase) {
      case SmartFillPhase.success:
        return env.t('تمام 👌 بيانات البطاقة جاهزة، كمّل عملية الدفع.', 'All set 👌 Your card details are ready - continue the payment.');
      case SmartFillPhase.failed:
        return controller.lastResult?.formNotRecognised == true
            ? env.t('تعذر تعبئة البطاقة تلقائياً', 'We could not fill in the card automatically')
            : env.t('تعذر إكمال التعبئة، حاول مرة أخرى', 'We could not finish filling in - please try again');
      default:
        return env.t('نقدر نعبّيلك بيانات البطاقة تلقائياً 👌', 'We can fill in your card details for you 👌');
    }
  }

  String _buttonLabel(SmartFillPhase phase) {
    switch (phase) {
      case SmartFillPhase.success:
        return env.t('✓ تمت التعبئة بنجاح', '✓ Filled successfully');
      case SmartFillPhase.failed:
        return env.t('إعادة المحاولة', 'Try again');
      default:
        return env.t('تعبئة ذكية', 'Smart Fill');
    }
  }

  // ---- pieces -------------------------------------------------------------------------------------
  Widget _mascot(double size) {
    // The Otlop app mark, in a soft rounded tile.
    return Container(
      width: size,
      height: size,
      padding: EdgeInsets.all(size * 0.12),
      decoration: BoxDecoration(color: env.accent.withOpacity(0.10), borderRadius: BorderRadius.circular(size * 0.28)),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(size * 0.2),
        child: Image.asset(controller.support.assistantAsset, fit: BoxFit.contain, errorBuilder: (_, __, ___) => Icon(Icons.bolt_rounded, color: env.accent)),
      ),
    );
  }

  Widget _button(SmartFillPhase phase, {bool compact = false}) {
    final busy = phase == SmartFillPhase.filling;
    final done = phase == SmartFillPhase.success;
    final label = Text(_buttonLabel(phase), maxLines: 1, overflow: TextOverflow.ellipsis, style: env.style(size: compact ? 12.5 : 14.5, weight: FontWeight.w800, color: Colors.white));
    final button = FilledButton(
      key: const Key('smart-fill-button'),
      style: FilledButton.styleFrom(
        backgroundColor: done ? _successGreen : env.accent,
        disabledBackgroundColor: done ? _successGreen : env.accent.withOpacity(0.55),
        minimumSize: Size(compact ? 96 : 0, compact ? 38 : 46),
        padding: EdgeInsets.symmetric(horizontal: compact ? 10 : 16),
      ),
      onPressed: (busy || done) ? null : controller.fill,
      child: busy
          ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white))
          : label,
    );
    return compact ? button : SizedBox(width: double.infinity, child: button);
  }

  BoxDecoration get _box => BoxDecoration(
        color: env.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: env.border),
        boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.05), blurRadius: 10, offset: const Offset(0, 3))],
      );

  Widget _card(SmartFillPhase phase) {
    final success = phase == SmartFillPhase.success;
    return Container(
      key: const Key('smart-fill-card'),
      margin: const EdgeInsets.fromLTRB(12, 6, 12, 4),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      decoration: _box,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
          _mascot(50),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text(_title(phase), key: const Key('smart-fill-title'), style: env.style(size: 13.5, weight: FontWeight.w800)),
              if (!success) ...[
                const SizedBox(height: 3),
                Text(_consent, key: const Key('smart-fill-consent'), style: env.style(size: 11.5, weight: FontWeight.w500, color: env.muted)),
              ],
            ]),
          ),
          InkWell(
            key: const Key('smart-fill-minimize'),
            onTap: controller.collapse,
            borderRadius: BorderRadius.circular(16),
            child: Padding(padding: const EdgeInsets.all(4), child: Icon(Icons.keyboard_arrow_up_rounded, size: 22, color: env.muted)),
          ),
        ]),
        const SizedBox(height: 10),
        _button(phase),
      ]),
    );
  }

  /// One slim row while the keyboard is open - the consent sentence stays visible.
  Widget _compact(SmartFillPhase phase) {
    final success = phase == SmartFillPhase.success;
    return Container(
      key: const Key('smart-fill-compact'),
      margin: const EdgeInsets.fromLTRB(12, 4, 12, 4),
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
      decoration: _box,
      child: Row(children: [
        _mascot(34),
        const SizedBox(width: 8),
        Expanded(
          child: Text(success ? _title(phase) : (phase == SmartFillPhase.failed ? _title(phase) : _consent),
              key: const Key('smart-fill-compact-text'), maxLines: 3, overflow: TextOverflow.ellipsis, style: env.style(size: 10.5, weight: FontWeight.w600, color: env.muted)),
        ),
        const SizedBox(width: 8),
        _button(phase, compact: true),
      ]),
    );
  }

  /// After success the panel gets out of the way: a small green chip, tap to open it again.
  Widget _chip() {
    return Align(
      key: const Key('smart-fill-chip'),
      alignment: AlignmentDirectional.centerStart,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
        child: InkWell(
          onTap: controller.expand,
          borderRadius: BorderRadius.circular(20),
          child: Container(
            padding: const EdgeInsetsDirectional.fromSTEB(6, 4, 12, 4),
            decoration: BoxDecoration(color: _successGreen.withOpacity(0.10), borderRadius: BorderRadius.circular(20), border: Border.all(color: _successGreen.withOpacity(0.35))),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              _mascot(24),
              const SizedBox(width: 6),
              Text(env.t('✓ تمت التعبئة', '✓ Filled'), style: env.style(size: 12, weight: FontWeight.w800, color: _successGreen)),
            ]),
          ),
        ),
      ),
    );
  }
}


/// The bank's SMS-code step, docked right above the keyboard: one field where iOS offers the code «From Messages»
/// (one tap), which the app types into the bank's own OTP field, and «تأكيد الدفع», the customer's tap that presses
/// the bank's Verify. If the bank page cannot be reached the code is copied for pasting there instead.
class OtpBottomBar extends StatefulWidget {
  const OtpBottomBar({super.key, required this.env, required this.controller});

  final MoamalatEnv env;
  final SmartFillController controller;

  @override
  State<OtpBottomBar> createState() => _OtpBottomBarState();
}

enum _OtpState { waiting, sending, inBank, copied, confirming, confirmFailed }

class _OtpBottomBarState extends State<OtpBottomBar> {
  final _code = TextEditingController();
  final _focus = FocusNode();
  _OtpState _state = _OtpState.waiting;
  String _sent = '';

  MoamalatEnv get env => widget.env;

  @override
  void initState() {
    super.initState();
    _code.addListener(_changed);
    // Open the keyboard at once: the SMS arrives within seconds and iOS puts the code right on top of it.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  @override
  void dispose() {
    _code.dispose();
    _focus.dispose();
    super.dispose();
  }

  String get _digits => normalizeDigits(_code.text).replaceAll(RegExp(r'\D'), '');

  void _changed() {
    final d = _digits;
    // iOS fills the whole code at once from Messages: hand it to the bank as soon as it looks complete.
    if (d.length >= 6 && d != _sent && _state != _OtpState.sending) _send();
    setState(() {});
  }

  Future<void> _send() async {
    final code = _digits;
    if (code.length < 4) return;
    setState(() {
      _state = _OtpState.sending;
      _sent = code;
    });
    final ok = await widget.controller.fillOtp(code);
    if (!mounted) return;
    if (!ok) await env.clipboard.copy(code);
    HapticFeedback.selectionClick();
    setState(() => _state = ok ? _OtpState.inBank : _OtpState.copied);
  }

  Future<void> _confirm() async {
    if (_state != _OtpState.inBank && _state != _OtpState.confirmFailed) return;
    setState(() => _state = _OtpState.confirming);
    _focus.unfocus();
    final ok = await widget.controller.submitOtp();
    if (!mounted) return;
    HapticFeedback.mediumImpact();
    setState(() => _state = ok ? _OtpState.confirming : _OtpState.confirmFailed);
  }

  @override
  Widget build(BuildContext context) {
    final canConfirm = _state == _OtpState.inBank || _state == _OtpState.confirmFailed;
    final note = switch (_state) {
      _OtpState.waiting => env.t('رمز البنك يطلع فوق الكيبورد «From Messages» — المسه', 'The bank code shows above the keyboard — tap it'),
      _OtpState.sending => env.t('ندخّل الرمز في صفحة البنك…', 'Putting the code in the bank page…'),
      _OtpState.inBank => env.t('✓ الرمز في صفحة البنك — اضغط «تأكيد الدفع»', '✓ The code is in the bank page — tap Confirm'),
      _OtpState.copied => env.t('نسخنا الرمز: الصقه في خانة OTP بالبنك واضغط Verify', 'Copied: paste it in the bank OTP box and tap Verify'),
      _OtpState.confirming => env.t('جارٍ تأكيد الدفع مع البنك…', 'Confirming with the bank…'),
      _OtpState.confirmFailed => env.t('اضغط Verify في صفحة البنك', 'Tap Verify on the bank page'),
    };
    final good = _state == _OtpState.inBank || _state == _OtpState.confirming;
    return Material(
      key: const Key('smart-fill-otp-bar'),
      color: env.surface,
      elevation: 8,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(
              child: Directionality(
                textDirection: TextDirection.ltr,
                child: TextField(
                  key: const Key('smart-fill-otp-field'),
                  controller: _code,
                  focusNode: _focus,
                  keyboardType: TextInputType.number,
                  autofillHints: const [AutofillHints.oneTimeCode],
                  maxLength: 8,
                  textAlign: TextAlign.center,
                  enabled: _state != _OtpState.confirming,
                  style: env.style(size: 20, weight: FontWeight.w900).copyWith(letterSpacing: 5),
                  decoration: InputDecoration(
                    counterText: '',
                    hintText: env.t('رمز الرسالة', 'SMS code'),
                    hintStyle: env.style(size: 14, weight: FontWeight.w600, color: env.muted),
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                    filled: true,
                    fillColor: env.background,
                    prefixIcon: Icon(good ? Icons.check_circle_rounded : Icons.sms_rounded, color: good ? const Color(0xff0E8A4B) : env.accent, size: 20),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: env.border)),
                    enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: good ? const Color(0xff0E8A4B) : env.border)),
                    focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: env.accent, width: 1.8)),
                  ),
                  onSubmitted: (_) => _state == _OtpState.inBank ? _confirm() : _send(),
                ),
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              height: 48,
              child: FilledButton(
                key: const Key('smart-fill-otp-confirm'),
                style: FilledButton.styleFrom(
                  backgroundColor: env.accent,
                  disabledBackgroundColor: env.accent.withOpacity(0.35),
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                onPressed: canConfirm ? _confirm : null,
                child: _state == _OtpState.confirming || _state == _OtpState.sending
                    ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2.2, color: Colors.white))
                    : Text(env.t('تأكيد الدفع', 'Confirm'), style: env.style(size: 14.5, weight: FontWeight.w800, color: Colors.white)),
              ),
            ),
          ]),
          const SizedBox(height: 6),
          Text(note, key: const Key('smart-fill-otp-note'), textAlign: TextAlign.center,
              style: env.style(size: 11.5, weight: FontWeight.w700, color: good ? const Color(0xff0E8A4B) : env.muted)),
        ]),
      ),
    );
  }
}
