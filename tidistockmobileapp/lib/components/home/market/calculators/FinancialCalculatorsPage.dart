import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:tidistockmobileapp/components/home/market/calculators/ReverseCagrCalculatorPage.dart';
import 'package:tidistockmobileapp/widgets/customScaffold.dart';
import 'CagrCalculatorPage.dart';
import 'LoanCalculatorPage.dart';
import 'LumpsumCalculatorPage.dart';
import 'SipCalculatorPage.dart';
import 'SwpCalculatorPage.dart';

class FinancialCalculatorsPage extends StatefulWidget {
  const FinancialCalculatorsPage({super.key});

  @override
  State<FinancialCalculatorsPage> createState() => _FinancialCalculatorsPageState();
}

class _FinancialCalculatorsPageState extends State<FinancialCalculatorsPage>
    with SingleTickerProviderStateMixin {
  late AnimationController _pageController;
  late Animation<Offset> _slideAnimation;
  late Animation<double> _fadeAnimation;

  final List<_CalculatorMenuItem> calculators = [
    _CalculatorMenuItem(
      icon: Icons.stacked_line_chart,
      label: "SIP Calculator",
      page: SipCalculatorPage(),
      gradient: [Color(0xFF2563EB)],
      blurb: "Monthly investing: what it can grow to",
    ),
    _CalculatorMenuItem(
      icon: Icons.trending_up,
      label: "Lumpsum Calculator",
      page: LumpsumCalculatorPage(),
      gradient: [Color(0xFF7C3AED)],
      blurb: "One-time investment growth",
    ),
    _CalculatorMenuItem(
      icon: Icons.south,
      label: "SWP Calculator",
      page: SwpCalculatorPage(),
      gradient: [Color(0xFFDB2777)],
      blurb: "Regular withdrawals from your corpus",
    ),
    _CalculatorMenuItem(
      icon: Icons.payments,
      label: "EMI Calculator",
      page: LoanCalculatorPage(),
      gradient: [Color(0xFFEA580C)],
      blurb: "Loan EMI, interest and total cost",
    ),
    _CalculatorMenuItem(
      icon: Icons.show_chart,
      label: "CAGR Calculator",
      page: CagrCalculatorPage(),
      gradient: [Color(0xFF16A34A)],
      blurb: "Yearly growth rate between two values",
    ),
    _CalculatorMenuItem(
      icon: Icons.track_changes_rounded,
      label: "Reverse CAGR Calculator",
      page: ReverseCagrCalculatorPage(),
      gradient: [Color(0xFFCA8A04)],
      blurb: "Value needed for a target growth rate",
    ),

  ];

  @override
  void initState() {
    super.initState();

    _pageController = AnimationController(
      duration: const Duration(milliseconds: 600),
      vsync: this,
    );

    _slideAnimation = Tween<Offset>(
      begin: const Offset(0, 0.15),
      end: Offset.zero,
    ).animate(
      CurvedAnimation(parent: _pageController, curve: Curves.easeOutCubic),
    );

    _fadeAnimation = Tween<double>(begin: 0, end: 1).animate(
      CurvedAnimation(parent: _pageController, curve: Curves.easeIn),
    );

    _pageController.forward();
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return CustomScaffold(
      menu: "Financial Calculators",
      child: FadeTransition(
        opacity: _fadeAnimation,
        child: SlideTransition(
          position: _slideAnimation,
          child: ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: calculators.length,
            separatorBuilder: (_, __) => const SizedBox(height: 10),
            itemBuilder: (context, index) {
              final item = calculators[index];
              final accent = item.gradient.first;
              return InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: () {
                  HapticFeedback.selectionClick();
                  Navigator.push(context, MaterialPageRoute(builder: (_) => item.page));
                },
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: Row(
                    children: [
                      CircleAvatar(
                        radius: 22,
                        backgroundColor: accent.withValues(alpha: 0.12),
                        child: Icon(item.icon, color: accent, size: 22),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(item.label,
                                style: const TextStyle(
                                    fontSize: 15, fontWeight: FontWeight.w700, color: Color(0xFF0F172A))),
                            const SizedBox(height: 2),
                            Text(item.blurb,
                                style: const TextStyle(fontSize: 12.5, color: Color(0xFF64748B))),
                          ],
                        ),
                      ),
                      const Icon(Icons.chevron_right_rounded, color: Color(0xFF94A3B8)),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
      allowBackNavigation: true,
      displayActions: false,
      imageUrl: null,
    );
  }

}

// Model for cleaner data handling
class _CalculatorMenuItem {
  final IconData icon;
  final String label;
  final Widget page;
  final List<Color> gradient;
  final String blurb;

  _CalculatorMenuItem({
    required this.icon,
    required this.label,
    required this.blurb,
    required this.page,
    required this.gradient,
  });
}
