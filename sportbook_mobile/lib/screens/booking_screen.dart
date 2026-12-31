import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';
import '../models/sport_models.dart';
import '../services/api_client.dart';
import '../services/sportbook_api.dart';
import '../theme/app_theme.dart';

class BookingScreen extends StatefulWidget {
  final SportBookApi api;
  final SportFieldModel field;
  final FieldOptionModel option;
  final List<SportFieldModel> knownFields;
  final bool isLoggedIn;
  final VoidCallback onRequireLogin;
  final ValueChanged<BookingRecord> onBookingCreated;

  const BookingScreen({
    super.key,
    required this.api,
    required this.field,
    required this.option,
    required this.knownFields,
    required this.isLoggedIn,
    required this.onRequireLogin,
    required this.onBookingCreated,
  });

  @override
  State<BookingScreen> createState() => _BookingScreenState();
}

class _BookingScreenState extends State<BookingScreen> {
  int _selectedDateIndex = 0;
  int _selectedSubCourtIndex = 0;
  final Set<int> _selectedSlotIndices = {};
  String _paymentMethod = 'AtField'; // 'AtField' or 'MoMo'

  List<BookedSlotModel> _bookedSlots = [];
  bool _loadingSlots = true;
  bool _loadingAdvice = false;
  bool _submitting = false;
  String _weatherAdvice = 'Đang tải tư vấn thời tiết...';
  Timer? _adviceDebounce;

  late final List<DateTime> _dates = List.generate(
    7,
    (index) => DateTime.now().add(Duration(days: index)),
  );

  @override
  void initState() {
    super.initState();
    _loadSlotsAndAdvice();
  }

  @override
  void dispose() {
    _adviceDebounce?.cancel();
    super.dispose();
  }

  String _weekdayLabel(DateTime date) {
    const names = ['T2', 'T3', 'T4', 'T5', 'T6', 'T7', 'CN'];
    return names[date.weekday - 1];
  }

  String _formatDateDisplay(DateTime date) {
    final d = date.day.toString().padLeft(2, '0');
    final m = date.month.toString().padLeft(2, '0');
    return '$d/$m/${date.year}';
  }

  String _formatDateIso(DateTime date) {
    final d = date.day.toString().padLeft(2, '0');
    final m = date.month.toString().padLeft(2, '0');
    return '${date.year}-$m-$d';
  }

  SubCourtModel? get _currentSubCourt {
    if (widget.option.subCourts.isEmpty) return null;
    return widget.option.subCourts[_selectedSubCourtIndex];
  }

