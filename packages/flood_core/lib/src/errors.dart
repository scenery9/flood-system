class UnknownStationException implements Exception {
  UnknownStationException(this.stationId);
  final String stationId;
  @override
  String toString() => 'UnknownStationException: no station "$stationId"';
}

class FollowLimitReachedException implements Exception {
  FollowLimitReachedException(this.limit);
  final int limit;
  @override
  String toString() => 'FollowLimitReachedException: maximum $limit areas';
}

/// [message] can be shown to the user.
class ValidationException implements Exception {
  ValidationException(this.message);
  final String message;
  @override
  String toString() => 'ValidationException: $message';
}

class NotSignedInException implements Exception {
  @override
  String toString() => 'NotSignedInException: staff login required';
}

class PermissionDeniedException implements Exception {
  PermissionDeniedException(this.permission);
  final String permission;
  @override
  String toString() => 'PermissionDeniedException: needs "$permission"';
}

class NotFoundException implements Exception {
  NotFoundException(this.what, this.id);
  final String what;
  final String id;
  @override
  String toString() => 'NotFoundException: no $what "$id"';
}

class ConflictException implements Exception {
  ConflictException(this.message);
  final String message;
  @override
  String toString() => 'ConflictException: $message';
}

class RoutingException implements Exception {
  RoutingException(this.message);
  final String message;
  @override
  String toString() => 'RoutingException: $message';
}

class ForecastFormatException implements Exception {
  ForecastFormatException(this.message);
  final String message;
  @override
  String toString() => 'ForecastFormatException: $message';
}
