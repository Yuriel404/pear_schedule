class CetScoreEntry {
  const CetScoreEntry({
    required this.examName,
    required this.examLevel,
    required this.totalScore,
    required this.examDate,
  });

  final String examName;
  final String examLevel;
  final int totalScore;
  final String examDate;

  double get normalizedScore {
    final scaled = totalScore <= 0 ? 0 : totalScore / 710 * 100;
    return scaled.clamp(0, 100).toDouble();
  }

  Map<String, dynamic> toJson() {
    return {
      'examName': examName,
      'examLevel': examLevel,
      'totalScore': totalScore,
      'examDate': examDate,
    };
  }

  factory CetScoreEntry.fromJson(Map<String, dynamic> json) {
    return CetScoreEntry(
      examName: json['examName']?.toString() ?? '',
      examLevel: json['examLevel']?.toString() ?? '',
      totalScore: int.tryParse(json['totalScore']?.toString() ?? '') ?? 0,
      examDate: json['examDate']?.toString() ?? '',
    );
  }
}