  Future<void> _loadSlotsAndAdvice() async {
    _adviceDebounce?.cancel();
    setState(() {
      _loadingSlots = true;
      _loadingAdvice = true;
      _selectedSlotIndices.clear();
    });

    final dateIso = _formatDateIso(_dates[_selectedDateIndex]);
    try {
      final slots = await widget.api.getAvailableSlots(
        fieldId: widget.field.id,
        dateIso: dateIso,
      );
      if (!mounted) return;
      setState(() {
        _bookedSlots = slots;
        _loadingSlots = false;
      });

      final availableSlotObjects = TimeSlotOption.standardSlots
          .where((s) => !_isSlotBooked(s) && !_isSlotInPast(s))
          .toList();
      final availableLabels =
          availableSlotObjects.map((s) => s.label).join(', ');
      final defaultStartTime = availableSlotObjects.isNotEmpty
          ? '${availableSlotObjects.first.startTime}:00'
          : '18:00:00';

      await _fetchWeatherAdvice(
        dateIso: dateIso,
        startTime: defaultStartTime,
        availableSlots: availableLabels,
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingSlots = false;
        _loadingAdvice = false;
        _weatherAdvice = 'Không thể tải lịch trống lúc này. Vui lòng thử lại.';
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString())),
      );
    }
  }

  void _scheduleAdviceRefresh() {
    _adviceDebounce?.cancel();
    _adviceDebounce = Timer(const Duration(milliseconds: 600), () {
      if (!mounted) return;
      final dateIso = _formatDateIso(_dates[_selectedDateIndex]);
      final availableSlotObjects = TimeSlotOption.standardSlots
          .where((s) => !_isSlotBooked(s) && !_isSlotInPast(s))
          .toList();
      final availableLabels =
          availableSlotObjects.map((s) => s.label).join(', ');

      String startTime;
      if (_selectedSlotIndices.isNotEmpty) {
        final sorted = _selectedSlotIndices.toList()..sort();
        startTime =
            '${TimeSlotOption.standardSlots[sorted.first].startTime}:00';
      } else if (availableSlotObjects.isNotEmpty) {
        startTime = '${availableSlotObjects.first.startTime}:00';
      } else {
        startTime = '18:00:00';
      }

      _fetchWeatherAdvice(
        dateIso: dateIso,
        startTime: startTime,
        availableSlots: availableLabels,
      );
    });
  }

  Future<void> _fetchWeatherAdvice({
    required String dateIso,
    required String startTime,
    required String availableSlots,
  }) async {
    if (mounted) {
      setState(() => _loadingAdvice = true);
    }

    String advice = '';
    try {
      advice = await widget.api.getWeatherAdvice(
        widget.field.address,
        sportType: widget.option.displayName,
        dateIso: dateIso,
        startTime: startTime,
        availableSlots: availableSlots,
      );
    } catch (_) {
      advice = '';
    }

    // Fallback to Open-Meteo real weather if Backend /api/AI/advice is unavailable
    if (advice.trim().isEmpty) {
      advice = await _fetchOpenMeteoFallbackAdvice(
        dateIso: dateIso,
        startTime: startTime,
      );
    }

    if (!mounted) return;
    setState(() {
      _loadingAdvice = false;
      _weatherAdvice = advice.trim().isNotEmpty
          ? advice.trim()
          : 'Thời tiết phù hợp để chơi thể thao. Hãy chọn khung giờ trống bên dưới.';
    });
  }

  Future<String> _fetchOpenMeteoFallbackAdvice({
    required String dateIso,
    required String startTime,
  }) async {
    try {
      final uri = Uri.parse(
        'https://api.open-meteo.com/v1/forecast'
        '?latitude=10.8231&longitude=106.6297'
        '&hourly=temperature_2m,precipitation_probability,relative_humidity_2m,wind_speed_10m'
        '&timezone=Asia%2FBangkok&forecast_days=14',
      );
      final response = await http.get(uri).timeout(const Duration(seconds: 8));
      if (response.statusCode != 200) return '';

      final root = jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
      final hourly = root['hourly'] as Map<String, dynamic>?;
      if (hourly == null) return '';

      final times = (hourly['time'] as List<dynamic>? ?? const []);
      final temps = (hourly['temperature_2m'] as List<dynamic>? ?? const []);
      final rains =
          (hourly['precipitation_probability'] as List<dynamic>? ?? const []);
      final humidities =
          (hourly['relative_humidity_2m'] as List<dynamic>? ?? const []);
      final winds = (hourly['wind_speed_10m'] as List<dynamic>? ?? const []);

      final hhmm = startTime.length >= 5 ? startTime.substring(0, 5) : startTime;
      final targetKey = '${dateIso}T$hhmm';

      int matchedIdx = -1;
      final goodHours = <String>[];
      for (int i = 0; i < times.length; i++) {
        final t = times[i].toString();
        if (t == targetKey) matchedIdx = i;
        if (t.startsWith(dateIso) && i < temps.length && i < rains.length) {
          final temp = (temps[i] as num).toDouble();
          final rain = (rains[i] as num).toDouble();
          final hourStr = t.length >= 16 ? t.substring(11, 16) : '';
          final hourInt = int.tryParse(hourStr.split(':').first) ?? -1;
          if (hourInt >= 6 && hourInt <= 21 && temp <= 32 && rain <= 40) {
            goodHours.add(hourStr);
          }
        }
      }

      if (matchedIdx < 0) return '';
      final temp = (temps[matchedIdx] as num).toDouble();
      final rain = (rains[matchedIdx] as num).toDouble();
      final humidity =
          matchedIdx < humidities.length ? (humidities[matchedIdx] as num).toDouble() : 0.0;
      final wind =
          matchedIdx < winds.length ? (winds[matchedIdx] as num).toDouble() : 0.0;

      final sport = widget.option.displayName;
      final evaluation = rain >= 60
          ? 'Khả năng mưa cao, nên cân nhắc sân có mái che hoặc đổi khung giờ khác.'
          : (temp > 33
              ? 'Trời khá nóng, nhớ bổ sung nước hoặc ưu tiên chơi chiều tối mát hơn.'
              : 'Thời tiết thuận lợi để chơi $sport!');
      final suggest = goodHours.isNotEmpty
          ? ' Giờ đẹp trong ngày: ${goodHours.take(4).join(', ')}.'
          : '';

      return 'Dự báo lúc $hhmm (${_formatDateDisplay(_dates[_selectedDateIndex])}): '
          '${temp.toStringAsFixed(1)}°C, mưa ${rain.toStringAsFixed(0)}%, '
          'ẩm ${humidity.toStringAsFixed(0)}%, gió ${wind.toStringAsFixed(1)} km/h. '
          '$evaluation$suggest';
    } catch (_) {
      return '';
    }
  }

  bool _isSlotBooked(TimeSlotOption slot) {
    final sc = _currentSubCourt;
    if (sc == null || !sc.isActive) return true;
    return _bookedSlots.any(
      (b) => b.subCourtId == sc.id && b.overlaps(slot.startMinutes, slot.endMinutes),
    );
  }

  bool _isSlotInPast(TimeSlotOption slot) {
    final selectedDate = _dates[_selectedDateIndex];
    final now = DateTime.now();
    final isToday = selectedDate.year == now.year &&
        selectedDate.month == now.month &&
        selectedDate.day == now.day;
    if (!isToday) return false;
    final nowMinutes = now.hour * 60 + now.minute;
    return slot.startMinutes <= nowMinutes;
  }

  int? _parseHhMmToMinutes(String? hhmm) {
    if (hhmm == null || !hhmm.contains(':')) return null;
    final parts = hhmm.split(':');
    if (parts.length < 2) return null;
    final h = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    if (h == null || m == null) return null;
    return h * 60 + m;
  }

  int get _estimatedPrice {
    final peakStart = _parseHhMmToMinutes(widget.option.peakStartTime);
    final peakEnd = _parseHhMmToMinutes(widget.option.peakEndTime);
    final peakPrice = widget.option.peakHourPrice;
    final normalPrice = widget.option.pricePerHour;

    int total = 0;
    for (final index in _selectedSlotIndices) {
      final slot = TimeSlotOption.standardSlots[index];
      for (int m = slot.startMinutes; m < slot.endMinutes; m += 30) {
        final isPeak = peakStart != null &&
            peakEnd != null &&
            peakPrice != null &&
            m >= peakStart &&
            m < peakEnd;
        final hourPrice = isPeak ? peakPrice : normalPrice;
        total += (hourPrice / 2).round();
      }
    }
    return total;
  }

  List<(String, String)> _buildContiguousRanges() {
    final sorted = _selectedSlotIndices.toList()..sort();
    if (sorted.isEmpty) return const [];
    final ranges = <(String, String)>[];
    String rangeStart = TimeSlotOption.standardSlots[sorted.first].startTime;
    String rangeEnd = TimeSlotOption.standardSlots[sorted.first].endTime;

    for (int i = 1; i < sorted.length; i++) {
      final slot = TimeSlotOption.standardSlots[sorted[i]];
      if (slot.startTime == rangeEnd) {
        rangeEnd = slot.endTime;
      } else {
        ranges.add((rangeStart, rangeEnd));
        rangeStart = slot.startTime;
        rangeEnd = slot.endTime;
      }
    }
    ranges.add((rangeStart, rangeEnd));
    return ranges;
  }

  Future<void> _confirmBooking() async {
    if (!widget.isLoggedIn) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Vui lòng đăng nhập để đặt sân.')),
      );
      widget.onRequireLogin();
      return;
    }

    final sc = _currentSubCourt;
    if (sc == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Sân này chưa có sân con hoạt động.')),
      );
      return;
    }

    if (_selectedSlotIndices.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Vui lòng chọn ít nhất 1 khung giờ trống!')),
      );
      return;
    }

    final ranges = _buildContiguousRanges();
    final dateIso = _formatDateIso(_dates[_selectedDateIndex]);

    setState(() => _submitting = true);

    try {
      BookingRecord? lastCreated;
      for (final (start, end) in ranges) {
        lastCreated = await widget.api.createBooking(
          subCourtId: sc.id,
          bookingDateIso: dateIso,
          startTime: '$start:00',
          endTime: '$end:00',
          paymentMethod: _paymentMethod,
          knownFields: widget.knownFields,
        );
        widget.onBookingCreated(lastCreated);
      }

      String? momoUrl;
      String? momoError;
      if (_paymentMethod == 'MoMo' && lastCreated != null) {
        try {
          momoUrl = await widget.api.createMomoPaymentUrl(lastCreated.id);
          if (momoUrl == null || momoUrl.isEmpty) {
            momoError = 'Không nhận được đường dẫn thanh toán MoMo từ máy chủ.';
          }
        } on ApiException catch (e) {
          momoError = e.message;
        } catch (_) {
          momoError = 'Không thể kết nối cổng thanh toán MoMo lúc này.';
        }
      }

      if (!mounted) return;
      setState(() => _submitting = false);

      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: const Row(
            children: [
              Icon(Icons.check_circle_rounded,
                  color: AppColors.primary, size: 28),
              SizedBox(width: 10),
              Expanded(child: Text('Đặt sân thành công!')),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (lastCreated != null)
                Text('Mã đặt sân: ${lastCreated.code}',
                    style: const TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              Text('Sân: ${widget.field.name}'),
              Text('Sân con: ${sc.name} (${widget.option.displayName})'),
              Text('Ngày: ${_formatDateDisplay(_dates[_selectedDateIndex])}'),
              Text(
                'Khung giờ: ${ranges.map((r) => '${r.$1} - ${r.$2}').join(', ')}',
              ),
              Text(
                'Thanh toán: ${_paymentMethod == 'MoMo' ? 'Ví MoMo' : 'Tiền mặt tại sân'}',
              ),
              if (momoError != null) ...[
                const SizedBox(height: 8),
                Text(
                  'Lưu ý MoMo: $momoError',
                  style: const TextStyle(fontSize: 12.5, color: AppColors.error),
                ),
              ],
              const Divider(height: 20),
              Text(
                'Tổng tiền: ${formatCurrency(lastCreated?.totalPrice ?? _estimatedPrice)}',
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: AppColors.primaryDark,
                ),
              ),
            ],
          ),
          actions: [
            if (momoUrl != null && momoUrl.isNotEmpty)
              OutlinedButton(
                onPressed: () async {
                  final uri = Uri.tryParse(momoUrl!);
                  if (uri == null) {
                    if (ctx.mounted) {
                      ScaffoldMessenger.of(ctx).showSnackBar(
                        const SnackBar(
                          content: Text('Đường dẫn thanh toán MoMo không hợp lệ.'),
                        ),
                      );
                    }
                    return;
                  }
                  try {
                    var opened = await launchUrl(
                      uri,
                      mode: LaunchMode.externalApplication,
                    );
                    if (!opened) {
                      opened = await launchUrl(
                        uri,
                        mode: LaunchMode.platformDefault,
                      );
                    }
                    if (!opened && ctx.mounted) {
                      ScaffoldMessenger.of(ctx).showSnackBar(
                        const SnackBar(
                          content: Text('Không thể mở trình duyệt thanh toán MoMo.'),
                        ),
                      );
                    }
                  } catch (_) {
                    if (ctx.mounted) {
                      ScaffoldMessenger.of(ctx).showSnackBar(
                        const SnackBar(
                          content: Text('Không thể mở trình duyệt thanh toán MoMo.'),
                        ),
                      );
                    }
                  }
                },
                child: const Text('Mở cổng MoMo'),
              ),
            ElevatedButton(
              onPressed: () {
                Navigator.of(ctx).pop();
                Navigator.of(context).popUntil((route) => route.isFirst);
              },
              child: const Text('Xem lịch đã đặt'),
            ),
          ],
        ),
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _submitting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: AppColors.error,
          content: Text(e.message),
        ),
      );
      _loadSlotsAndAdvice();
    }
  }

  @override
  Widget build(BuildContext context) {
    final subCourts = widget.option.subCourts;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Đặt lịch sân'),
        actions: [
          IconButton(
            onPressed: _loadingSlots ? null : _loadSlotsAndAdvice,
            icon: const Icon(Icons.refresh_rounded),
            tooltip: 'Tải lại lịch trống',
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 110),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Selected Field Summary
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.border),
              ),
              child: Row(
                children: [
                  Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(
                      color: AppColors.primarySoft,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(Icons.sports_soccer_rounded,
                        color: AppColors.primaryDark, size: 28),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.field.name,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: AppColors.secondary,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '${widget.option.displayName} • ${formatCurrency(widget.option.pricePerHour)}/giờ',
                          style: const TextStyle(
                            fontSize: 13,
                            color: AppColors.primaryDark,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),

            // Step 1: Date Picker
            const Text(
              '1. Chọn ngày chơi',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: AppColors.secondary,
              ),
            ),
            const SizedBox(height: 10),
            SizedBox(
              height: 76,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: _dates.length,
                separatorBuilder: (_, _) => const SizedBox(width: 10),
                itemBuilder: (context, index) {
                  final date = _dates[index];
                  final selected = index == _selectedDateIndex;
                  return GestureDetector(
                    onTap: () {
                      setState(() => _selectedDateIndex = index);
                      _loadSlotsAndAdvice();
                    },
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 160),
                      width: 64,
                      decoration: BoxDecoration(
                        color: selected ? AppColors.primary : AppColors.surface,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: selected ? AppColors.primary : AppColors.border,
                        ),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            index == 0 ? 'Hôm nay' : _weekdayLabel(date),
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color:
                                  selected ? Colors.white70 : AppColors.textMuted,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${date.day}/${date.month}',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              color:
                                  selected ? Colors.white : AppColors.secondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 20),

            // Step 2: Sub-court selector
            const Text(
              '2. Chọn sân con',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: AppColors.secondary,
              ),
            ),
            const SizedBox(height: 10),
            if (subCourts.isEmpty)
              const Text(
                'Không có sân con khả dụng.',
                style: TextStyle(color: AppColors.error),
              )
            else
              Wrap(
                spacing: 10,
                runSpacing: 8,
                children: List.generate(subCourts.length, (index) {
                  final sc = subCourts[index];
                  final isSelected = index == _selectedSubCourtIndex;
                  return ChoiceChip(
                    showCheckmark: false,
                    selected: isSelected,
                    onSelected: (_) {
                      setState(() {
                        _selectedSubCourtIndex = index;
                        _selectedSlotIndices.clear();
                      });
                      _scheduleAdviceRefresh();
                    },
                    label: Text(
                      sc.isActive ? sc.name : '${sc.name} (Bảo trì)',
                    ),
                    labelStyle: TextStyle(
                      color: isSelected ? Colors.white : AppColors.secondary,
                      fontWeight: FontWeight.w600,
                    ),
                    selectedColor: AppColors.primary,
                    backgroundColor: AppColors.surface,
                    side: BorderSide(
                      color: isSelected ? AppColors.primary : AppColors.border,
                    ),
                  );
                }),
              ),
            const SizedBox(height: 20),

            // AI Weather Suggestion Box
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFFF0FDF4),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: AppColors.primaryLight.withValues(alpha: 0.6),
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.wb_sunny_outlined,
                      color: AppColors.warning, size: 22),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Gợi ý từ hệ thống AI',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: AppColors.primaryDark,
                          ),
                        ),
                        const SizedBox(height: 3),
                        if (_loadingAdvice)
                          const Text(
                            'Đang phân tích thời tiết...',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontStyle: FontStyle.italic,
                              color: AppColors.textMuted,
                            ),
                          )
                        else
                          Text(
                            _weatherAdvice,
                            style: const TextStyle(
                                fontSize: 12.5, color: AppColors.text),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),

            // Step 3: Time slots grid
            const Text(
              '3. Chọn khung giờ (đồng bộ realtime với Web)',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: AppColors.secondary,
              ),
            ),
            const SizedBox(height: 8),
            const Row(
              children: [
                _LegendDot(
                    color: AppColors.surface,
                    border: AppColors.border,
                    label: 'Trống'),
                SizedBox(width: 14),
                _LegendDot(
                    color: AppColors.primary,
                    border: AppColors.primary,
                    label: 'Đang chọn'),
                SizedBox(width: 14),
                _LegendDot(
                    color: Color(0xFFE2E8F0),
                    border: Color(0xFFCBD5E1),
                    label: 'Đã đặt / Quá giờ'),
              ],
            ),
            const SizedBox(height: 12),
            if (_loadingSlots)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 28),
                child: Center(
                  child: CircularProgressIndicator(color: AppColors.primary),
                ),
              )
            else
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: TimeSlotOption.standardSlots.length,
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 3,
                  mainAxisSpacing: 10,
                  crossAxisSpacing: 10,
                  childAspectRatio: 2.25,
                ),
                itemBuilder: (context, index) {
                  final slot = TimeSlotOption.standardSlots[index];
                  final booked = _isSlotBooked(slot);
                  final isPast = _isSlotInPast(slot);
                  final unavailable = booked || isPast;
                  final isSelected = _selectedSlotIndices.contains(index);

                  Color bg = AppColors.surface;
                  Color border = AppColors.border;
                  Color textColor = AppColors.secondary;

                  if (unavailable) {
                    bg = const Color(0xFFE2E8F0);
                    border = const Color(0xFFCBD5E1);
                    textColor = AppColors.textMuted;
                  } else if (isSelected) {
                    bg = AppColors.primary;
                    border = AppColors.primaryDark;
                    textColor = Colors.white;
                  }

                  return GestureDetector(
                    onTap: unavailable
                        ? null
                        : () {
                            setState(() {
                              if (isSelected) {
                                _selectedSlotIndices.remove(index);
                              } else {
                                _selectedSlotIndices.add(index);
                              }
                            });
                            _scheduleAdviceRefresh();
                          },
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 140),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: bg,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                            color: border, width: isSelected ? 1.6 : 1),
                      ),
                      child: Text(
                        slot.label,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: textColor,
                          decoration:
                              unavailable ? TextDecoration.lineThrough : null,
                        ),
                      ),
                    ),
                  );
                },
              ),
            const SizedBox(height: 22),

            // Step 4: Payment Method
            const Text(
              '4. Phương thức thanh toán',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: AppColors.secondary,
              ),
            ),
            const SizedBox(height: 10),
            _PaymentTile(
              title: 'Tiền mặt tại sân',
              subtitle: 'Thanh toán trực tiếp khi đến nhận sân',
              icon: Icons.payments_outlined,
              iconColor: AppColors.primaryDark,
              selected: _paymentMethod == 'AtField',
              onTap: () => setState(() => _paymentMethod = 'AtField'),
            ),
            const SizedBox(height: 10),
            _PaymentTile(
              title: 'Ví MoMo',
              subtitle: 'Tạo liên kết thanh toán qua cổng MoMo Test',
              icon: Icons.account_balance_wallet_rounded,
              iconColor: const Color(0xFFA50064),
              selected: _paymentMethod == 'MoMo',
              onTap: () => setState(() => _paymentMethod = 'MoMo'),
            ),
          ],
        ),
      ),
      bottomNavigationBar: Container(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 18),
        decoration: BoxDecoration(
          color: AppColors.surface,
          border: const Border(top: BorderSide(color: AppColors.border)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.06),
              blurRadius: 12,
              offset: const Offset(0, -4),
            ),
          ],
        ),
        child: SafeArea(
          top: false,
          child: Row(
            children: [
              Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Tạm tính (${_selectedSlotIndices.length} giờ)',
                    style: const TextStyle(
                        fontSize: 12, color: AppColors.textMuted),
                  ),
                  Text(
                    formatCurrency(_estimatedPrice),
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      color: AppColors.primaryDark,
                    ),
                  ),
                ],
              ),
              const Spacer(),
              ElevatedButton(
                onPressed: _submitting ? null : _confirmBooking,
                style: ElevatedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 24, vertical: 14),
                ),
                child: _submitting
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Text('Xác nhận đặt sân'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LegendDot extends StatelessWidget {
  final Color color;
  final Color border;
  final String label;

  const _LegendDot({
    required this.color,
    required this.border,
    required this.label,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 14,
          height: 14,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(4),
            border: Border.all(color: border),
          ),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
        ),
      ],
    );
  }
}

class _PaymentTile extends StatelessWidget {
  final String title;
  final String subtitle;
  final IconData icon;
  final Color iconColor;
  final bool selected;
  final VoidCallback onTap;

  const _PaymentTile({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.iconColor,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: selected ? AppColors.primarySoft : AppColors.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? AppColors.primary : AppColors.border,
            width: selected ? 1.8 : 1,
          ),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: iconColor.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, color: iconColor, size: 22),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: AppColors.secondary,
                    ),
                  ),
                  Text(
                    subtitle,
                    style: const TextStyle(
                        fontSize: 12.5, color: AppColors.textMuted),
                  ),
                ],
              ),
            ),
            Icon(
              selected
                  ? Icons.check_circle_rounded
                  : Icons.radio_button_unchecked_rounded,
              color: selected ? AppColors.primaryDark : AppColors.textMuted,
            ),
          ],
        ),
      ),
    );
  }
}
