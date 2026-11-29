import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_zoom_videosdk/flutter_zoom_view.dart' as flutter_zoom_view;
import 'package:flutter_zoom_videosdk/native/zoom_videosdk.dart';
import 'package:flutter_zoom_videosdk/native/zoom_videosdk_event_listener.dart';
import 'package:flutter_zoom_videosdk/native/zoom_videosdk_user.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../core/router/route_names.dart';
import '../../../core/services/zoom_video_sdk_service.dart';
import '../../../core/theme/app_colors.dart';
import '../data/models/appointment_model.dart';
import '../data/models/zoom_token_response_model.dart';

/// 5.10 In-Session Video Call Screen
class BookingInSessionScreen extends ConsumerStatefulWidget {
  final AppointmentModel? appointment;
  final ZoomTokenResponseModel? zoomToken;

  const BookingInSessionScreen({
    Key? key,
    this.appointment,
    this.zoomToken,
  }) : super(key: key);

  @override
  ConsumerState<BookingInSessionScreen> createState() =>
      _BookingInSessionScreenState();
}

class _BookingInSessionScreenState
    extends ConsumerState<BookingInSessionScreen> {
  bool _isMuted = false;
  bool _isVideoOff = false;
  bool _isFrontCamera = true;
  bool _isRemoteVideoOff = true;
  bool _isRemoteMuted = true;
  int _videoToggleCounter = 0;
  ZoomVideoSdkUser? _mySelf;
  ZoomVideoSdkUser? _remoteTherapist;

  Timer? _sessionTimer;
  int _secondsRemaining = 30 * 60;

  @override
  void initState() {
    super.initState();
    _secondsRemaining = _parseDurationSeconds(widget.appointment?.duration);
    _startSessionTimer();
    _loadSessionUsers();
    _subscribeToZoomEvents();
  }

  @override
  void dispose() {
    _sessionTimer?.cancel();
    super.dispose();
  }

  int _parseDurationSeconds(String? durationStr) {
    if (durationStr == null || durationStr.isEmpty) return 30 * 60;
    final RegExp numRegex = RegExp(r'(\d+)');
    final match = numRegex.firstMatch(durationStr);
    if (match != null) {
      final mins = int.tryParse(match.group(1)!) ?? 30;
      return mins * 60;
    }
    return 30 * 60;
  }

  void _startSessionTimer() {
    _sessionTimer?.cancel();
    _sessionTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (_secondsRemaining <= 1) {
        timer.cancel();
        _handleSessionTimeOver();
      } else {
        if (mounted) {
          setState(() {
            _secondsRemaining--;
          });
        }
      }
    });
  }

  String get _formattedRemainingTime {
    final minutes = (_secondsRemaining ~/ 60).toString().padLeft(2, '0');
    final seconds = (_secondsRemaining % 60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  Future<void> _handleSessionTimeOver() async {
    if (!mounted) return;
    final zoomService = ref.read(zoomVideoSdkServiceProvider);
    await zoomService.leaveSession();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Session time has ended.'),
          duration: Duration(seconds: 4),
        ),
      );
      final appt = widget.appointment ?? const AppointmentModel(
        id: 'bk-01',
        therapistName: 'Dr Priya Nair',
        therapistRole: 'Clinical Psychologist',
        therapistInitials: 'PN',
        dateString: 'Wed 4 Nov',
        dateBadge: 'NOV 4',
        timeString: '10:00 - 10:30 am',
        duration: '50 min',
        format: 'Video',
        status: AppointmentStatus.completed,
        totalAmount: 180.0,
        bookingRef: 'ME-BK-020125',
      );
      context.go(RouteNames.bookingSessionEnded, extra: appt);
    }
  }

  void _subscribeToZoomEvents() {
    final zoomService = ref.read(zoomVideoSdkServiceProvider);

    zoomService.eventListener.addListener(EventType.onUserVideoStatusChanged, (data) {
      _loadSessionUsers();
    });
    zoomService.eventListener.addListener(EventType.onUserAudioStatusChanged, (data) {
      _loadSessionUsers();
    });
    zoomService.eventListener.addListener(EventType.onUserJoin, (data) {
      _loadSessionUsers();
    });
    zoomService.eventListener.addListener(EventType.onUserLeave, (data) {
      _loadSessionUsers();
    });

    // Handle session leave / disconnect / end by host
    zoomService.eventListener.addListener(EventType.onSessionLeave, (data) {
      if (!mounted) return;
      final reason = data != null ? data['reason'] : null;
      String message = 'Session has ended.';
      if (reason == SessionLeaveReason.EndByHost) {
        message = 'The therapist has ended the session.';
      } else if (reason == SessionLeaveReason.KickByHost) {
        message = 'You were removed from the session by the host.';
      } else if (reason == SessionLeaveReason.NetworkError) {
        message = 'Session disconnected due to a network connection error.';
      }
      _handleSessionEndedByEvent(message);
    });

    // Handle session errors (token expired, auth error, free limit)
    zoomService.eventListener.addListener(EventType.onError, (data) {
      if (!mounted) return;
      final errorType = data != null ? data['errorType'] : null;
      if (errorType == Errors.JoinSessionInvalidSessionToken ||
          errorType == Errors.JoinSessionTokenMismatchedSessionName ||
          errorType == Errors.AuthError ||
          errorType == Errors.SessionAccountFreeMinutesExceeded) {
        _handleSessionEndedByEvent('Session error: Token or session time has expired.');
      }
    });
  }

  Future<void> _handleSessionEndedByEvent(String message) async {
    _sessionTimer?.cancel();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(message),
          duration: const Duration(seconds: 4),
        ),
      );
      final appt = widget.appointment ?? const AppointmentModel(
        id: 'bk-01',
        therapistName: 'Dr Priya Nair',
        therapistRole: 'Clinical Psychologist',
        therapistInitials: 'PN',
        dateString: 'Wed 4 Nov',
        dateBadge: 'NOV 4',
        timeString: '10:00 - 10:30 am',
        duration: '50 min',
        format: 'Video',
        status: AppointmentStatus.completed,
        totalAmount: 180.0,
        bookingRef: 'ME-BK-020125',
      );
      context.go(RouteNames.bookingSessionEnded, extra: appt);
    }
  }

  Future<void> _loadSessionUsers() async {
    final zoomService = ref.read(zoomVideoSdkServiceProvider);
    final self = await zoomService.getMySelf();
    final remotes = await zoomService.getRemoteUsers();

    bool remoteVideoOff = true;
    bool remoteMuted = true;

    if (remotes.isNotEmpty) {
      final therapist = remotes.first;
      final videoOn = await therapist.videoStatus?.isOn() ?? false;
      final muted = await therapist.audioStatus?.isMuted() ?? true;
      remoteVideoOff = !videoOn;
      remoteMuted = muted;
    }

    if (mounted) {
      setState(() {
        _mySelf = self;
        if (remotes.isNotEmpty) {
          _remoteTherapist = remotes.first;
          _isRemoteVideoOff = remoteVideoOff;
          _isRemoteMuted = remoteMuted;
        } else {
          _remoteTherapist = null;
        }
      });
    }
  }

  void _handleToggleMute() {
    setState(() {
      _isMuted = !_isMuted;
    });
    ref.read(zoomVideoSdkServiceProvider).toggleAudio(_isMuted);
  }

  Future<void> _handleToggleVideo() async {
    final zoomService = ref.read(zoomVideoSdkServiceProvider);
    final targetState = !_isVideoOff;

    if (targetState) {
      // Pause camera (stop video)
      setState(() {
        _isVideoOff = true;
      });
      await zoomService.toggleVideo(true);
    } else {
      // Resume camera (start video)
      await zoomService.toggleVideo(false);
      final self = await zoomService.getMySelf();
      if (mounted) {
        setState(() {
          _mySelf = self;
          _videoToggleCounter++;
          _isVideoOff = false;
        });
      }
    }
  }

  Future<void> _handleSwitchCamera() async {
    final zoomService = ref.read(zoomVideoSdkServiceProvider);

    _isFrontCamera = !_isFrontCamera;

    if (_isVideoOff) {
      // Camera is off: switch camera target and configure mirror
      await zoomService.switchCamera();
      await zoomService.mirrorMyVideo(_isFrontCamera);
      return;
    }

    // Camera is active: stop video, switch camera, update mirror setting, restart video
    if (mounted) {
      setState(() {
        _isVideoOff = true;
      });
    }

    try {
      await zoomService.toggleVideo(true);               // stopVideo()
      await zoomService.switchCamera();                   // switch camera ID
      await zoomService.mirrorMyVideo(_isFrontCamera);     // disable mirror for back camera, enable for front
      await zoomService.toggleVideo(false);              // startVideo()
    } catch (e) {
      debugPrint('Error switching camera: $e');
    }

    final self = await zoomService.getMySelf();
    if (mounted) {
      setState(() {
        _mySelf = self;
        _videoToggleCounter++;
        _isVideoOff = false;
      });
    }
  }

  void _handleEndCall(AppointmentModel appt) {
    ref.read(zoomVideoSdkServiceProvider).leaveSession();
    context.go(RouteNames.bookingSessionEnded, extra: appt);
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
          duration: '50 min',
          format: 'Video',
          status: AppointmentStatus.upcoming,
          totalAmount: 180.0,
          bookingRef: 'ME-BK-020125',
        );

    final remoteName = _remoteTherapist != null && _remoteTherapist!.userName.isNotEmpty
        ? _remoteTherapist!.userName
        : appt.therapistName;

    final remoteInitial = _remoteTherapist != null && _remoteTherapist!.userName.isNotEmpty
        ? _remoteTherapist!.userName[0].toLowerCase()
        : appt.therapistInitials.toLowerCase();

    return Scaffold(
      backgroundColor: const Color(0xFF231B17),
      body: SafeArea(
        child: Stack(
          children: [
            // Therapist Main Video Feed Canvas or Camera Off Screen
            Positioned.fill(
              child: (_remoteTherapist != null && !_isRemoteVideoOff)
                  ? ZoomVideoSdkVideoView(
                      user: _remoteTherapist!,
                      sharing: false,
                      preview: false,
                      focused: true,
                      hasMultiWindow: false,
                      isResolutionHD: true,
                    )
                  : Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Container(
                            width: 80,
                            height: 80,
                            decoration: const BoxDecoration(
                              color: Color(0xFFD94838),
                              shape: BoxShape.circle,
                            ),
                            child: Center(
                              child: Text(
                                remoteInitial,
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 32,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 16),
                          Text(
                            "$remoteName's camera is off",
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              color: Colors.white.withValues(alpha: 0.95),
                            ),
                          ),
                        ],
                      ),
                    ),
            ),

            // Remote Participant Mic & Name Tag Overlay (Bottom Left)
            Positioned(
              left: 16,
              bottom: 90,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.85),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      _isRemoteMuted
                          ? Icons.mic_off_rounded
                          : Icons.mic_rounded,
                      size: 14,
                      color: _isRemoteMuted ? Colors.white : const Color(0xFF4CAF50),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      remoteName,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
                      ),
                    ),
                  ],
                ),
              ),
            ),

            // Top Bar Overlay (Timer & Connection)
            Positioned(
              top: 16,
              left: 16,
              right: 16,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.5),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Text(
                      _formattedRemainingTime,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: _secondsRemaining <= 300
                            ? Colors.redAccent
                            : Colors.white,
                      ),
                    ),
                  ),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.5),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 8,
                          height: 8,
                          decoration: const BoxDecoration(
                            color: Color(0xFF236539),
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          appt.therapistName,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            // Picture-in-Picture Inset Self View (Bottom Right)
            Positioned(
              right: 16,
              bottom: 100,
              child: Container(
                width: 160,
                height: 110,
                decoration: BoxDecoration(
                  color: const Color(0xFF2C2420),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: Colors.white24, width: 1),
                  boxShadow: const [
                    BoxShadow(
                      color: Colors.black38,
                      blurRadius: 8,
                    ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(15),
                  child: Stack(
                    children: [
                      // Video feed or "Your camera is off" text hint
                      Positioned.fill(
                        child: (_mySelf != null && !_isVideoOff)
                            ? ZoomVideoSdkVideoView(
                                key: ValueKey('self_video_${_mySelf?.userId}_$_videoToggleCounter'),
                                user: _mySelf!,
                                sharing: false,
                                preview: false,
                                focused: false,
                                hasMultiWindow: false,
                                isResolutionHD: false,
                              )
                            : Center(
                                child: Text(
                                  'Your camera is off',
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w500,
                                    color: Colors.white.withValues(alpha: 0.9),
                                  ),
                                ),
                              ),
                      ),

                      // Self Name Tag & Mic Status Badge (Bottom Left of PiP)
                      Positioned(
                        left: 8,
                        bottom: 8,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.85),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                _isMuted
                                    ? Icons.mic_off_rounded
                                    : Icons.mic_rounded,
                                size: 12,
                                color: _isMuted ? Colors.white : const Color(0xFF4CAF50),
                              ),
                              const SizedBox(width: 4),
                              Text(
                                'You',
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.white,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),

            // Bottom Floating Controls Bar
            Positioned(
              left: 16,
              right: 16,
              bottom: 20,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.6),
                  borderRadius: BorderRadius.circular(28),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    // Mute
                    IconButton(
                      icon: Icon(
                        _isMuted ? Icons.mic_off_rounded : Icons.mic_rounded,
                        color: Colors.white,
                      ),
                      onPressed: _handleToggleMute,
                    ),

                    // Camera
                    IconButton(
                      icon: Icon(
                        _isVideoOff
                            ? Icons.videocam_off_rounded
                            : Icons.videocam_rounded,
                        color: Colors.white,
                      ),
                      onPressed: _handleToggleVideo,
                    ),

                    // Flip camera
                    IconButton(
                      icon: const Icon(
                        Icons.cameraswitch_rounded,
                        color: Colors.white,
                      ),
                      onPressed: _handleSwitchCamera,
                    ),

                 /*   // Notes / Chat
                    IconButton(
                      icon: const Icon(
                        Icons.chat_bubble_outline_rounded,
                        color: Colors.white,
                      ),
                      onPressed: () {},
                    ),*/

                    // End Call (Red Button)
                    GestureDetector(
                      onTap: () => _handleEndCall(appt),
                      child: Container(
                        width: 48,
                        height: 48,
                        decoration: const BoxDecoration(
                          color: AppColors.primary,
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.call_end_rounded,
                          color: Colors.white,
                          size: 22,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Native Video View wrapper widget for Zoom Video SDK user feed
class ZoomVideoSdkVideoView extends StatelessWidget {
  final ZoomVideoSdkUser user;
  final bool sharing;
  final bool preview;
  final bool focused;
  final bool hasMultiWindow;
  final bool isResolutionHD;

  const ZoomVideoSdkVideoView({
    Key? key,
    required this.user,
    this.sharing = false,
    this.preview = false,
    this.focused = false,
    this.hasMultiWindow = false,
    this.isResolutionHD = false,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final Map<String, dynamic> creationParams = <String, dynamic>{
      "userId": preview ? "" : user.userId,
      "sharing": sharing,
      "preview": preview,
      "focused": focused,
      "hasMultiCamera": false,
      "isPiPView": false,
      "videoAspect": VideoAspect.PanAndScan,
      "fullScreen": true,
      "resolution": isResolutionHD
          ? VideoResolution.Resolution720
          : VideoResolution.Resolution360,
    };

    return flutter_zoom_view.View(
      key: key ?? Key('zoom_view_${user.userId}_$sharing'),
      creationParams: creationParams,
    );
  }
}
