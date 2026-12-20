import 'dart:convert';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../main.dart';
import '../../service/ApiService.dart';
import '../../service/AppConfigService.dart';
import '../../theme/theme.dart';
import '../../service/RazorPayService.dart';
import '../../widgets/PipVideoPlayerScreen.dart';
import '../../widgets/SebiComplianceFooter.dart';
import 'academy/WorkshopPage.dart';

class AcademyPage extends StatefulWidget {
  const AcademyPage({super.key});

  @override
  State<AcademyPage> createState() => _AcademyPageState();
}

class _AcademyPageState extends State<AcademyPage>
    with SingleTickerProviderStateMixin, RouteAware {
  late AnimationController _controller;
  late Animation<Offset> _pageAnimation;
  late Animation<double> _fadeAnimation;



  final FlutterSecureStorage secureStorage = const FlutterSecureStorage();

  bool isLoading = false;
  List<dynamic> _courses = [];
  List<dynamic> _branches = [];
  Map<String, String> _branchIdNameMap = {};


  late ScrollController _branchScrollController;
  late RazorpayService razorpayService;

  // Course Transactions
  final ScrollController _transactionScrollController = ScrollController();

  List<dynamic> _transactions = [];
  int _txLimit = 10;
  int _txOffset = 0;
  bool _txLoading = false;
  bool _txHasMore = true;


  @override
  void initState() {
    _loadCourseTransactions();

    _transactionScrollController.addListener(() {
      if (_transactionScrollController.position.pixels >=
          _transactionScrollController.position.maxScrollExtent - 200 &&
          !_txLoading &&
          _txHasMore) {
        _loadCourseTransactions();
      }
    });

    super.initState();

    _controller = AnimationController(
      duration: const Duration(milliseconds: 800),
      vsync: this,
    );

    _pageAnimation = Tween<Offset>(
      begin: const Offset(0, 0.05),
      end: Offset.zero,
    ).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeOutExpo),
    );

    _fadeAnimation = CurvedAnimation(parent: _controller, curve: Curves.easeOut);

    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      _controller.forward();
    });

    _branchScrollController = ScrollController();

    razorpayService = RazorpayService(onResult: (success) {
      if (!mounted) return;
      setState(() {});
    });

    getCourses();
    getBranches();
  }

  Future<void> _loadCourseTransactions() async {
    if (_txLoading || !_txHasMore) return;

    safeSetState(() => _txLoading = true);

    try {
      final res = await ApiService()
          .getCourseTransactions(_txLimit, _txOffset);

      if (res.statusCode == 200) {
        final List data = jsonDecode(res.body)['data'];

        if (data.isEmpty) {
          _txHasMore = false;
        } else {
          _transactions.addAll(data);

          // stop loader if returned items are less than limit
          if (data.length < _txLimit) {
            _txHasMore = false;
          } else {
            _txOffset += _txLimit;
          }
        }

      }
    } catch (e) {
      debugPrint("Transaction load error: $e");
    }

    safeSetState(() => _txLoading = false);
  }


  @override
  void dispose() {
    routeObserver.unsubscribe(this);
    _controller.dispose();
    _branchScrollController.dispose();
    if (!razorpayService.isProcessing) razorpayService.dispose();
    _transactionScrollController.dispose();
    super.dispose();
  }

  /// Safe setState helper
  void safeSetState(VoidCallback fn) {
    if (!mounted) return;
    setState(fn);
  }

  Future<void> getCourses() async {
    try {
      await ApiService().getCachedCourses(
        onData: (data, {required fromCache}) {
          if (!mounted) return;
          safeSetState(() => _courses = data is List ? data : []);
        },
      );
    } catch (e) {
      debugPrint("Error getCourses: $e");
    }
  }

  Future<void> getBranches() async {
    try {
      safeSetState(() => isLoading = true);
      await ApiService().getCachedBranches(
        onData: (data, {required fromCache}) {
          if (!mounted) return;
          final list = data is List ? data : [];
          safeSetState(() {
            _branches = list;
            _branchIdNameMap = {
              for (var b in list) b['id']: b['name']
            };
          });
        },
      );
    } catch (e) {
      debugPrint("Error getBranches: $e");
    }
    safeSetState(() => isLoading = false);
  }

  String _getBranchName(String? branchId) {
    if (branchId == null) return "Unknown Branch";
    return _branchIdNameMap[branchId] ?? "Unknown Branch";
  }

  String _formatDate(String? iso) {
    if (iso == null) return '';
    try {
      final dt = DateTime.parse(iso).toLocal();

      const months = [
        'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
        'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
      ];

      return "${dt.day.toString().padLeft(2, '0')} "
          "${months[dt.month - 1]} "
          "${dt.year}";
    } catch (_) {
      return iso;
    }
  }


  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        child: FadeTransition(
          opacity: _fadeAnimation,
          child: SlideTransition(
            position: _pageAnimation,
            child: isLoading
                ? const SizedBox.shrink() // Empty screen while loading
                : _buildScrollableContent(context),
          ),
        ),
      ),
    );
  }



  Widget _buildScrollableContent(BuildContext context) {
    return SingleChildScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [

          _freeWorkshopInfoCard(context),

          const SizedBox(height: 18),
          _pipExplainerVideosSection(context),
          const SizedBox(height: 18),


          if (_courses.isNotEmpty)
              Column(
                children: _courses
                    .map((course) => RepaintBoundary(child: _courseCard(context, course)))
                    .toList(),
              ),

          if (_transactions.isNotEmpty) ...[
            const SizedBox(height: 10),
            const Text(
              "Course Transactions",
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 14),

            ListView.builder(
              controller: _transactionScrollController,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: _transactions.length + (_txHasMore ? 1 : 0),
              itemBuilder: (context, index) {
                if (index == _transactions.length) {
                  return const Padding(
                    padding: EdgeInsets.all(16),
                    child: Center(child: CircularProgressIndicator()),
                  );
                }

                final tx = _transactions[index];
                final branchId = tx['branch']?['id'];

                return Container(
                  margin: const EdgeInsets.only(bottom: 14),
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(18),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withOpacity(0.05),
                        blurRadius: 10,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [

                      // Branch Name
                      Text(
                        _getBranchName(branchId),
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                        ),
                      ),

                      const SizedBox(height: 6),

                      Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                      color: statusColor(tx['status'] ?? '').withOpacity(0.12),
                      borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                      formatStatus(tx['status'] ?? ''),
                      style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: statusColor(tx['status'] ?? ''),
                      ),
                      ),
                ),


                const SizedBox(height: 10),

                      // Order ID
                      Text(
                        "Order ID: ${tx['orderId']}",
                        style: const TextStyle(fontSize: 13, color: Colors.black87),
                      ),

                      const SizedBox(height: 4),
                      // Footer Row
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            _formatDate(tx['dateCreated']),
                            style: const TextStyle(fontSize: 12, color: Colors.grey),
                          ),
                        ],
                      ),
                    ],
                  ),
                );
              },
            ),

          ],


          Text(
              "Our Branches (${_branches.length})",
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 16),
            if (_branches.isNotEmpty)
              SizedBox(
                height: 400,
                child: ListView.builder(
                  controller: _branchScrollController,
                  scrollDirection: Axis.horizontal,
                  physics: const BouncingScrollPhysics(),
                  itemCount: _branches.length,
                  padding: const EdgeInsets.only(right: 20),
                  itemBuilder: (ctx, i) {
                    final branch = _branches[i];
                    return Container(
                      width: MediaQuery.of(context).size.width * 0.75,
                      margin: const EdgeInsets.only(right: 10),
                      child: RepaintBoundary(child: _branchCard(context, branch)),
                    );
                  },
                ),
              )
            else
              const Center(
                child: Padding(
                  padding: EdgeInsets.all(30),
                  child: Text("No branches available"),
                ),
              ),
            const SizedBox(height: 18),
            const SebiComplianceFooter(padding: EdgeInsets.zero),
            const SizedBox(height: 30),

        ],
      ),
    );
  }

  Widget _pipExplainerVideosSection(BuildContext context) {
    return ValueListenableBuilder<String>(
      valueListenable: AppConfigService.instance.languageNotifier,
      builder: (context, lang, _) {
        final isKn = lang == 'kn';
        final remote = AppConfigService.instance.config;
        final latestBriefing = AppConfigService.instance.latestBriefingNotifier.value;
        final courseVideoUrl = remote.featuredCourseVideoUrl ??
            'https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/ForBiggerBlazes.mp4';
        final chartVideoUrl = latestBriefing?.videoUrl ??
            remote.chartOfTheDayVideoUrl ??
            'https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/ForBiggerEscapes.mp4';

        return Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: const Color(0xFF0F172A),
            borderRadius: BorderRadius.circular(18),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.12),
                blurRadius: 12,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.picture_in_picture_alt_rounded,
                    color: Color(0xFF34D399),
                    size: 18,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      isKn
                          ? 'ಮನೋಜ್ ಅವರ PiP ವೀಡಿಯೊ ಪಾಠಗಳು'
                          : 'Watch Manoj’s Video Explainers (PiP)',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                isKn
                    ? 'ಬ್ರೋಕರ್ ಆ್ಯಪ್ ಮೇಲೆ ವೀಡಿಯೊ ತೇಲಿಸಿ ವೀಕ್ಷಿಸಿ'
                    : 'Float course lessons & daily chart explainers over your broker app.',
                style: const TextStyle(color: Colors.white70, fontSize: 12),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: _pipExplainerTile(
                      context,
                      icon: Icons.school_rounded,
                      title: isKn ? 'ಹಣಕಾಸು ಯೋಜನೆ ಕೋರ್ಸ್' : 'Financial Planning',
                      subtitle: isKn ? 'ಪರಿಚಯ ಪಾಠ • PiP' : 'Course Preview • PiP',
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => PipVideoPlayerScreen(
                            title: 'Financial Planning Course — Manoj Kumar',
                            titleKn: 'ಹಣಕಾಸು ಯೋಜನೆ ಕೋರ್ಸ್ — ಮನೋಜ್ ಕುಮಾರ್',
                            subtitle:
                                'Step-by-step asset allocation, goal planning, and long-term compounding.',
                            subtitleKn:
                                'ಆಸ್ತಿ ಹಂಚಿಕೆ, ಗುರಿ ಯೋಜನೆ ಮತ್ತು ದೀರ್ಘಾವಧಿಯ ಸಂಪತ್ತು ನಿರ್ಮಾಣ.',
                            videoUrl: courseVideoUrl,
                            categoryLabel: 'FINANCIAL PLANNING • PiP',
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _pipExplainerTile(
                      context,
                      icon: Icons.candlestick_chart_rounded,
                      title: isKn ? '2-ನಿಮಿಷದ ಚಾರ್ಟ್' : '2-Min Chart of Day',
                      subtitle: isKn ? 'ಇಂದಿನ ವಿಶ್ಲೇಷಣೆ • PiP' : 'Daily Explainer • PiP',
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => PipVideoPlayerScreen(
                            title: '2-Min Chart of the Day',
                            titleKn: 'ಇಂದಿನ 2-ನಿಮಿಷದ ಚಾರ್ಟ್ ವಿಶ್ಲೇಷಣೆ',
                            subtitle:
                                'Quick technical & price-action breakdown you can float while reviewing charts.',
                            subtitleKn:
                                'ಚಾರ್ಟ್ ಪರಿಶೀಲಿಸುವಾಗ PiP ನಲ್ಲಿ ವೀಕ್ಷಿಸಬಹುದಾದ ತ್ವರಿತ ವಿಶ್ಲೇಷಣೆ.',
                            videoUrl: chartVideoUrl,
                            categoryLabel: 'CHART OF THE DAY • PiP',
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _pipExplainerTile(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, color: const Color(0xFF34D399), size: 20),
                const Spacer(),
                const Icon(Icons.play_circle_fill_rounded, color: Colors.white, size: 22),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white60, fontSize: 10.5),
            ),
          ],
        ),
      ),
    );
  }

  String formatStatus(String status) {
    return status.replaceAll('_', '-');
  }

  Color statusColor(String status) {
    switch (status) {
      case 'YET_TO_START':
        return Colors.orange;
      case 'ON_GOING':
        return Colors.blue;
      case 'COMPLETED':
        return Colors.green;
      default:
        return Colors.grey;
    }
  }


  Widget _freeWorkshopInfoCard(BuildContext context) {
    return Container(
      margin: EdgeInsets.zero,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.08),
            blurRadius: 12,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        children: [
          // Banner image — crop bottom to hide baked-in fee/register text
          ClipRRect(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
            child: AspectRatio(
              aspectRatio: 16 / 9,
              child: Image.asset(
                "assets/images/tidi_workshop.png",
                width: double.infinity,
                fit: BoxFit.cover,
                alignment: Alignment.topCenter,
              ),
            ),
          ),
          // View & Register Now button — outside the image
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 15, 16, 15),
            child: SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: _openWorkshopRegisterSheet,
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF43A047),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  elevation: 0,
                ),
                child: const Text(
                  "VIEW & REGISTER NOW",
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.5,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }




  Widget _courseCard(BuildContext context, dynamic c) {
    final bool isGoldCourse =
        (c['name'] ?? '').toString().toLowerCase() == 'gold';

    final staticData = isGoldCourse ? _goldCourseStaticData : {};

    final List<String> highlights =
    List<String>.from(staticData['highlights'] ?? []);

    return Container(
      padding: const EdgeInsets.all(16),
      margin: const EdgeInsets.only(bottom: 20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        color: Colors.white,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.08),
            blurRadius: 12,
            offset: const Offset(0, 6),
          )
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          /// Title + Level Badge
          Row(
            children: [
              Expanded(
                child: Text(
                  "${c['name']} Course",
                  style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
                ),
              ),
              if (isGoldCourse)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: lightColorScheme.primary.withOpacity(0.12),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    staticData['level'],
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: lightColorScheme.primary,
                    ),
                  ),
                ),
            ],
          ),

          if (isGoldCourse) ...[
            const SizedBox(height: 4),
            Text(
              staticData['duration'],
              style: TextStyle(fontSize: 13, color: Colors.grey.shade700),
            ),
          ],

          const SizedBox(height: 12),

          /// Price
          Row(
            children: [
              Text(
                "₹${c['actualPrice']}",
                style: const TextStyle(
                  fontSize: 15,
                  color: Colors.black87,
                  decoration: TextDecoration.lineThrough,
                ),
              ),
              const SizedBox(width: 10),
              Text(
                "₹${c['price']}",
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                  color: lightColorScheme.primary,
                ),
              ),
            ],
          ),

          const SizedBox(height: 4),
          Text(
            "Booking: ₹${c['bookingPrice']}",
            style: const TextStyle(fontSize: 14, color: Colors.black87),
          ),

          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: () {
              final videoUrl = (c['videoUrl'] ??
                      c['previewVideoUrl'] ??
                      AppConfigService.instance.config.featuredCourseVideoUrl ??
                      'https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/ForBiggerBlazes.mp4')
                  .toString();
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => PipVideoPlayerScreen(
                    title: "${c['name'] ?? 'TIDI'} Course Preview",
                    subtitle: "Watch in Picture-in-Picture over your broker app.",
                    videoUrl: videoUrl,
                    categoryLabel: 'COURSE PREVIEW • PiP',
                  ),
                ),
              );
            },
            icon: const Icon(Icons.picture_in_picture_alt_rounded, size: 16),
            label: const Text('Watch Preview (PiP)'),
            style: OutlinedButton.styleFrom(
              foregroundColor: const Color(0xFF0F172A),
              side: const BorderSide(color: Color(0xFFCBD5E1)),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),

          if (isGoldCourse) ...[
            const SizedBox(height: 14),

            /// Highlights
            ...highlights.map(
                  (e) => Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.check_circle,
                        size: 18, color: Colors.green),
                    const SizedBox(width: 8),
                    Expanded(child: Text(e, style: const TextStyle(fontSize: 14))),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 10),

            /// Free Access Banner
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: Colors.green.withOpacity(0.12),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                children: [
                  const Icon(Icons.card_giftcard,
                      size: 18, color: Colors.green),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      "Free access worth ₹${staticData['freeWorth']}",
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: Colors.green,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],

          const SizedBox(height: 16),

          /// CTA
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: () => _onBookCourse(context, c),
              style: ElevatedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                backgroundColor: lightColorScheme.primary,
              ),
              child: const Text(
                "Book Now",
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: Colors.white,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Map<String, dynamic> _goldCourseStaticData = {
    "level": "Level 1",
    "duration": "2 Days Workshop • 20 Days Practicals",
    "freeWorth": 6000,
    "highlights": [
      "World class hedging secrets revealed",
      "Fundamentals, Technical & Hedging strategies",
      "Karnataka’s highest purchased course",
      "Best value for money",
      "Online & Offline classes available",
    ],
  };


  DateTime _getNextSunday() {
    DateTime d = DateTime.now();
    while (d.weekday != DateTime.sunday) {
      d = d.add(const Duration(days: 1));
    }
    return DateTime(d.year, d.month, d.day);
  }

  void _openWorkshopRegisterSheet() {
    DateTime tempDate = _getNextSunday();
    String? selectedBranchId;
    bool isRegistering = false;

    showDialog(
      context: context,
      barrierDismissible: true,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDialog) {
            return Dialog(
              backgroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(24),
              ),
              insetPadding: const EdgeInsets.symmetric(horizontal: 20),
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      "Register for Workshop",
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      "Fee: ₹10 Only",
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: Colors.orange.shade800,
                      ),
                    ),
                    const SizedBox(height: 20),

                    // Date picker
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.white,
                        foregroundColor: Colors.black,
                        elevation: 0,
                        side: const BorderSide(color: Colors.grey),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      icon: const Icon(Icons.calendar_month),
                      label: Text(
                        "Date: ${tempDate.toString().substring(0, 10)}",
                      ),
                      onPressed: isRegistering
                          ? null
                          : () async {
                              final picked = await showDatePicker(
                                context: ctx,
                                initialDate: tempDate,
                                firstDate: tempDate,
                                lastDate: tempDate.add(const Duration(days: 90)),
                                selectableDayPredicate: (d) =>
                                    d.weekday == DateTime.sunday,
                                builder: (context, child) {
                                  return Theme(
                                    data: Theme.of(context).copyWith(
                                      colorScheme: const ColorScheme.light(
                                        surface: Colors.white,
                                        primary: Colors.black,
                                        onPrimary: Colors.white,
                                        onSurface: Colors.black,
                                      ),
                                      dialogBackgroundColor: Colors.white,
                                    ),
                                    child: child!,
                                  );
                                },
                              );
                              if (picked != null) {
                                setDialog(() => tempDate = picked);
                              }
                            },
                    ),

                    const SizedBox(height: 16),

                    // Branch dropdown
                    DropdownButtonFormField<String>(
                      hint: const Text("Select Branch"),
                      value: selectedBranchId,
                      dropdownColor: Colors.white,
                      items: _branches.map<DropdownMenuItem<String>>((b) {
                        return DropdownMenuItem<String>(
                          value: b['id'].toString(),
                          child: Text(
                            b['name'].toString(),
                            style: const TextStyle(color: Colors.black),
                          ),
                        );
                      }).toList(),
                      onChanged: isRegistering
                          ? null
                          : (String? v) {
                              setDialog(() => selectedBranchId = v);
                            },
                      decoration: InputDecoration(
                        filled: true,
                        fillColor: Colors.white,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: const BorderSide(color: Colors.grey),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: const BorderSide(color: Colors.black),
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 14,
                        ),
                      ),
                    ),

                    const SizedBox(height: 24),

                    // Confirm & Pay button
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton(
                        onPressed: (selectedBranchId == null || isRegistering)
                            ? null
                            : () async {
                                setDialog(() => isRegistering = true);
                                final date =
                                    tempDate.toIso8601String().substring(0, 10);
                                final opened =
                                    await razorpayService.openWorkshopCheckout(
                                        date, selectedBranchId!);
                                // Always reset — Razorpay handles payment
                                // asynchronously. On success, navigateToSuccess
                                // removes all routes including this dialog.
                                setDialog(() => isRegistering = false);
                              },
                        style: ElevatedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                          disabledBackgroundColor: Colors.grey.shade300,
                          disabledForegroundColor: Colors.grey.shade500,
                        ),
                        child: isRegistering
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2, color: Colors.white),
                              )
                            : const Text("Confirm & Pay ₹10"),
                      ),
                    ),

                    const SizedBox(height: 8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.lock_outline, size: 14,
                            color: Colors.grey.shade500),
                        const SizedBox(width: 4),
                        Text('Secured by Razorpay',
                            style: TextStyle(
                                fontSize: 12, color: Colors.grey.shade500)),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _onBookCourse(BuildContext context, dynamic course) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return BranchSelectionBottomSheet(
          branches: _branches,
          course: course,
          onSelected: (branchId) {
            return razorpayService.openCourseCheckout(course['id'], branchId);
          },
        );
      },
    );
  }

  Widget _branchCard(BuildContext context, dynamic b) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        color: Colors.white.withOpacity(0.6),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.06),
            blurRadius: 14,
            offset: const Offset(0, 6),
          )
        ],
        border: Border.all(color: Colors.white.withOpacity(0.4), width: 1),
      ),
      child: SingleChildScrollView(
        physics: const BouncingScrollPhysics(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _branchHeader(b),
            const SizedBox(height: 12),
            ..._branchPhones(b),
            const SizedBox(height: 10),
            _branchAddress(b),
            const SizedBox(height: 14),
            _branchImage(b),
          ],
        ),
      ),
    );
  }

  Widget _branchHeader(dynamic b) => Row(
    mainAxisAlignment: MainAxisAlignment.spaceBetween,
    children: [
      Expanded(
        child: Text(
          b['name'],
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
          overflow: TextOverflow.ellipsis,
        ),
      ),
      InkWell(
        onTap: () => _openMap(b['mapLink']),
        borderRadius: BorderRadius.circular(50),
        child: Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: lightColorScheme.primary.withOpacity(0.15),
            borderRadius: BorderRadius.circular(50),
          ),
          child: const Icon(Icons.location_on, color: Colors.red, size: 22),
        ),
      ),
    ],
  );

  List<Widget> _branchPhones(dynamic b) =>
      (b['phoneNumbers'] as List<dynamic>)
          .map((p) => _phoneNumberTile(p.toString()))
          .toList();

  Widget _branchAddress(dynamic b) => Text(
    b['address'],
    style: const TextStyle(fontSize: 14, height: 1.4, color: Colors.black87),
  );

  Widget _branchImage(dynamic b) => ClipRRect(
    borderRadius: BorderRadius.circular(14),
    child: AspectRatio(
      aspectRatio: 1,
      child: Image.asset(
        _branchImagePath(b['name']),
        fit: BoxFit.cover,
      ),
    ),
  );

  String _branchImagePath(String name) {
    return "assets/images/branch/${name}.png";
  }



  Widget _phoneNumberTile(String p) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      child: InkWell(
        onTap: () => _callNumber(p),
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
          decoration: BoxDecoration(
            color: lightColorScheme.primary.withOpacity(0.12),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            children: [
              Icon(Icons.phone_rounded, color: Colors.blueAccent, size: 18),
              const SizedBox(width: 10),
              Expanded(
                child: Text(p,
                    style: TextStyle(fontWeight: FontWeight.w600, color: lightColorScheme.primary),
                    overflow: TextOverflow.ellipsis),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _callNumber(String number) async {
    final url = "tel:$number";
    try {
      await launchUrl(Uri.parse(url));
    } catch (e) {
      debugPrint("Call error: $e");
    }
  }

  void _openMap(String link) async {
    try {
      await launchUrl(Uri.parse(link), mode: LaunchMode.externalApplication);
    } catch (e) {
      debugPrint("Map error: $e");
    }
  }
}

// ------------------------- BOTTOM SHEET -------------------------

class BranchSelectionBottomSheet extends StatefulWidget {
  final List<dynamic> branches;
  final dynamic course;
  final Future<bool> Function(String branchId) onSelected;

  const BranchSelectionBottomSheet({
    super.key,
    required this.branches,
    required this.course,
    required this.onSelected,
  });

  @override
  State<BranchSelectionBottomSheet> createState() =>
      _BranchSelectionBottomSheetState();
}

class _BranchSelectionBottomSheetState
    extends State<BranchSelectionBottomSheet> {
  bool _loading = false;
  String? _selectedBranchId;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
        child: Container(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 30),
          color: Colors.white,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 55,
                height: 5,
                margin: const EdgeInsets.only(bottom: 18),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(20),
                ),
              ),
              Text(
                "Select Branch for ${widget.course['name']} Course",
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: lightColorScheme.primary,
                ),
              ),
              const SizedBox(height: 20),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: widget.branches.map((b) {
                      final isSelected = _selectedBranchId == b['id'];
                      return GestureDetector(
                        onTap: _loading
                            ? null
                            : () async {
                                setState(() {
                                  _loading = true;
                                  _selectedBranchId = b['id'];
                                });

                                final opened = await widget.onSelected(b['id']);

                                // Always reset — Razorpay handles payment
                                // asynchronously. On success, navigateToSuccess
                                // removes all routes including this sheet.
                                if (mounted) {
                                  setState(() {
                                    _loading = false;
                                    _selectedBranchId = null;
                                  });
                                }
                              },
                        child: Container(
                          margin: const EdgeInsets.only(bottom: 16),
                          padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 20),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(color: lightColorScheme.primary, width: 1.5),
                            color: Colors.white.withOpacity(0.15),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(b['name'], style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
                              if (_loading && isSelected)
                                const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(strokeWidth: 2),
                                )
                              else
                                const Icon(Icons.arrow_forward_ios, size: 16),
                            ],
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
