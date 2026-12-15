import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/app_localizations.dart';
import '../providers/system_font_provider.dart';
import '../providers/work_card_display_provider.dart';
import '../widgets/settings_section.dart';

class WorkCardDisplaySettingsScreen extends ConsumerWidget {
  const WorkCardDisplaySettingsScreen({super.key});

  Future<void> _resetToDefault(BuildContext context, WidgetRef ref) async {
    await confirmAndRestoreSettingsDefaults(
      context: context,
      restore: ref.read(workCardDisplayProvider.notifier).resetToDefault,
    );
  }

  bool _isZh(BuildContext context) =>
      Localizations.localeOf(context).languageCode == 'zh';

  Future<void> _pickFont(
    BuildContext context,
    WidgetRef ref,
    String currentFamily,
  ) async {
    final fonts = ref.read(systemFontFamiliesProvider).valueOrNull ?? const [];
    final result = await showDialog<String>(
      context: context,
      builder: (_) => _CardFontPickerDialog(
        currentFamily: currentFamily,
        fontFamilies: fonts,
      ),
    );
    if (result == null) return;
    await ref.read(workCardDisplayProvider.notifier).updateFontFamily(result);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(workCardDisplayProvider);
    final notifier = ref.read(workCardDisplayProvider.notifier);
    final zh = _isZh(context);

    return SettingsSubpageScaffold(
      title: S.of(context).workCardDisplaySettings,
      onRestoreDefaults: () => _resetToDefault(context, ref),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SettingsSectionList(
            children: [
              _SegmentedSettingTile<WorkCardSize>(
                icon: Icons.photo_size_select_large,
                title: S.of(context).cardSize,
                subtitle: S.of(context).workCardSizeSubtitle,
                selected: settings.cardSize,
                options: {
                  WorkCardSize.normal: S.of(context).cardSizeNormal,
                  WorkCardSize.large: S.of(context).cardSizeLarge,
                  WorkCardSize.extraLarge: S.of(context).cardSizeExtraLarge,
                },
                onSelected: notifier.updateCardSize,
              ),
              SettingsListTile(
                icon: Icons.font_download_outlined,
                title: zh ? '卡片字体' : 'Card font',
                subtitle: settings.fontFamily.isEmpty
                    ? (zh ? '跟随主题默认' : 'Follow theme default')
                    : settings.fontFamily,
                trailing: const Icon(Icons.arrow_forward_ios, size: 16),
                onTap: () => _pickFont(context, ref, settings.fontFamily),
              ),
              _ScaleSliderSettingTile(
                icon: Icons.title,
                title: zh ? '标题字号' : 'Title font size',
                subtitle: zh
                    ? '相对默认标题字号的缩放比例'
                    : 'Scale relative to the default title size',
                value: settings.titleFontScale,
                onChanged: notifier.updateTitleFontScale,
              ),
              _ScaleSliderSettingTile(
                icon: Icons.format_size,
                title: zh ? '辅助字号' : 'Info font size',
                subtitle: zh
                    ? '社团、价格、评分、标签等文字的大小'
                    : 'Scale for circle, price, rating, tags and metadata',
                value: settings.bodyFontScale,
                onChanged: notifier.updateBodyFontScale,
              ),
              SettingsSwitchTile(
                icon: Icons.star,
                title: S.of(context).ratingInfo,
                subtitle: S.of(context).showRatingAndReviewCount,
                value: settings.showRating,
                onChanged: (_) => notifier.toggleRating(),
              ),
              SettingsSwitchTile(
                icon: Icons.attach_money,
                title: S.of(context).priceInfo,
                subtitle: S.of(context).showWorkPrice,
                value: settings.showPrice,
                onChanged: (_) => notifier.togglePrice(),
              ),
              SettingsSwitchTile(
                icon: Icons.access_time,
                title: S.of(context).durationInfo,
                subtitle: S.of(context).showWorkTotalDuration,
                value: settings.showDuration,
                onChanged: (_) => notifier.toggleDuration(),
              ),
              SettingsSwitchTile(
                icon: Icons.shopping_cart,
                title: S.of(context).salesInfo,
                subtitle: S.of(context).showWorkSalesCount,
                value: settings.showSales,
                onChanged: (_) => notifier.toggleSales(),
              ),
              SettingsSwitchTile(
                icon: Icons.calendar_today,
                title: S.of(context).releaseDateInfo,
                subtitle: S.of(context).showWorkReleaseDate,
                value: settings.showReleaseDate,
                onChanged: (_) => notifier.toggleReleaseDate(),
              ),
              SettingsSwitchTile(
                icon: Icons.group,
                title: S.of(context).circleInfo,
                subtitle: S.of(context).showWorkCircle,
                value: settings.showCircle,
                onChanged: (_) => notifier.toggleCircle(),
              ),
              SettingsSwitchTile(
                icon: Icons.closed_caption,
                title: S.of(context).subtitleTagLabel,
                subtitle: S.of(context).showSubtitleTagOnCard,
                value: settings.showSubtitleTag,
                onChanged: (_) => notifier.toggleSubtitleTag(),
              ),
              SettingsSwitchTile(
                icon: Icons.person,
                title: S.of(context).ageRatingLabel,
                subtitle: S.of(context).showAgeRatingOnCard,
                value: settings.showAgeRating,
                onChanged: (_) => notifier.toggleAgeRating(),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ScaleSliderSettingTile extends StatelessWidget {
  const _ScaleSliderSettingTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final double value;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ListTile(
            leading: Icon(icon, color: colorScheme.primary),
            title: Text(title),
            subtitle: Text(subtitle),
            trailing: Text(
              '${(value * 100).round()}%',
              style: TextStyle(
                fontWeight: FontWeight.w600,
                color: colorScheme.primary,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Slider(
              min: WorkCardDisplaySettings.minFontScale,
              max: WorkCardDisplaySettings.maxFontScale,
              divisions: 20,
              value: value.clamp(
                WorkCardDisplaySettings.minFontScale,
                WorkCardDisplaySettings.maxFontScale,
              ),
              label: '${(value * 100).round()}%',
              onChanged: onChanged,
            ),
          ),
        ],
      ),
    );
  }
}

class _CardFontPickerDialog extends StatefulWidget {
  const _CardFontPickerDialog({
    required this.currentFamily,
    required this.fontFamilies,
  });

  final String currentFamily;
  final List<String> fontFamilies;

  @override
  State<_CardFontPickerDialog> createState() => _CardFontPickerDialogState();
}

class _CardFontPickerDialogState extends State<_CardFontPickerDialog> {
  final TextEditingController _searchController = TextEditingController();
  late final List<String> _fallbackFonts;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _fallbackFonts = widget.fontFamilies.isEmpty
        ? const [
            'Noto Sans CJK SC',
            'Noto Sans CJK TC',
            'Noto Sans CJK JP',
            'Source Han Sans SC',
            'WenQuanYi Micro Hei',
            'Microsoft YaHei',
            'PingFang SC',
            'DejaVu Sans',
            'Liberation Sans',
          ]
        : widget.fontFamilies;
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    final query = _query.trim().toLowerCase();
    final fonts = query.isEmpty
        ? _fallbackFonts
        : _fallbackFonts
            .where((name) => name.toLowerCase().contains(query))
            .toList();
    return AlertDialog(
      title: Text(zh ? '选择卡片字体' : 'Choose card font'),
      content: SizedBox(
        width: 420,
        height: 440,
        child: Column(
          children: [
            TextField(
              controller: _searchController,
              autofocus: true,
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search),
                hintText: zh ? '搜索或输入字体名' : 'Search or type font family',
                border: const OutlineInputBorder(),
              ),
              onChanged: (value) => setState(() => _query = value),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: ListView(
                children: [
                  ListTile(
                    leading: Icon(
                      widget.currentFamily.isEmpty
                          ? Icons.radio_button_checked
                          : Icons.radio_button_unchecked,
                    ),
                    title: Text(zh ? '跟随主题默认' : 'Follow theme default'),
                    onTap: () => Navigator.of(context).pop(''),
                  ),
                  if (query.isNotEmpty &&
                      !_fallbackFonts.any(
                        (name) => name.toLowerCase() == query,
                      ))
                    ListTile(
                      leading: const Icon(Icons.check),
                      title: Text(query),
                      subtitle: Text(zh ? '使用手动输入的字体名' : 'Use typed font family'),
                      onTap: () => Navigator.of(context).pop(_query.trim()),
                    ),
                  for (final family in fonts)
                    ListTile(
                      dense: true,
                      leading: Icon(
                        widget.currentFamily == family
                            ? Icons.radio_button_checked
                            : Icons.radio_button_unchecked,
                      ),
                      title: Text(
                        family,
                        style: TextStyle(fontFamily: family),
                      ),
                      onTap: () => Navigator.of(context).pop(family),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(zh ? '取消' : 'Cancel'),
        ),
      ],
    );
  }
}

class _SegmentedSettingTile<T> extends StatelessWidget {
  const _SegmentedSettingTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.options,
    required this.onSelected,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final T selected;
  final Map<T, String> options;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ListTile(
            leading: Icon(
              icon,
              color: Theme.of(context).colorScheme.primary,
            ),
            title: Text(title),
            subtitle: Text(subtitle),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: SizedBox(
              width: double.infinity,
              child: SegmentedButton<T>(
                showSelectedIcon: false,
                segments: [
                  for (final entry in options.entries)
                    ButtonSegment<T>(
                      value: entry.key,
                      label: Text(entry.value),
                    ),
                ],
                selected: {selected},
                onSelectionChanged: (selection) {
                  onSelected(selection.single);
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}
