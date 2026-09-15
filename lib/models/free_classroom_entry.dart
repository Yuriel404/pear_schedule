class FreeClassroomEntry {
  const FreeClassroomEntry({
    required this.roomId,
    required this.roomName,
    required this.freeSections,
    this.capacity,
    this.borrowedCount,
  });

  final String roomId;
  final String roomName;
  final List<String> freeSections;
  final int? capacity;
  final int? borrowedCount;

  bool isFreeForSections(Iterable<String> sections) {
    for (final section in sections) {
      if (!freeSections.contains(section)) {
        return false;
      }
    }
    return true;
  }
}
