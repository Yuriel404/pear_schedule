import '../widgets/detail_row.dart';
import '../widgets/app_empty_state.dart';
import '../widgets/app_text.dart';
import 'package:flutter_miuix/miuix.dart';
import '../widgets/app_page.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter/material.dart' show Icons;

import '../app/app_colors.dart';
import '../app/app_typography.dart';
import '../app/app_scope.dart';
import '../viewmodels/exams_view_model.dart';
import '../models/exam_entry.dart';

class ExamsPage extends StatefulWidget {
  const ExamsPage({super.key});
  @override
  State<ExamsPage> createState() => _ExamsPageState();
}

class _ExamsPageState extends State<ExamsPage> {
  late final ExamsViewModel viewModel = AppScope.of(context).exams;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: viewModel,
      builder: (context, child) {
        final exams = viewModel.sortedExams;
        final hasCachedExams = !viewModel.isLoggedIn && viewModel.hasExamsCache;

        return AppPage(
          title: hasCachedExams ? '考试安排（缓存）' : '考试安排',
          scrollable: true,
          content: (contentPadding) => _buildBody(
            context,
            exams: exams,
            padding:
                contentPadding + const EdgeInsets.only(top: 12, bottom: 16),
          ),
        );
      },
    );
  }

  Widget _buildBody(
    BuildContext context, {
    required List<ExamEntry> exams,
    required EdgeInsets padding,
  }) {
    if (!viewModel.isLoggedIn && exams.isEmpty) {
      return Padding(
        padding: padding,
        child: const AppEmptyState(
          icon: Icons.fact_check_outlined,
          title: '尚未登录',
          message: '先在个人页连接教务系统，再进入考试安排。',
        ),
      );
    }

    if (viewModel.isLoading && exams.isEmpty) {
      return Padding(
        padding: padding,
        child: const Center(child: MiuixCircularProgressIndicator()),
      );
    }

    if (exams.isEmpty) {
      return Padding(
        padding: padding,
        child: AppEmptyState(
          icon: Icons.fact_check_outlined,
          title: '暂无考试安排',
          message: '${viewModel.semesterName ?? '当前学期'} 暂时没有可展示的考试记录。',
        ),
      );
    }

    return ListView(
      padding: padding,
      children: [
        if (!viewModel.isLoggedIn)
          Container(
            margin: const EdgeInsets.only(bottom: 18),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: AppColors.cardSoft(context),
              borderRadius: BorderRadius.circular(16),
            ),
            child: AppText(
              '当前展示的为本地缓存考试安排',
              style: TextStyle(
                color: AppColors.textSecondary(context),
                fontSize: 13,
                fontWeight: FontWeight.normal,
              ),
            ),
          ),
        MiuixSmallTitle(
          '${viewModel.semesterName ?? '当前学期'}  共 ${exams.length} 场考试',
        ),
        for (final exam in exams)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: _ExamCard(exam: exam),
          ),
      ],
    );
  }
}

class _ExamCard extends StatelessWidget {
  const _ExamCard({required this.exam});

  final ExamEntry exam;

  @override
  Widget build(BuildContext context) {
    return MiuixCard(
      insideMargin: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AppText(
                      exam.title,
                      style: AppTypography.headline.copyWith(
                        color: AppColors.textPrimary(context),
                      ),
                    ),
                    if (exam.courseCode.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      AppText(
                        exam.courseCode,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.normal,
                          color: AppColors.textSecondary(context),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (exam.examTime.isNotEmpty)
            DetailRow(label: '时间', value: exam.examTime),
          if (exam.examRoom.isNotEmpty)
            DetailRow(label: '考场', value: exam.examRoom),
          if (exam.seatNumber.isNotEmpty)
            DetailRow(label: '座位', value: exam.seatNumber),
        ],
      ),
    );
  }
}
