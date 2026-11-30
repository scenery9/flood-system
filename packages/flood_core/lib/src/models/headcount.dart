/// One household's head count. [babies], [elderly] and [reducedMobility]
/// are parts of [total], not extra people.
class HeadcountEntry {
  HeadcountEntry({
    required this.id,
    required this.householdId,
    required this.total,
    required this.babies,
    required this.elderly,
    required this.reducedMobility,
    required this.submittedAt,
    this.evacuationPointId,
    this.padUsers = 0,
    this.paracetamol = false,
  });
  final String id;
  final String householdId;
  final String? evacuationPointId;
  final int total;
  final int babies;
  final int elderly;
  final int reducedMobility;
  final DateTime submittedAt;

  /// People who need sanitary pads.
  final int padUsers;

  /// The family asked for paracetamol.
  final bool paracetamol;
}

/// One row of the staff headcount summary.
class HeadcountRow {
  HeadcountRow(this.evacuationPointId, this.name);
  final String? evacuationPointId;
  final String name;
  int households = 0;
  int total = 0;
  int babies = 0;
  int elderly = 0;
  int reducedMobility = 0;
  int padUsers = 0;
  /// Families that asked for paracetamol.
  int paracetamol = 0;
}

class HeadcountSummary {
  HeadcountSummary(this.rows, this.grandTotal);
  final List<HeadcountRow> rows;
  final HeadcountRow grandTotal;
}
