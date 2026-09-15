class ExamEntry {
  const ExamEntry({
    required this.semester,
    required this.courseCode,
    required this.courseName,
    required this.examTime,
    required this.examRoom,
    required this.seatNumber,
  });

  final String semester;
  final String courseCode;
  final String courseName;
  final String examTime;
  final String examRoom;
  final String seatNumber;

  String get title => courseName.isEmpty ? '未命名考试' : courseName;

  Map<String, dynamic> toJson() {
    return {
      'semester': semester,
      'courseCode': courseCode,
      'courseName': courseName,
      'examTime': examTime,
      'examRoom': examRoom,
      'seatNumber': seatNumber,
    };
  }

  factory ExamEntry.fromJson(Map<String, dynamic> json) {
    return ExamEntry(
      semester: json['semester']?.toString() ?? '',
      courseCode: json['courseCode']?.toString() ?? '',
      courseName: json['courseName']?.toString() ?? '',
      examTime: json['examTime']?.toString() ?? '',
      examRoom: json['examRoom']?.toString() ?? '',
      seatNumber: json['seatNumber']?.toString() ?? '',
    );
  }
}
