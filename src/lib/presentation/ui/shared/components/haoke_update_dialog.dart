import 'package:flutter/material.dart';
import 'package:whph/presentation/ui/shared/constants/app_theme.dart';
import 'package:whph/presentation/ui/shared/services/haoke_update_service.dart';

/// Editorial Warm Paper dialog presenting a verified Haoke signed client update.
class HaokeUpdateDialog extends StatelessWidget {
  final HaokeUpdateRelease release;
  final VoidCallback onOpenReleasePage;
  final VoidCallback onLater;
  final VoidCallback onIgnore;

  const HaokeUpdateDialog({
    super.key,
    required this.release,
    required this.onOpenReleasePage,
    required this.onLater,
    required this.onIgnore,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isZh = Localizations.localeOf(context).languageCode.toLowerCase().startsWith('zh');
    final notes = release.notesForLanguage(isZh ? 'zh' : 'en');
    final sizeMb = (release.sizeBytes / (1024 * 1024)).toStringAsFixed(1);

    return AlertDialog(
      titlePadding: const EdgeInsets.fromLTRB(22, 22, 22, 8),
      contentPadding: const EdgeInsets.fromLTRB(22, 8, 22, 16),
      actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
      title: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: theme.colorScheme.primary.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(
              Icons.system_update_alt_rounded,
              color: theme.colorScheme.primary,
              size: 20,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isZh ? '发现浩科新版' : 'Haoke Update Available',
                  style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 2),
                Text(
                  'v${release.versionName}  ·  $sizeMb MB',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 280),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (notes.isNotEmpty)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppTheme.surface2,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: AppTheme.dividerColor),
                  ),
                  child: Text(
                    notes,
                    style: theme.textTheme.bodyMedium?.copyWith(height: 1.5),
                  ),
                ),
              const SizedBox(height: 10),
              Text(
                isZh
                    ? '已通过浩科 Ed25519 签名验证。点击下方按钮将在外部浏览器打开版本发布页，不会自动静默下载或安装。'
                    : 'Verified with Haoke Ed25519 signature. Opens the verified release page in your browser without silent downloads.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: AppTheme.secondaryTextColor,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: onIgnore,
          child: Text(
            isZh ? '忽略此版本' : 'Ignore',
            style: TextStyle(color: AppTheme.secondaryTextColor),
          ),
        ),
        TextButton(
          onPressed: onLater,
          child: Text(isZh ? '稍后' : 'Later'),
        ),
        FilledButton(
          onPressed: onOpenReleasePage,
          child: Text(isZh ? '前往更新页' : 'Open Release Page'),
        ),
      ],
    );
  }
}
