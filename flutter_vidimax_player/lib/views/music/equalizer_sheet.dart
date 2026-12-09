import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../controllers/music_controller.dart';
import '../../utils/app_theme.dart';

class EqualizerBottomSheet extends StatefulWidget {
  const EqualizerBottomSheet({super.key});

  static void show(BuildContext context) {
    final musicCtrl = Provider.of<MusicController>(context, listen: false);
    musicCtrl.loadEqualizerInfo();
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (_) => const EqualizerBottomSheet(),
    );
  }

  @override
  State<EqualizerBottomSheet> createState() => _EqualizerBottomSheetState();
}

class _EqualizerBottomSheetState extends State<EqualizerBottomSheet> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      Provider.of<MusicController>(context, listen: false).loadEqualizerInfo();
    });
  }

  String _formatDb(int millibels) {
    final db = millibels / 100.0;
    if (db > 0) return '+${db.toStringAsFixed(1)}';
    return db.toStringAsFixed(1);
  }

  @override
  Widget build(BuildContext context) {
    final musicCtrl = Provider.of<MusicController>(context);
    final isDark = AppTheme.isDark(context);
    final bands = musicCtrl.eqBands;
    final minMb = musicCtrl.eqMinMb.toDouble();
    final maxMb = (musicCtrl.eqMaxMb > musicCtrl.eqMinMb ? musicCtrl.eqMaxMb : 1500).toDouble();
    final eqEnabled = musicCtrl.eqEnabled;

    return DraggableScrollableSheet(
      initialChildSize: 0.82,
      minChildSize: 0.5,
      maxChildSize: 0.94,
      expand: false,
      builder: (context, scrollController) {
        return Container(
          decoration: BoxDecoration(
            color: AppTheme.surface(context),
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(isDark ? 0.55 : 0.18),
                blurRadius: 24,
                offset: const Offset(0, -6),
              ),
            ],
          ),
          child: Column(
            children: [
              // Drag Handle
              Center(
                child: Container(
                  margin: const EdgeInsets.only(top: 10, bottom: 6),
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: isDark ? Colors.white24 : AppTheme.borderLight,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),

              // Header with ON/OFF Switch & Reset
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 6, 12, 10),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: eqEnabled
                            ? AppTheme.accentEmerald.withOpacity(0.16)
                            : AppTheme.accent(context).withOpacity(0.12),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(
                        Icons.equalizer_rounded,
                        color: eqEnabled ? AppTheme.accentEmerald : AppTheme.accent(context),
                        size: 22,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Equalizer & Audio FX',
                            style: TextStyle(
                              color: AppTheme.textPrimary(context),
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            eqEnabled ? 'Preset: ${musicCtrl.eqPreset}' : 'Equalizer Off',
                            style: TextStyle(
                              color: eqEnabled ? AppTheme.accentEmerald : AppTheme.textMuted(context),
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: Icon(Icons.restart_alt_rounded, color: AppTheme.textSecondary(context)),
                      tooltip: 'Reset Equalizer',
                      onPressed: () => musicCtrl.resetEqualizer(),
                    ),
                    Switch(
                      value: eqEnabled,
                      activeColor: AppTheme.accentEmerald,
                      onChanged: (val) => musicCtrl.setEqualizerEnabled(val),
                    ),
                    IconButton(
                      icon: Icon(Icons.close_rounded, color: AppTheme.textSecondary(context)),
                      tooltip: 'Close',
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
              ),
              Divider(color: AppTheme.border(context), height: 1),

              Expanded(
                child: ListView(
                  controller: scrollController,
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
                  children: [
                    if (!musicCtrl.eqSupported)
                      Container(
                        margin: const EdgeInsets.only(bottom: 12),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF59E0B).withOpacity(0.14),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: const Color(0xFFF59E0B).withOpacity(0.4)),
                        ),
                        child: Text(
                          'Start playing any track first if your device needs an active audio session to adjust DSP effects.',
                          style: TextStyle(fontSize: 12, color: AppTheme.textPrimary(context)),
                        ),
                      ),

                    // Presets Label + Horizontal Strip
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'SOUND PRESETS',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.1,
                            color: AppTheme.textMuted(context),
                          ),
                        ),
                        Text(
                          '${musicCtrl.eqPresets.length} Profiles',
                          style: TextStyle(
                            fontSize: 11,
                            color: AppTheme.textMuted(context),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      height: 38,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: musicCtrl.eqPresets.length,
                        separatorBuilder: (_, __) => const SizedBox(width: 8),
                        itemBuilder: (context, idx) {
                          final preset = musicCtrl.eqPresets[idx];
                          final selected = musicCtrl.eqPreset == preset;
                          return InkWell(
                            onTap: () => musicCtrl.applyEqualizerPreset(preset),
                            borderRadius: BorderRadius.circular(12),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                              decoration: BoxDecoration(
                                color: selected
                                    ? (eqEnabled ? AppTheme.accentEmerald : AppTheme.accent(context))
                                    : AppTheme.card(context),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: selected
                                      ? (eqEnabled ? AppTheme.accentEmerald : AppTheme.accent(context))
                                      : AppTheme.border(context),
                                ),
                              ),
                              alignment: Alignment.center,
                              child: Text(
                                preset,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: selected
                                      ? (eqEnabled ? Colors.white : AppTheme.onAccent(context))
                                      : AppTheme.textSecondary(context),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 18),

                    // Multi-band Vertical Equalizer Card
                    AnimatedOpacity(
                      duration: const Duration(milliseconds: 180),
                      opacity: eqEnabled ? 1.0 : 0.45,
                      child: IgnorePointer(
                        ignoring: !eqEnabled,
                        child: Container(
                          padding: const EdgeInsets.fromLTRB(12, 16, 12, 14),
                          decoration: BoxDecoration(
                            color: AppTheme.card(context),
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(color: AppTheme.border(context)),
                          ),
                          child: Column(
                            children: [
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    'FREQUENCY BANDS (dB)',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: 1.0,
                                      color: AppTheme.textMuted(context),
                                    ),
                                  ),
                                  Text(
                                    '${_formatDb(musicCtrl.eqMinMb)} to ${_formatDb(musicCtrl.eqMaxMb)} dB',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      color: AppTheme.textMuted(context),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 14),
                              if (bands.isEmpty)
                                Padding(
                                  padding: const EdgeInsets.symmetric(vertical: 28),
                                  child: Text(
                                    'Initializing hardware equalizer bands...',
                                    style: TextStyle(color: AppTheme.textMuted(context), fontSize: 12),
                                  ),
                                )
                              else
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                                  children: bands.map((band) {
                                    final val = band.levelMb.toDouble().clamp(minMb, maxMb);
                                    return Expanded(
                                      child: Column(
                                        children: [
                                          Text(
                                            _formatDb(band.levelMb),
                                            style: TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w700,
                                              color: band.levelMb == 0
                                                  ? AppTheme.textMuted(context)
                                                  : (eqEnabled
                                                      ? AppTheme.accentEmerald
                                                      : AppTheme.textPrimary(context)),
                                            ),
                                          ),
                                          const SizedBox(height: 6),
                                          SizedBox(
                                            height: 175,
                                            child: RotatedBox(
                                              quarterTurns: 3,
                                              child: SliderTheme(
                                                data: SliderTheme.of(context).copyWith(
                                                  activeTrackColor: eqEnabled
                                                      ? AppTheme.accentEmerald
                                                      : AppTheme.textMuted(context),
                                                  inactiveTrackColor:
                                                      isDark ? Colors.white12 : Colors.black12,
                                                  thumbColor: eqEnabled
                                                      ? AppTheme.accentEmerald
                                                      : AppTheme.accent(context),
                                                  thumbShape: const RoundSliderThumbShape(
                                                    enabledThumbRadius: 7,
                                                  ),
                                                  overlayShape: const RoundSliderOverlayShape(
                                                    overlayRadius: 14,
                                                  ),
                                                  trackHeight: 4,
                                                ),
                                                child: Slider(
                                                  value: val,
                                                  min: minMb,
                                                  max: maxMb,
                                                  onChanged: (newVal) {
                                                    musicCtrl.setBandLevel(band.index, newVal.round());
                                                  },
                                                ),
                                              ),
                                            ),
                                          ),
                                          const SizedBox(height: 6),
                                          Text(
                                            band.label,
                                            style: TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w700,
                                              color: AppTheme.textSecondary(context),
                                            ),
                                          ),
                                        ],
                                      ),
                                    );
                                  }).toList(),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),

                    // Bass Boost, Loudness & Virtualizer Controls
                    AnimatedOpacity(
                      duration: const Duration(milliseconds: 180),
                      opacity: eqEnabled ? 1.0 : 0.45,
                      child: IgnorePointer(
                        ignoring: !eqEnabled,
                        child: Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: AppTheme.card(context),
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(color: AppTheme.border(context)),
                          ),
                          child: Column(
                            children: [
                              _buildEffectSlider(
                                context: context,
                                icon: Icons.speaker_rounded,
                                label: 'Bass Boost',
                                valueText: '${(musicCtrl.bassStrength / 10).round()}%',
                                value: musicCtrl.bassStrength.toDouble(),
                                max: 1000,
                                onChanged: (val) => musicCtrl.setBassStrength(val.round()),
                              ),
                              const SizedBox(height: 8),
                              _buildEffectSlider(
                                context: context,
                                icon: Icons.volume_up_rounded,
                                label: 'Loudness Enhancer',
                                valueText: '+${(musicCtrl.loudnessGainMb / 100.0).toStringAsFixed(1)} dB',
                                value: musicCtrl.loudnessGainMb.toDouble(),
                                max: 1500,
                                onChanged: (val) => musicCtrl.setLoudnessGain(val.round()),
                              ),
                              const SizedBox(height: 8),
                              _buildEffectSlider(
                                context: context,
                                icon: Icons.surround_sound_rounded,
                                label: '3D Virtualizer',
                                valueText: '${(musicCtrl.virtualizerStrength / 10).round()}%',
                                value: musicCtrl.virtualizerStrength.toDouble(),
                                max: 1000,
                                onChanged: (val) => musicCtrl.setVirtualizerStrength(val.round()),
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
      },
    );
  }

  Widget _buildEffectSlider({
    required BuildContext context,
    required IconData icon,
    required String label,
    required String valueText,
    required double value,
    required double max,
    required ValueChanged<double> onChanged,
  }) {
    final isDark = AppTheme.isDark(context);
    return Column(
      children: [
        Row(
          children: [
            Icon(icon, size: 18, color: AppTheme.accentEmerald),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.textPrimary(context),
                ),
              ),
            ),
            Text(
              valueText,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: value > 0 ? AppTheme.accentEmerald : AppTheme.textMuted(context),
              ),
            ),
          ],
        ),
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            activeTrackColor: AppTheme.accentEmerald,
            inactiveTrackColor: isDark ? Colors.white12 : Colors.black12,
            thumbColor: AppTheme.accentEmerald,
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
            overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
            trackHeight: 4,
          ),
          child: Slider(
            value: value.clamp(0.0, max),
            min: 0.0,
            max: max,
            onChanged: onChanged,
          ),
        ),
      ],
    );
  }
}
