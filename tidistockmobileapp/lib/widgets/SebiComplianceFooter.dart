import 'package:flutter/material.dart';
import 'package:tidistockmobileapp/service/AppConfigService.dart';

/// Persistent SEBI Research Analyst compliance footer rendered at the bottom of
/// Home (`MarketPage`), Advisory screens, and Fundamental Scans.
class SebiComplianceFooter extends StatelessWidget {
  final EdgeInsetsGeometry padding;

  const SebiComplianceFooter({
    super.key,
    this.padding = const EdgeInsets.fromLTRB(16, 12, 16, 24),
  });

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String>(
      valueListenable: AppConfigService.instance.languageNotifier,
      builder: (context, lang, _) {
        return ValueListenableBuilder<AppRemoteConfig>(
          valueListenable: AppConfigService.instance.configNotifier,
          builder: (context, config, _) {
            final sebi = config.sebiCompliance;
            return Padding(
              padding: padding,
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(
                          Icons.verified_user_outlined,
                          size: 15,
                          color: Color(0xFF334155),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            sebi.raName,
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF1E293B),
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (sebi.sebiRegNumber.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        sebi.sebiRegNumber,
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF475569),
                        ),
                      ),
                    ],
                    const SizedBox(height: 6),
                    Text(
                      sebi.disclaimerFor(lang),
                      style: const TextStyle(
                        fontSize: 11,
                        height: 1.45,
                        color: Color(0xFF64748B),
                      ),
                    ),
                    if (sebi.grievanceEmail.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        lang == 'kn'
                            ? 'ದೂರು / ಸಹಾಯ: ${sebi.grievanceEmail}'
                            : 'Grievance / Support: ${sebi.grievanceEmail}',
                        style: const TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w500,
                          color: Color(0xFF475569),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}
