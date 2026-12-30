import 'dart:io';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:heroine/heroine.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:video_player/video_player.dart';

import 'package:wastash/constants/app_assets.dart';
import 'package:wastash/constants/app_constants.dart';
import 'package:wastash/repositories/status_repository.dart';
import 'package:wastash/utils/extensions.dart';
import 'package:wastash/utils/helpers.dart';
import 'package:wastash/widgets/actions_button.dart';

class FullScreenViewer extends StatefulWidget {
  final StatusFile file;
  final bool fromSavedStatus;

  const FullScreenViewer({
    super.key,
    required this.file,
    this.fromSavedStatus = false,
  });

  bool get isVideo => file.isVideo;

  @override
  State<FullScreenViewer> createState() => _FullScreenViewerState();
}

class _FullScreenViewerState extends State<FullScreenViewer>
    with SingleTickerProviderStateMixin {
  VideoPlayerController? _controller;
  Uint8List? _imageBytes;
  bool _isPlaying = false;
  late AnimationController _buttonAnimationController;
  bool _isVideoInitialized = false;
  bool _isDismissing = false;
  bool _canDismiss = false;

  @override
  void initState() {
    super.initState();
    _setupAnimations();
    if (!widget.file.isVideo) {
      _loadImage();
    } else {
      _initializeVideoPlayer();
    }
  }

  void _setupAnimations() {
    _buttonAnimationController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 500),
      reverseDuration: const Duration(milliseconds: 300),
    );

    if (!widget.file.isVideo) {
      _buttonAnimationController.forward().then((_) {
        if (mounted) setState(() => _canDismiss = true);
      });
    }
  }

  void _startDismissing() async {
    if (!_isDismissing && mounted) {
      setState(() => _isDismissing = true);
      await _buttonAnimationController.reverse();
      if (mounted) {
        setState(() => _canDismiss = true);
      }
    }
  }

  Future<bool> _onWillPop() async {
    _startDismissing();
    await Future.delayed(const Duration(milliseconds: 50));
    return true;
  }

  @override
  void dispose() {
    _buttonAnimationController.dispose();
    if (widget.file.isVideo) {
      _controller?.removeListener(_syncPlayingState);
      _controller?.pause();
      _controller?.dispose();
      _controller = null;
    }
    super.dispose();
  }

  Future<void> _loadImage() async {
    try {
      final bytes = await StatusRepository.getFileBytes(widget.file.uri);
      if (mounted) setState(() => _imageBytes = bytes);
    } catch (e) {
      debugPrint('Error loading image: $e');
    }
  }

  Future<void> _saveToDownloads() async {
    try {
      await StatusRepository.saveFile(widget.file);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '${context.l10n.savedTo} Downloads/${AppConstants.appName}',
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${context.l10n.errorSaving}: $e')),
        );
      }
    }
  }

  Future<void> _deleteStatus() async {
    final messenger = ScaffoldMessenger.of(context);
    final deletedMessage = context.l10n.fileDeleted;
    final errorPrefix = context.l10n.errorDeleting;
    try {
      await StatusRepository.deleteFile(widget.file);
      if (!mounted) return;
      Navigator.of(context).pop();
      messenger.showSnackBar(SnackBar(content: Text(deletedMessage)));
    } catch (e) {
      if (mounted) {
        messenger.showSnackBar(SnackBar(content: Text('$errorPrefix: $e')));
      }
    }
  }

  Future<void> _shareFile() async {
    File? tempFile;
    try {
      final tempDir = await getTemporaryDirectory();
      final safeName = widget.file.name.replaceAll(
        RegExp(r'[^A-Za-z0-9._-]'),
        '_',
      );
      tempFile = File(
        '${tempDir.path}/${DateTime.now().millisecondsSinceEpoch}_$safeName',
      );
      final bytes = await StatusRepository.getFileBytes(widget.file.uri);
      await tempFile.writeAsBytes(bytes, flush: true);
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(tempFile.path, mimeType: widget.file.mimeType)],
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${context.l10n.errorSharing}: $e')),
        );
      }
    } finally {
      try {
        if (tempFile != null && await tempFile.exists()) {
          await tempFile.delete();
        }
      } catch (_) {}
    }
  }

  Future<void> _initializeVideoPlayer() async {
    _controller = VideoPlayerController.networkUrl(Uri.parse(widget.file.uri));
    _controller?.addListener(_syncPlayingState);
    try {
      await _controller?.initialize();
      if (mounted) {
        setState(() {
          _isVideoInitialized = true;
          _isPlaying = false;
        });
        await _buttonAnimationController.forward();
        if (mounted) setState(() => _canDismiss = true);
      }
    } catch (error) {
      debugPrint('Error initializing video: $error');
      if (mounted) {
        setState(() {
          _isVideoInitialized = false;
          _canDismiss = true;
        });
      }
    }
  }

  void _syncPlayingState() {
    final playing = _controller?.value.isPlaying ?? false;
    if (mounted && playing != _isPlaying) {
      setState(() => _isPlaying = playing);
    }
  }

  @override
  Widget build(BuildContext context) {
    // ignore: deprecated_member_use
    return WillPopScope(
      onWillPop: _onWillPop,
      child: ReactToHeroineDismiss(
        builder: (context, progress, offset, child) {
          final actualProgress = _canDismiss ? progress : 0.0;
          final opacity = (1 - actualProgress).clamp(0.0, 1.0);
          final blurSigma = (1 - actualProgress) * 20.0;

          if (actualProgress > 0.1 && !_isDismissing) {
            _startDismissing();
          }

          return Scaffold(
            backgroundColor: Colors.transparent,
            body: Stack(
              fit: StackFit.expand,
              children: [
                TweenAnimationBuilder<double>(
                  tween: Tween<double>(begin: 0, end: 1),
                  duration: const Duration(milliseconds: 300),
                  curve: Curves.easeOut,
                  builder: (context, value, child) {
                    return BackdropFilter(
                      filter: ImageFilter.blur(
                        sigmaX: blurSigma * value * (1 - actualProgress),
                        sigmaY: blurSigma * value * (1 - actualProgress),
                      ),
                      child: Container(
                        color: Colors.black.withValues(
                          alpha: 0.6 * opacity * value * (1 - actualProgress),
                        ),
                      ),
                    );
                  },
                ),
                SafeArea(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 24),
                        child: Center(
                          child: ConstrainedBox(
                            constraints: BoxConstraints(
                              maxWidth: context.width * 0.85,
                              maxHeight: context.height * 0.7,
                            ),
                            child: DragDismissable(
                              child: KeyedSubtree(
                                key: ValueKey(widget.file.uri),
                                child: ValueListenableBuilder<Spring>(
                                  valueListenable: springNotifier,
                                  builder: (context, spring, _) =>
                                      ValueListenableBuilder<bool>(
                                        valueListenable:
                                            adjustSpringTimingToRoute,
                                        builder: (context, adjustToRoute, _) =>
                                            ValueListenableBuilder<
                                              HeroineShuttleBuilder
                                            >(
                                              valueListenable:
                                                  flightShuttleNotifier,
                                              builder:
                                                  (
                                                    context,
                                                    shuttleBuilder,
                                                    _,
                                                  ) => Heroine(
                                                    tag: widget.file.uri,
                                                    spring: spring,
                                                    adjustToRouteTransitionDuration:
                                                        adjustToRoute,
                                                    flightShuttleBuilder:
                                                        shuttleBuilder,
                                                    child: ClipRRect(
                                                      borderRadius:
                                                          BorderRadius.zero,
                                                      child: widget.file.isVideo
                                                          ? _buildVideoPlayer()
                                                          : _buildImage(),
                                                    ),
                                                  ),
                                            ),
                                      ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      AnimatedBuilder(
                        animation: _buttonAnimationController,
                        builder: (context, child) {
                          final value = _buttonAnimationController.value;
                          final yOffset = (1 - value) * 80;
                          final opacity =
                              value.clamp(0.0, 1.0) * (1 - actualProgress);

                          return Positioned(
                            bottom: 40 + (actualProgress * 120),
                            left: 0,
                            right: 0,
                            child: Transform.translate(
                              offset: Offset(0, yOffset),
                              child: Opacity(
                                opacity: opacity,
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    widget.fromSavedStatus
                                        ? ActionButton(
                                            icon: SvgPicture.asset(
                                              AppAssets.deleteIcon,
                                              width: 24,
                                              height: 24,
                                              colorFilter: ColorFilter.mode(
                                                context.brightness ==
                                                        Brightness.dark
                                                    ? Colors.white
                                                    : Colors.grey[800]!,
                                                BlendMode.srcIn,
                                              ),
                                            ),
                                            label: context.l10n.delete,
                                            onPressed: () async {
                                              final confirm =
                                                  await showDialog<bool>(
                                                    context: context,
                                                    builder: (context) =>
                                                        AlertDialog(
                                                          title: Text(
                                                            context
                                                                .l10n
                                                                .deleteStatus,
                                                            style: TextStyle(
                                                              fontFamily:
                                                                  context
                                                                      .isArabic
                                                                  ? 'Rubik'
                                                                  : 'Geist',
                                                            ),
                                                          ),
                                                          content: Text(
                                                            context
                                                                .l10n
                                                                .deleteStatusMessage,
                                                          ),
                                                          actions: [
                                                            TextButton(
                                                              onPressed: () =>
                                                                  Navigator.of(
                                                                    context,
                                                                  ).pop(false),
                                                              child: Text(
                                                                context
                                                                    .l10n
                                                                    .cancel,
                                                              ),
                                                            ),
                                                            TextButton(
                                                              onPressed: () =>
                                                                  Navigator.of(
                                                                    context,
                                                                  ).pop(true),
                                                              child: Text(
                                                                context
                                                                    .l10n
                                                                    .delete,
                                                              ),
                                                            ),
                                                          ],
                                                        ),
                                                  );

                                              if (confirm == true) {
                                                await _deleteStatus();
                                              }
                                            },
                                          )
                                        : ActionButton(
                                            icon: SvgPicture.asset(
                                              AppAssets.saveIcon,
                                              width: 24,
                                              height: 24,
                                              colorFilter: ColorFilter.mode(
                                                context.brightness ==
                                                        Brightness.dark
                                                    ? Colors.white
                                                    : Colors.grey[800]!,
                                                BlendMode.srcIn,
                                              ),
                                            ),
                                            label: context.l10n.save,
                                            onPressed: _saveToDownloads,
                                          ),
                                    const SizedBox(width: 16),
                                    ActionButton(
                                      icon: SvgPicture.asset(
                                        AppAssets.shareIcon,
                                        width: 24,
                                        height: 24,
                                        colorFilter: ColorFilter.mode(
                                          context.brightness == Brightness.dark
                                              ? Colors.white
                                              : Colors.grey[800]!,
                                          BlendMode.srcIn,
                                        ),
                                      ),
                                      label: context.l10n.share,
                                      onPressed: _shareFile,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildVideoPlayer() {
    if (!_isVideoInitialized || _controller == null) {
      return Container(
        color: Colors.black,
        child: const Center(
          child: CircularProgressIndicator(color: Colors.white),
        ),
      );
    }

    return GestureDetector(
      onTap: () {
        if (_isPlaying) {
          _controller?.pause();
        } else {
          _controller?.play();
        }
      },
      child: Stack(
        alignment: Alignment.center,
        children: [
          AspectRatio(
            aspectRatio: _controller!.value.aspectRatio,
            child: VideoPlayer(_controller!),
          ),
          if (!_isPlaying)
            Container(
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.3),
                shape: BoxShape.circle,
              ),
              padding: const EdgeInsets.all(8),
              child: Icon(
                Icons.play_arrow_rounded,
                size: 64,
                color: Colors.white.withValues(alpha: 0.9),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildImage() {
    if (_imageBytes == null) {
      return Container(
        color: Colors.black,
        child: const Center(
          child: CircularProgressIndicator(color: Colors.white),
        ),
      );
    }
    return Image.memory(_imageBytes!, fit: BoxFit.contain);
  }
}
