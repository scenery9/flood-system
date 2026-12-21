import '../models/station.dart';
import '../models/station_reading.dart';

abstract class StationRepository {
  Future<List<Station>> getStations();

  /// Stations with no reading are left out
  Future<Map<String, StationReading>> getLatestReadings();
}
