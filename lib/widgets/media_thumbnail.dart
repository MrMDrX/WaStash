import 'dart:typed_data';

import 'package:cupertino_rounded_corners/cupertino_rounded_corners.dart';
import 'package:flutter/material.dart';
import 'package:heroine/heroine.dart';

import 'package:wastash/repositories/status_repository.dart';
import 'package:wastash/utils/extensions.dart';
import 'package:wastash/utils/helpers.dart';

/// Grid thumbnail backed by a small natively-generated JPEG (sampled
/// image decode or video frame), cached in [StatusRepository].
class MediaThumbnail extends StatelessWidget {
  final StatusFile file;
  final VoidCallback onTap;

  const MediaThumbnail({super.key, required this.file, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        decoration: ShapeDecoration(
          shape: SquircleBorder(radius: BorderRadius.circular(32)),
          shadows: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.1),
              blurRadius: 8,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: ValueListenableBuilder<Spring>(
          valueListenable: springNotifier,
          builder: (context, spring, _) => ValueListenableBuilder<bool>(
            valueListenable: adjustSpringTimingToRoute,
            builder: (context, adjustToRoute, _) =>
                ValueListenableBuilder<HeroineShuttleBuilder>(
                  valueListenable: flightShuttleNotifier,
                  builder: (context, shuttleBuilder, _) => Heroine(
                    tag: file.uri,
                    spring: spring,
                    adjustToRouteTransitionDuration: adjustToRoute,
                    flightShuttleBuilder: shuttleBuilder,
                    child: ClipPath(
                      clipper: ShapeBorderClipper(
                        shape: SquircleBorder(
                          radius: BorderRadius.circular(32),
                        ),
                      ),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          FutureBuilder<Uint8List?>(
                            future: StatusRepository.getThumbnail(file),
                            builder: (context, snapshot) {
                              final bytes = snapshot.data;
                              if (bytes != null && bytes.isNotEmpty) {
                                return Image.memory(
                                  bytes,
                                  fit: BoxFit.cover,
                                  cacheWidth: 512,
                                );
                              }
                              return Container(
                                color: context.colors.surfaceContainer,
                                child: Center(
                                  child: Icon(
                                    file.isVideo
                                        ? Icons.videocam_outlined
                                        : Icons.image_outlined,
                                    color: context.colors.onSurface.withValues(
                                      alpha: 0.6,
                                    ),
                                    size: 32,
                                  ),
                                ),
                              );
                            },
                          ),
                          if (file.isVideo)
                            const Center(
                              child: Icon(
                                Icons.play_circle_filled,
                                size: 50,
                                color: Colors.white,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
          ),
        ),
      ),
    );
  }
}
