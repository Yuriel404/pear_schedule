import 'package:flutter_miuix/miuix.dart';

import '../widgets/app_page.dart';

import 'package:flutter/material.dart';

import '../app/app_colors.dart';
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
          content: (contentPadding) => Padding(
            padding: contentPadding,
            child: Padding(
              padding: EdgeInsets.fromLTRB(0, 12, 0, 16),
              child: _buildBody(context, exams: exams),
            ),
          ),
        );
      },
    );
  }

  Widget _buildBody(BuildContext context, {required List<ExamEntry> exams}) {
    if (!viewModel.isLoggedIn && exams.isEmpty) {
      return const _ExamPlaceholder(
        title: '尚未登录',
        message: '先在个人页连接教务系统，再进入考试安排。',
      );
    }

    if (viewModel.isLoading && exams.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }

    if (exams.isEmpty) {
      return _ExamPlaceholder(
        title: '暂无考试安排',
        message: '${viewModel.semesterName ?? '当前学期'} 暂时没有可展示的考试记录。',
      );
    }

    return ListView(
      children: [
        if (!viewModel.isLoggedIn)
          Container(
            margin: const EdgeInsets.only(bottom: 18),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: AppColors.cardSoft(context),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Text(
              '当前展示的为本地缓存考试安排',
              style: TextStyle(
                color: AppColors.textSecondary(context),
                fontSize: 13,
                fontWeight: FontWeight.normal,
              ),
            ),
          ),
        MiuixCard(
          insideMargin: const EdgeInsets.all(18),
          child: Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: AppColors.accentContainer(context),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: const Icon(
                  Icons.fact_check_outlined,
                  color: AppColors.primaryDeep,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      viewModel.semesterName ?? '当前学期',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w500,
                        color: AppColors.textPrimary(context),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '共 ${exams.length} 场考试',
                      style: TextStyle(
                        fontSize: 13,
                        color: AppColors.textSecondary(context),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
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
      insideMargin: const EdgeInsets.all(18),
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
                    Text(
                      exam.title,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w500,
                        color: AppColors.textPrimary(context),
                      ),
                    ),
                    if (exam.courseCode.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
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
              if (exam.seatNumber.isNotEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.accentContainer(context),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Text(
                    '座位 ${exam.seatNumber}',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      color: AppColors.primaryDeep,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (exam.examTime.isNotEmpty)
                _ExamChip(icon: Icons.schedule_rounded, label: exam.examTime),
              if (exam.examRoom.isNotEmpty)
                _ExamChip(
                  icon: Icons.location_on_outlined,
                  label: exam.examRoom,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ExamChip extends StatelessWidget {
  const _ExamChip({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.cardSoft(context),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: AppColors.primaryDeep),
          const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.normal,
              color: AppColors.textSecondary(context),
            ),
          ),
        ],
      ),
    );
  }
}

class _ExamPlaceholder extends StatelessWidget {
  const _ExamPlaceholder({required this.title, required this.message});

  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SizedBox(
        width: double.infinity,
        child: MiuixCard(
          insideMargin: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.fact_check_outlined,
                size: 40,
                color: AppColors.primaryDeep,
              ),
              const SizedBox(height: 14),
              Text(
                title,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w500,
                  color: AppColors.textPrimary(context),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                message,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 14,
                  color: AppColors.textSecondary(context),
                  height: 1.5,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
