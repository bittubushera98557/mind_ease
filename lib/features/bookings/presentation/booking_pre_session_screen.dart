import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/router/route_names.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/circular_back_button.dart';
import '../data/models/appointment_model.dart';
import 'providers/bookings_provider.dart';
import 'widgets/cancel_session_bottom_sheet.dart';

/// 5.07 Appointment Detail / Pre-Session Screen
class BookingPreSessionScreen extends ConsumerStatefulWidget {
  final AppointmentModel? appointment;

  const BookingPreSessionScreen({
    Key? key,
    this.appointment,
  }) : super(key: key);

  @override
  ConsumerState<BookingPreSessionScreen> createState() =>
      _BookingPreSessionScreenState();
}

class _BookingPreSessionScreenState
    extends ConsumerState<BookingPreSessionScreen> {
  bool _isGeneratingToken = false;
  bool _isSendingReceipt = false;
  Timer? _updateTimer;

  Future<void> _handleSendReceipt(AppointmentModel appt) async {
    setState(() {
      _isSendingReceipt = true;
    });

    try {
      final bookingId = appt.id;
      final receiptResp = await ref
          .read(bookingsRepositoryProvider)
          .sendReceiptToEmail(bookingId, timezone: 'Australia/Sydney');

      if (mounted) {
        if (receiptResp != null && receiptResp.sent) {
          final msg = receiptResp.to.isNotEmpty
              ? 'Receipt sent to ${receiptResp.to} successfully!'
              : 'Receipt sent to your email successfully!';
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(msg),
              backgroundColor: AppColors.primary,
              duration: const Duration(seconds: 4),
            ),
          );
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Failed to send receipt to email.'),
              backgroundColor: AppColors.alertErrorText,
              duration: Duration(seconds: 4),
            ),
          );
        }
      }
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(e.message),
            backgroundColor: AppColors.alertErrorText,
            duration: const Duration(seconds: 4),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
                'Failed to send receipt: ${e.toString().replaceAll('Exception: ', '')}'),
            backgroundColor: AppColors.alertErrorText,
            duration: const Duration(seconds: 4),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isSendingReceipt = false;
        });
      }
    }
  }

  @override
  void initState() {
    super.initState();
    _updateTimer = Timer.periodic(const Duration(seconds: 30), (timer) {
      if (mounted) {
        setState(() {});
      }
    });
  }

  @override
  void dispose() {
    _updateTimer?.cancel();
    super.dispose();
  }

  String _getDynamicRemainingText(AppointmentModel appt) {
    DateTime? targetDt = appt.scheduledAt ??
        _parseAppointmentDateTime(appt.dateString, appt.timeString);

    if (targetDt == null) {
      return 'Starts in 8 min';
    }

    final now = DateTime.now();
    final difference = targetDt.difference(now);

    if (difference.inSeconds <= 0) {
      final durationMins = _parseDurationMinutes(appt.duration);
      if (now.difference(targetDt).inMinutes < durationMins) {
        return 'Starts now';
      }
      return 'Session ended';
    }

    if (difference.inDays > 0) {
      return 'Starts in ${difference.inDays} ${difference.inDays == 1 ? 'day' : 'days'}';
    } else if (difference.inHours > 0) {
      return 'Starts in ${difference.inHours} ${difference.inHours == 1 ? 'hr' : 'hrs'}';
    } else if (difference.inMinutes > 0) {
      return 'Starts in ${difference.inMinutes} min';
    } else {
      return 'Starts in < 1 min';
    }
  }

  int _parseDurationMinutes(String durationStr) {
    final RegExp numRegex = RegExp(r'(\d+)');
    final match = numRegex.firstMatch(durationStr);
    if (match != null) {
      return int.tryParse(match.group(1)!) ?? 30;
    }
    return 30;
  }

  DateTime? _parseAppointmentDateTime(String dateStr, String timeStr) {
    try {
      final now = DateTime.now();
      final timeMatch = RegExp(r'(\d{1,2}):(\d{2})\s*(am|pm)?', caseSensitive: false)
          .firstMatch(timeStr);
      if (timeMatch == null) return null;

      int hour = int.parse(timeMatch.group(1)!);
      final minute = int.parse(timeMatch.group(2)!);
      final period = timeMatch.group(3)?.toLowerCase();

      if (period == 'pm' && hour < 12) hour += 12;
      if (period == 'am' && hour == 12) hour = 0;

      final monthMap = {
        'jan': 1, 'feb': 2, 'mar': 3, 'apr': 4, 'may': 5, 'jun': 6,
        'jul': 7, 'aug': 8, 'sep': 9, 'oct': 10, 'nov': 11, 'dec': 12
      };

      final dayMatch = RegExp(r'(\d{1,2})\s*([a-zA-Z]{3})').firstMatch(dateStr);
      if (dayMatch != null) {
        final day = int.parse(dayMatch.group(1)!);
        final monthStr = dayMatch.group(2)!.toLowerCase();
        final month = monthMap[monthStr] ?? now.month;

        DateTime dt = DateTime(now.year, month, day, hour, minute);
        if (dt.isBefore(now.subtract(const Duration(days: 180)))) {
          dt = DateTime(now.year + 1, month, day, hour, minute);
        }
        return dt;
      }

      return DateTime(now.year, now.month, now.day, hour, minute);
    } catch (e) {
      return null;
    }
  }

  Future<void> _handleJoinSession(AppointmentModel appt) async {
    setState(() {
      _isGeneratingToken = true;
    });

    try {
      final bookingId = appt.id;
      final tokenResp = await ref
          .read(bookingsRepositoryProvider)
          .fetchZoomVideoToken(bookingId);

      if (mounted) {
        if (tokenResp != null && tokenResp.token.isNotEmpty) {
          debugPrint(
              'Zoom Video Token fetched successfully: token=${tokenResp.token}, sessionName=${tokenResp.sessionName}, role=${tokenResp.role}');
        }
        context.push(
          RouteNames.bookingPreCallCheck,
          extra: {
            'appointment': appt,
            'zoomToken': tokenResp,
          },
        );
      }
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(e.message),
            backgroundColor: AppColors.alertErrorText,
            duration: const Duration(seconds: 4),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
                'Failed to join session: ${e.toString().replaceAll('Exception: ', '')}'),
            backgroundColor: AppColors.alertErrorText,
            duration: const Duration(seconds: 4),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isGeneratingToken = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final appt = widget.appointment ??
        const AppointmentModel(
          id: 'bk-01',
          therapistName: 'Dr Priya Nair',
          therapistRole: 'Clinical Psychologist',
          therapistInitials: 'PN',
          dateString: 'Wed 4 Nov',
          dateBadge: 'NOV 4',
          timeString: '10:00 - 10:30 am',
          duration: '30 min video',
          format: 'Video in MindEase',
          status: AppointmentStatus.upcoming,
          isNextSession: true,
          totalAmount: 180.0,
          bookingRef: 'ME-BK-020125',
        );

    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: SingleChildScrollView(
          physics: const BouncingScrollPhysics(),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.xl,
            vertical: AppSpacing.md,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Top Bar
              Row(
                children: [
                  CircularBackButton(
                    isLightOnDark: false,
                    onPressed: () => context.pop(),
                  ),
                  const Expanded(
                    child: Center(
                      child: Text(
                        'APPOINTMENT',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1.4,
                          color: AppColors.textTertiary,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 40),
                ],
              ),
              const SizedBox(height: AppSpacing.lg),

              // Therapist & Date Card
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: AppColors.inputBorder),
                ),
                child: Column(
                  children: [
                    // Therapist Header
                    Row(
                      children: [
                        Container(
                          width: 44,
                          height: 44,
                          decoration: const BoxDecoration(
                            color: Color(0xFFE2EFE0),
                            shape: BoxShape.circle,
                          ),
                          child: Center(
                            child: Text(
                              appt.therapistInitials,
                              style: GoogleFonts.outfit(
                                fontSize: 17,
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFF26682A),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                appt.therapistName,
                                style: GoogleFonts.outfit(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                              Text(
                                appt.therapistRole,
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 12,
                                  color: AppColors.textTertiary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            color: const Color(0xFFEDF7EE),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: const Color(0xFFBCE3C4)),
                          ),
                          child: Text(
                            'Dr Video',
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: const Color(0xFF236539),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    const Divider(
                        height: 1, thickness: 1, color: Color(0xFFF4EFEA)),
                    const SizedBox(height: 14),

                    // Date & Time
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Date',
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 11,
                                  color: AppColors.textTertiary,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                appt.dateString,
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Time',
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 11,
                                  color: AppColors.textTertiary,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                appt.timeString,
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),

                    // Starts in 8 min badge
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFDEEEC),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.access_time_filled_rounded,
                            size: 13,
                            color: AppColors.primary,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            _getDynamicRemainingText(appt),
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: AppColors.primary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),

                    // Join session button
                    AppButton(
                      text: 'Join session',
                      isLoading: _isGeneratingToken,
                      onPressed: () => _handleJoinSession(appt),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.xl),

              // Before your session section
              Text(
                'Before your session',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 10),

              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: AppColors.inputBorder),
                ),
                child: Column(
                  children: [
                    _buildGuideItem(
                      icon: Icons.home_outlined,
                      title: 'Find a quiet private space',
                    ),
                    const Divider(
                        height: 16, thickness: 1, color: Color(0xFFF4EFEA)),
                    _buildGuideItem(
                      icon: Icons.headphones_outlined,
                      title: 'Headphones help with privacy and sound',
                    ),
                    const Divider(
                        height: 16, thickness: 1, color: Color(0xFFF4EFEA)),
                    _buildGuideItem(
                      icon: Icons.wifi_rounded,
                      title: 'Use Wi-Fi or strong mobile data',
                    ),
                    const Divider(
                        height: 16, thickness: 1, color: Color(0xFFF4EFEA)),
                    _buildGuideItem(
                      icon: Icons.phone_outlined,
                      title:
                          'If video drops, your therapist calls 04XX XXX XXX',
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.xl),

              // Action Tiles Card (Reschedule, View receipt, Cancel session)
              if (appt.canReschedule || appt.canEmailReceipt || appt.canCancel)
                Container(
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppColors.inputBorder),
                  ),
                  child: Column(
                    children: [
                      if (appt.canReschedule) ...[
                        _buildActionTile(
                          title: 'Reschedule',
                          onTap: () {
                            context.push(
                              RouteNames.bookingDateTime,
                              extra: appt,
                            );
                          },
                        ),
                        if (appt.canEmailReceipt || appt.canCancel)
                          const Divider(
                              height: 1, thickness: 1, color: Color(0xFFF4EFEA)),
                      ],
                      if (appt.canEmailReceipt) ...[
                        _buildActionTile(
                          title: 'View receipt',
                          isLoading: _isSendingReceipt,
                          onTap: _isSendingReceipt
                              ? () {}
                              : () => _handleSendReceipt(appt),
                        ),
                        if (appt.canCancel)
                          const Divider(
                              height: 1, thickness: 1, color: Color(0xFFF4EFEA)),
                      ],
                      if (appt.canCancel)
                        _buildActionTile(
                          title: 'Cancel session',
                          titleColor: AppColors.primary,
                          onTap: () {
                            CancelSessionBottomSheet.show(context, appt: appt);
                          },
                        ),
                    ],
                  ),
                ),
              const SizedBox(height: 12),

              // Policy Footer
              Text(
                'Free to cancel or reschedule up to 24 hours before. Inside 24 hours the full fee applies.',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 11,
                  color: AppColors.textTertiary,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: AppSpacing.xxl),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildGuideItem({required IconData icon, required String title}) {
    return Row(
      children: [
        Icon(icon, size: 20, color: AppColors.textSecondary),
        const SizedBox(width: 14),
        Expanded(
          child: Text(
            title,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: AppColors.textPrimary,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildActionTile({
    required String title,
    Color? titleColor,
    bool isLoading = false,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: isLoading ? null : onTap,
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              title,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: titleColor ?? AppColors.textPrimary,
              ),
            ),
            if (isLoading)
              const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  valueColor: AlwaysStoppedAnimation<Color>(AppColors.primary),
                ),
              )
            else
              const Icon(
                Icons.chevron_right_rounded,
                size: 20,
                color: AppColors.textTertiary,
              ),
          ],
        ),
      ),
    );
  }
}
