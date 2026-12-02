import 'dart:math' as math;

import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

enum _VoiceState { listening, thinking, speaking }

class VoiceCallScreen extends StatefulWidget {
  const VoiceCallScreen({super.key});

  @override
  State<VoiceCallScreen> createState() => _VoiceCallScreenState();
}

class _VoiceCallScreenState extends State<VoiceCallScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse;
  _VoiceState _state = _VoiceState.listening;
  bool _muted = false;

  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1800),
    )..repeat();
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  String get _status => switch (_state) {
    _VoiceState.listening => _muted ? 'الميكروفون مكتوم' : 'نسمع فيك…',
    _VoiceState.thinking => 'نفكّر في طلبك…',
    _VoiceState.speaking => 'ChatFlex يتكلم…',
  };

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: ChatFlexColors.carbon,
    body: SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
        child: Column(
          children: [
            Row(
              children: [
                IconButton(
                  onPressed: context.pop,
                  icon: const Icon(
                    Icons.keyboard_arrow_down_rounded,
                    color: Colors.white,
                  ),
                ),
                const Expanded(
                  child: Column(
                    children: [
                      Text(
                        'محادثة صوتية',
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        'تجربة محلية · WebRTC غير موصول',
                        style: TextStyle(color: Colors.white54, fontSize: 11),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () {},
                  icon: const Icon(
                    Icons.more_horiz_rounded,
                    color: Colors.white,
                  ),
                ),
              ],
            ),
            const Spacer(),
            AnimatedBuilder(
              animation: _pulse,
              builder: (context, child) {
                final wave = (math.sin(_pulse.value * math.pi * 2) + 1) / 2;
                return Stack(
                  alignment: Alignment.center,
                  children: [
                    Container(
                      width: 190 + wave * 24,
                      height: 190 + wave * 24,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: ChatFlexColors.orange.withValues(alpha: .05),
                        border: Border.all(
                          color: ChatFlexColors.orange.withValues(alpha: .18),
                        ),
                      ),
                    ),
                    Container(
                      width: 142,
                      height: 142,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: const RadialGradient(
                          colors: [
                            ChatFlexColors.amber,
                            ChatFlexColors.orangeStrong,
                            ChatFlexColors.cocoa,
                          ],
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: ChatFlexColors.orange.withValues(alpha: .35),
                            blurRadius: 48,
                            spreadRadius: 4,
                          ),
                        ],
                      ),
                      child: const Center(
                        child: ChatFlexMark(
                          size: 72,
                          backgroundColor: ChatFlexColors.carbon,
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: 36),
            Text(
              _status,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 23,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 10),
            const Text(
              'اختر حالة لتجربة الاستماع والتفكير والرد قبل ربط المزود الحقيقي.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white54, height: 1.5),
            ),
            const SizedBox(height: 18),
            SegmentedButton<_VoiceState>(
              segments: const [
                ButtonSegment(
                  value: _VoiceState.listening,
                  label: Text('استماع'),
                ),
                ButtonSegment(
                  value: _VoiceState.thinking,
                  label: Text('تفكير'),
                ),
                ButtonSegment(value: _VoiceState.speaking, label: Text('رد')),
              ],
              selected: {_state},
              onSelectionChanged: (value) =>
                  setState(() => _state = value.first),
              style: ButtonStyle(
                foregroundColor: WidgetStateProperty.resolveWith(
                  (states) => states.contains(WidgetState.selected)
                      ? Colors.white
                      : Colors.white60,
                ),
                backgroundColor: WidgetStateProperty.resolveWith(
                  (states) => states.contains(WidgetState.selected)
                      ? ChatFlexColors.orangeStrong
                      : Colors.white10,
                ),
              ),
            ),
            const Spacer(),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _CallControl(
                  icon: _muted ? Icons.mic_off_rounded : Icons.mic_rounded,
                  label: _muted ? 'شغّل الصوت' : 'كتم',
                  onPressed: () => setState(() => _muted = !_muted),
                ),
                const SizedBox(width: 20),
                _CallControl(
                  icon: Icons.call_end_rounded,
                  label: 'إنهاء',
                  destructive: true,
                  onPressed: context.pop,
                ),
                const SizedBox(width: 20),
                _CallControl(
                  icon: Icons.tune_rounded,
                  label: 'الصوت',
                  onPressed: () {},
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}

class _CallControl extends StatelessWidget {
  const _CallControl({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.destructive = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPressed;
  final bool destructive;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      IconButton.filled(
        onPressed: onPressed,
        style: IconButton.styleFrom(
          backgroundColor: destructive
              ? const Color(0xFFD94A42)
              : Colors.white12,
          foregroundColor: Colors.white,
          minimumSize: const Size(60, 60),
        ),
        icon: Icon(icon, size: 27),
      ),
      const SizedBox(height: 7),
      Text(label, style: const TextStyle(color: Colors.white60, fontSize: 11)),
    ],
  );
}
