import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:shimmer/shimmer.dart';

import 'package:wastash/cubits/status_cubit.dart';
import 'package:wastash/pages/full_screen_viewer.dart';
import 'package:wastash/repositories/status_repository.dart';
import 'package:wastash/themes/app_theme.dart';
import 'package:wastash/utils/extensions.dart';
import 'package:wastash/widgets/custom_route.dart';
import 'package:wastash/widgets/media_thumbnail.dart';
import 'package:wastash/widgets/status_access_sheet.dart';

class StatusPage extends StatefulWidget {
  const StatusPage({super.key});

  @override
  State<StatusPage> createState() => _StatusPageState();
}

class _StatusPageState extends State<StatusPage>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late TabController _tabController;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _tabController = TabController(length: 2, vsync: this);
    StatusRepository.folderUriNotifier.addListener(_onFolderChanged);
    StatusRepository.getStatusFolderUri().then((_) {
      if (mounted) _reload();
    });
  }

  void _onFolderChanged() {
    if (mounted) _reload();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _reload();
  }

  void _reload() => context.read<StatusCubit>().loadStatuses();

  Future<void> _requestAccess() async {
    final granted = await showStatusAccessSheet(context);
    if (granted && mounted) _reload();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = context.isDark;
    return Scaffold(
      backgroundColor: context.colors.surface,
      body: SafeArea(
        child: NestedScrollView(
          headerSliverBuilder: (context, innerBoxIsScrolled) => [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 60, 16, 0),
                child: Column(
                  children: [
                    Text(
                      context.l10n.statusSaver,
                      style: context.textTheme.titleLarge,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      context.l10n.statusSaverSubtitle,
                      textAlign: TextAlign.center,
                      style: Theme.of(context)
                          .extension<AppThemeExtension>()
                          ?.secondaryText
                          .copyWith(height: 1.4),
                    ),
                    const SizedBox(height: 24),
                  ],
                ),
              ),
            ),
          ],
          body: ValueListenableBuilder<String?>(
            valueListenable: StatusRepository.folderUriNotifier,
            builder: (context, selectedDirectory, _) {
              if (selectedDirectory == null) {
                return Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        context.l10n.storageAccessIsRequired,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 16,
                          color: isDark ? Colors.white54 : Colors.grey[600],
                        ),
                      ),
                      const SizedBox(height: 20),
                      ElevatedButton(
                        onPressed: _requestAccess,
                        child: Text(context.l10n.selectStatusFolder),
                      ),
                    ],
                  ),
                );
              }
              return BlocBuilder<StatusCubit, StatusState>(
                builder: (context, state) {
                  return RefreshIndicator(
                    onRefresh: () async => _reload(),
                    child: _buildContent(state, isDark),
                  );
                },
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildContent(StatusState state, bool isDark) {
    if (state is StatusLoading) {
      return _buildShimmerLoading(isDark);
    } else if (state is StatusError) {
      return _buildError(state.message);
    } else if (state is StatusLoaded) {
      final images = state.files.where((f) => f.isImage).toList();
      final videos = state.files.where((f) => f.isVideo).toList();
      return Column(
        children: [
          Container(
            height: 48,
            padding: const EdgeInsets.all(4),
            margin: const EdgeInsets.symmetric(horizontal: 80),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF232323) : const Color(0xFFFFFFFF),
              borderRadius: BorderRadius.circular(24),
            ),
            child: TabBar(
              controller: _tabController,
              indicator: BoxDecoration(
                color: isDark
                    ? const Color(0xFF151515)
                    : const Color(0xFFE6E6E6),
                borderRadius: BorderRadius.circular(20),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.08),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              dividerColor: Colors.transparent,
              indicatorSize: TabBarIndicatorSize.tab,
              labelColor: context.colors.onSurface,
              unselectedLabelColor: isDark
                  ? context.colors.onSurface.withValues(alpha: 0.38)
                  : Colors.grey[400],
              overlayColor: WidgetStateProperty.all(Colors.transparent),
              labelStyle: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w500,
              ),
              unselectedLabelStyle: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w500,
              ),
              padding: EdgeInsets.zero,
              labelPadding: EdgeInsets.zero,
              tabs: [
                Tab(
                  child: Text(
                    context.l10n.images,
                    style: TextStyle(
                      fontFamily: context.isArabic ? 'Rubik' : 'Geist',
                    ),
                  ),
                ),
                Tab(
                  child: Text(
                    context.l10n.videos,
                    style: TextStyle(
                      fontFamily: context.isArabic ? 'Rubik' : 'Geist',
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          Expanded(
            child: TabBarView(
              controller: _tabController,
              children: [_buildMediaGrid(images), _buildMediaGrid(videos)],
            ),
          ),
        ],
      );
    }
    return const SizedBox();
  }

  Widget _buildError(String message) {
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      children: [
        SizedBox(height: MediaQuery.of(context).size.height * 0.2),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: Column(
            children: [
              Text(message, textAlign: TextAlign.center),
              const SizedBox(height: 20),
              ElevatedButton(
                onPressed: _requestAccess,
                child: Text(context.l10n.selectStatusFolder),
              ),
            ],
          ),
        ),
      ],
    );
  }

  @override
  void dispose() {
    StatusRepository.folderUriNotifier.removeListener(_onFolderChanged);
    WidgetsBinding.instance.removeObserver(this);
    _tabController.dispose();
    super.dispose();
  }

  Widget _buildMediaGrid(List<StatusFile> files) {
    if (files.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          SizedBox(height: MediaQuery.of(context).size.height * 0.25),
          Center(child: Text(context.l10n.noStatus)),
        ],
      );
    }
    return CustomScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          sliver: SliverGrid(
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              crossAxisSpacing: 16,
              mainAxisSpacing: 16,
              childAspectRatio: 0.7,
            ),
            delegate: SliverChildBuilderDelegate(
              (context, index) => MediaThumbnail(
                key: ValueKey(files[index].uri),
                file: files[index],
                onTap: () => _openFullScreen(files[index]),
              ),
              childCount: files.length,
            ),
          ),
        ),
      ],
    );
  }

  void _openFullScreen(StatusFile file) {
    Navigator.push(
      context,
      CustomRoute(
        fullscreenDialog: true,
        title: context.l10n.status,
        builder: (context) => ValueListenableBuilder<double>(
          valueListenable:
              ModalRoute.of(context)?.secondaryAnimation ??
              const AlwaysStoppedAnimation(0),
          builder: (context, value, child) {
            final easedValue = Curves.easeOut.transform(value);
            return ColorFiltered(
              colorFilter: ColorFilter.mode(
                context.colors.surface.withValues(alpha: .5 * easedValue),
                BlendMode.srcOver,
              ),
              child: child!,
            );
          },
          child: FullScreenViewer(file: file, fromSavedStatus: false),
        ),
      ),
    ).then((_) {
      if (mounted) _reload();
    });
  }

  Widget _buildShimmerLoading(bool isDark) {
    return Shimmer.fromColors(
      baseColor: isDark ? Colors.grey[800]! : Colors.grey[300]!,
      highlightColor: isDark ? Colors.grey[700]! : Colors.grey[100]!,
      child: Column(
        children: [
          Container(
            height: 40,
            margin: const EdgeInsets.symmetric(horizontal: 48, vertical: 24),
            decoration: BoxDecoration(
              color: isDark ? Colors.grey[800] : Colors.white,
              borderRadius: BorderRadius.circular(24),
            ),
          ),
          Expanded(
            child: CustomScrollView(
              slivers: [
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  sliver: SliverGrid(
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 2,
                          crossAxisSpacing: 16,
                          mainAxisSpacing: 16,
                          childAspectRatio: 0.7,
                        ),
                    delegate: SliverChildBuilderDelegate(
                      (context, index) => Container(
                        decoration: BoxDecoration(
                          color: isDark ? Colors.grey[800] : Colors.white,
                          borderRadius: BorderRadius.circular(32),
                        ),
                      ),
                      childCount: 6,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
