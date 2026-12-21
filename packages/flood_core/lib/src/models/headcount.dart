/// [arrived] is set by centre staff only. [onTheWay] holds places for [holdPlacesFor].
enum HeadcountStatus {
  onTheWay('on_the_way'),
  arrived('arrived'),
  left('left');

  const HeadcountStatus(this.code);
  final String code;

  static HeadcountStatus fromCode(Object? v) {
    for (final s in values) {
      if (s.code == v) return s;
    }
    return onTheWay;
  }
}

/// About 3x the 110-minute evacuation time in Suwanno et al. 2023 (doi:10.3390/su15076305). Same as arrivals.sql.
const holdPlacesFor = Duration(hours: 6);

/// Safety net for supplies. Same as arrivals.sql.
const keepForSupplies = Duration(days: 30);

/// [babies], [elderly] and [reducedMobility] are part of [total], not extra people.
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
    this.status = HeadcountStatus.onTheWay,
    this.arrivedPeople = 0,
    this.label,
  });
  final String id;
  final String householdId;
  final String? evacuationPointId;
  final int total;
  final int babies;
  final int elderly;
  final int reducedMobility;

  /// The hold runs from here
  final DateTime submittedAt;

  final int padUsers;

  final bool paracetamol;

  final HeadcountStatus status;

  /// Only meaningful when [status] is arrived
  final int arrivedPeople;

  final String? label;

  bool isHeld(DateTime now) => status == HeadcountStatus.onTheWay && now.difference(submittedAt) < holdPlacesFor;

  bool isLapsed(DateTime now) => status == HeadcountStatus.onTheWay && !isHeld(now);

  /// Late families still count, so the centre does not run short
  bool countsForSupplies(DateTime now) => switch (status) {
        HeadcountStatus.arrived => true,
        HeadcountStatus.onTheWay => now.difference(submittedAt) < keepForSupplies,
        HeadcountStatus.left => false,
      };

  int get planFor => status == HeadcountStatus.arrived && arrivedPeople > total ? arrivedPeople : total;

  int get checkedIn => status == HeadcountStatus.arrived ? arrivedPeople : 0;

  HeadcountEntry copyWith({HeadcountStatus? status, int? arrivedPeople}) => HeadcountEntry(
      id: id, householdId: householdId, evacuationPointId: evacuationPointId, total: total, babies: babies,
      elderly: elderly, reducedMobility: reducedMobility, submittedAt: submittedAt, padUsers: padUsers,
      paracetamol: paracetamol, label: label,
      status: status ?? this.status, arrivedPeople: arrivedPeople ?? this.arrivedPeople);
}

class HeadcountRow {
  HeadcountRow(this.evacuationPointId, this.name);
  final String? evacuationPointId;
  final String name;
  int households = 0;

  /// Registered, or counted in if more
  int total = 0;

  int checkedIn = 0;
  int babies = 0;
  int elderly = 0;
  int reducedMobility = 0;
  int padUsers = 0;
  int paracetamol = 0;
}

class HeadcountSummary {
  HeadcountSummary(this.rows, this.grandTotal);
  final List<HeadcountRow> rows;
  final HeadcountRow grandTotal;
}
