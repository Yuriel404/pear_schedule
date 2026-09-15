import 'package:flutter/material.dart';

import '../app/app_colors.dart';

// TODO: 在这里填写校园日历和校园地图的图片链接。
const _campusCalendarUrl =
    'https://course-cdn.njust.store/NJUSTSchedule/imgs/Calendar.jpg';
const _campusMapUrl =
    'https://course-cdn.njust.store/NJUSTSchedule/imgs/CampusMap.jpg';
const _campusMap2Url =
    'https://course-cdn.njust.store/NJUSTSchedule/imgs/CampusMap2.jpg';

class CampusToolsPage extends StatelessWidget {
  const CampusToolsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('校园工具'),
        backgroundColor: Colors.transparent,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        children: const [
          _CampusToolImageCard(
            title: '校历',
            emptyHint: '请在 campus_tools_page.dart 中填写校历图片链接',
            url: _campusCalendarUrl,
          ),
          SizedBox(height: 16),
          _CampusToolImageCard(
            title: '南京地图',
            emptyHint: '请在 campus_tools_page.dart 中填写校园地图图片链接',
            url: _campusMapUrl,
          ),
          SizedBox(height: 16),
          _CampusToolImageCard(
            title: '江阴地图',
            emptyHint: '请在 campus_tools_page.dart 中填写校园地图图片链接',
            url: _campusMap2Url,
          ),
        ],
      ),
    );
  }
}

class _CampusToolImageCard extends StatelessWidget {
  const _CampusToolImageCard({
    required this.title,
    required this.emptyHint,
    required this.url,
  });

  final String title;
  final String emptyHint;
  final String url;

  @override
  Widget build(BuildContext context) {
    final hasUrl = url.trim().isNotEmpty;
    final preview = ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: AspectRatio(
        aspectRatio: 16 / 10,
        child: DecoratedBox(
          decoration: BoxDecoration(color: AppColors.cardSoft(context)),
          child: hasUrl
              ? Image.network(
                  url,
                  fit: BoxFit.contain,
                  alignment: Alignment.center,
                  loadingBuilder: (context, child, loadingProgress) {
                    if (loadingProgress == null) {
                      return child;
                    }
                    return const Center(child: CircularProgressIndicator());
                  },
                  errorBuilder: (context, error, stackTrace) {
                    return const _ImageMessage(message: '图片加载失败');
                  },
                )
              : _ImageMessage(message: emptyHint),
        ),
      ),
    );

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppColors.card(context),
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: AppColors.shadow(context),
            blurRadius: 18,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary(context),
            ),
          ),
          const SizedBox(height: 12),
          if (hasUrl)
            Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(18),
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) =>
                          _CampusImagePreviewPage(title: title, imageUrl: url),
                    ),
                  );
                },
                child: preview,
              ),
            )
          else
            preview,
        ],
      ),
    );
  }
}

class _CampusImagePreviewPage extends StatelessWidget {
  const _CampusImagePreviewPage({required this.title, required this.imageUrl});

  final String title;
  final String imageUrl;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(title), backgroundColor: Colors.transparent),
      body: Container(
        width: double.infinity,
        height: double.infinity,
        color: AppColors.cardSoft(context),
        child: InteractiveViewer(
          minScale: 1,
          maxScale: 4,
          child: Center(
            child: Image.network(
              imageUrl,
              fit: BoxFit.contain,
              alignment: Alignment.center,
              loadingBuilder: (context, child, loadingProgress) {
                if (loadingProgress == null) {
                  return child;
                }
                return const Center(child: CircularProgressIndicator());
              },
              errorBuilder: (context, error, stackTrace) {
                return const _ImageMessage(message: '图片加载失败');
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _ImageMessage extends StatelessWidget {
  const _ImageMessage({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Text(
          message,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 14,
            height: 1.5,
            color: AppColors.textSecondary(context),
          ),
        ),
      ),
    );
  }
}
